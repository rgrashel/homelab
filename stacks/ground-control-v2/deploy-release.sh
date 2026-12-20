#!/usr/bin/env bash
# Atomic pull-and-promote updater for ground-control-v2 on Tasmania (or any systemd --user host).
#
# Authenticates git clone/fetch and GitHub Actions check-runs using the GitHub App
# installation token (GROUNDCONTROL_GITHUB_APP_ID + GROUNDCONTROL_GITHUB_PEM_PATH)
# with zero dependency on `gh` CLI or personal GitHub credentials.
#
# Layout under $GC_DEPLOY_ROOT (default ~/.local/share/ground-control-v2):
#   repo/                git checkout tracking origin/main
#   releases/<sha>/      immutable quarkus-app build + SHA marker (reused on later ticks for the same SHA)
#   current -> releases/<sha>
#   previous -> releases/<old-sha>
#   failed-shas.txt      commits that failed startup healthcheck (never retried)
#   .first-deferred-epoch  epoch of the first busy deferral of any pending release; kept across target SHA changes, removed on deploy or when the target is already deployed
#   .landing             present while the updater holds a drain to land a release (busy cap reached); removed on deploy or when the release is no longer deployable
#
# Environment overrides:
#   GC_DEPLOY_ROOT            Install root (default: $HOME/.local/share/ground-control-v2)
#   GC_ENV_FILE               Daemon env file to read GitHub App settings from (default: $HOME/.config/ground-control-v2/env)
#   GC_REPO_SLUG              GitHub owner/repo (default: shirelto/ground-control-v2)
#   GC_REPO_URL               Git clone URL (default: https://github.com/$GC_REPO_SLUG.git)
#   GC_TARGET_SHA             Optional pinned commit SHA to deploy instead of origin/main
#   GC_SERVICE_NAME           systemd --user unit (default: ground-control-v2.service)
#   GC_RESTART_CMD            Optional custom restart command (default: systemctl --user restart "$GC_SERVICE_NAME")
#   GC_API_BASE               Local daemon URL (default: http://127.0.0.1:8392)
#   GC_REQUIRE_GREEN_CI       Verify GitHub check-runs green on target SHA before deploy (default: true)
#   GC_DRAIN_TIMEOUT_SECONDS  Max wait per updater tick for runningAgents==0 and claimedJobs==0 after draining. On the idle path a timeout undrains and defers. Once the busy cap is reached, a timeout keeps the drain and continues on the next tick (default: 300)
#   GC_MAX_DEFER_SECONDS      Max seconds a ready release may be deferred without draining while the daemon is busy; once reached, drain new pickups and wait (default: 1800; 0 = drain immediately)
#   GC_HEALTH_TIMEOUT_SECONDS Max wait for healthy boot before rollback (default: 20)
#   GC_KEEP_RELEASES          Number of old releases to retain (default: 5)

set -euo pipefail

GC_DEPLOY_ROOT="${GC_DEPLOY_ROOT:-$HOME/.local/share/ground-control-v2}"
GC_ENV_FILE="${GC_ENV_FILE:-$HOME/.config/ground-control-v2/env}"
GC_REPO_SLUG="${GC_REPO_SLUG:-shirelto/ground-control-v2}"
GC_REPO_URL="${GC_REPO_URL:-https://github.com/${GC_REPO_SLUG}.git}"
GC_TARGET_SHA="${GC_TARGET_SHA:-}"
GC_SERVICE_NAME="${GC_SERVICE_NAME:-ground-control-v2.service}"
GC_RESTART_CMD="${GC_RESTART_CMD:-}"
GC_API_BASE="${GC_API_BASE:-http://127.0.0.1:8392}"
GC_REQUIRE_GREEN_CI="${GC_REQUIRE_GREEN_CI:-true}"
GC_DRAIN_TIMEOUT_SECONDS="${GC_DRAIN_TIMEOUT_SECONDS:-300}"
GC_MAX_DEFER_SECONDS="${GC_MAX_DEFER_SECONDS:-1800}"
GC_HEALTH_TIMEOUT_SECONDS="${GC_HEALTH_TIMEOUT_SECONDS:-20}"
GC_KEEP_RELEASES="${GC_KEEP_RELEASES:-5}"

mkdir -p "$GC_DEPLOY_ROOT/releases"
LOCK_FILE="$GC_DEPLOY_ROOT/.deploy.lock"
exec 9>"$LOCK_FILE"
if ! flock -n 9; then
  exit 0
fi

REPO_DIR="$GC_DEPLOY_ROOT/repo"
CURRENT_LINK="$GC_DEPLOY_ROOT/current"
PREVIOUS_LINK="$GC_DEPLOY_ROOT/previous"
FAILED_SHAS="$GC_DEPLOY_ROOT/failed-shas.txt"
DEFER_MARKER="$GC_DEPLOY_ROOT/.first-deferred-epoch"
LANDING_MARKER="$GC_DEPLOY_ROOT/.landing"
touch "$FAILED_SHAS"

ASKPASS_SCRIPT=""
STAGING_DIR=""
cleanup() {
  if [[ -n "$ASKPASS_SCRIPT" && -f "$ASKPASS_SCRIPT" ]]; then
    rm -f "$ASKPASS_SCRIPT"
  fi
  if [[ -n "$STAGING_DIR" && -d "$STAGING_DIR" ]]; then
    rm -rf "$STAGING_DIR"
  fi
}
trap cleanup EXIT

log() {
  printf '%s [deploy] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"
}

if [[ ! "$GC_DRAIN_TIMEOUT_SECONDS" =~ ^[0-9]+$ ]]; then
  log "WARNING: GC_DRAIN_TIMEOUT_SECONDS is not a non-negative integer; using 300"
  GC_DRAIN_TIMEOUT_SECONDS=300
fi
if [[ ! "$GC_MAX_DEFER_SECONDS" =~ ^[0-9]+$ ]]; then
  log "WARNING: GC_MAX_DEFER_SECONDS is not a non-negative integer; using 1800"
  GC_MAX_DEFER_SECONDS=1800
fi

restart_service() {
  if [[ -n "$GC_RESTART_CMD" ]]; then
    bash -c "$GC_RESTART_CMD"
  else
    systemctl --user restart "$GC_SERVICE_NAME"
  fi
}

CONTROL_TOKEN_FILE=""
api_post_control() {
  local endpoint="$1"
  if [[ -n "$CONTROL_TOKEN_FILE" && -r "$CONTROL_TOKEN_FILE" ]]; then
    local tok
    tok="$(tr -d '\r\n' < "$CONTROL_TOKEN_FILE")"
    if [[ -n "$tok" ]]; then
      printf 'header = "Authorization: Bearer %s"\n' "$tok" \
        | curl -fsS -X POST --max-time 5 -K - "${GC_API_BASE}${endpoint}" >/dev/null
      return $?
    fi
  fi
  curl -fsS -X POST --max-time 5 "${GC_API_BASE}${endpoint}" >/dev/null
}

# Releases a landing hold this updater took, when the release it was landing is no longer deployable.
release_landing_hold() {
  if [[ -f "$LANDING_MARKER" ]]; then
    log "Releasing the landing hold on new pickups: $1"
    api_post_control "/api/control/undrain" || true
    rm -f "$LANDING_MARKER"
  fi
}

# Prints the integer value of top-level JSON field "$2" from status JSON "$1", or "0" if absent.
read_status_count() {
  local json="$1" field="$2" value
  value="$(printf '%s' "$json" | sed -n "s/.*\"${field}\"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p" | head -n 1)"
  printf '%s' "${value:-0}"
}

# Returns 0 when "$1" already holds a complete release for commit "$2".
release_is_staged() {
  local dir="$1" sha="$2" staged
  [[ -d "$dir/quarkus-app" && -f "$dir/SHA" ]] || return 1
  staged="$(tr -d '[:space:]' < "$dir/SHA")"
  [[ "$staged" == "$sha" ]]
}

read_env_setting() {
  local key="$1"
  if [[ -n "${!key:-}" ]]; then
    printf '%s' "${!key}"
    return 0
  fi
  if [[ -r "$GC_ENV_FILE" ]]; then
    python3 - "$GC_ENV_FILE" "$key" <<'PY'
import sys
path, want = sys.argv[1], sys.argv[2]
val = ""
with open(path, "r", encoding="utf-8") as fh:
    for raw in fh:
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        if k.strip() == want:
            v = v.strip()
            if len(v) >= 2 and v[0] == v[-1] and v[0] in ("'", '"'):
                v = v[1:-1]
            val = v
sys.stdout.write(val)
PY
  fi
}

mint_github_app_token() {
  local app_id="$1"
  local pem_path="$2"
  local api_url="$3"
  local repo_slug="$4"
  python3 - "$app_id" "$pem_path" "$api_url" "$repo_slug" <<'PY'
import base64
import json
import subprocess
import sys
import time
import urllib.error
import urllib.request

app_id, pem_path, api_url, repo_slug = sys.argv[1:5]
api_url = api_url.rstrip("/")

def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")

now = int(time.time())
header = b64url(json.dumps({"alg": "RS256", "typ": "JWT"}, separators=(",", ":")).encode())
payload = b64url(json.dumps({"iat": now - 60, "exp": now + 540, "iss": app_id}, separators=(",", ":")).encode())
signing_input = f"{header}.{payload}".encode("ascii")

proc = subprocess.run(
    ["openssl", "dgst", "-sha256", "-sign", pem_path],
    input=signing_input,
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
    check=False,
)
if proc.returncode != 0:
    sys.stderr.write(f"openssl signing failed (rc={proc.returncode}): {proc.stderr.decode(errors='replace')}\n")
    sys.exit(1)

jwt_token = f"{header}.{payload}.{b64url(proc.stdout)}"
headers = {
    "Authorization": f"Bearer {jwt_token}",
    "Accept": "application/vnd.github+json",
    "X-GitHub-Api-Version": "2022-11-28",
    "User-Agent": "ground-control-v2-deploy",
}

def gh_json(url: str, method: str = "GET", body=None):
    data = None if body is None else json.dumps(body).encode("utf-8")
    req = urllib.request.Request(url, data=data, method=method, headers=headers)
    if data is not None:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", errors="replace")[:300]
        sys.stderr.write(f"GitHub API {method} {url} failed with HTTP {exc.code}: {detail}\n")
        sys.exit(1)

inst = gh_json(f"{api_url}/repos/{repo_slug}/installation")
inst_id = inst["id"]
repo_name = repo_slug.split("/", 1)[1] if "/" in repo_slug else repo_slug
tok = gh_json(
    f"{api_url}/app/installations/{inst_id}/access_tokens",
    method="POST",
    body={"repositories": [repo_name]},
)
token = tok.get("token", "")
if not token:
    sys.stderr.write("GitHub App access_tokens response contained no token\n")
    sys.exit(1)
sys.stdout.write(token)
PY
}

check_runs_state_with_token() {
  local api_url="$1"
  local repo_slug="$2"
  local sha="$3"
  GC_GH_TOKEN="$GH_TOKEN" python3 - "$api_url" "$repo_slug" "$sha" <<'PY'
import json
import os
import sys
import urllib.error
import urllib.request

api_url, repo_slug, sha = sys.argv[1:4]
token = os.environ["GC_GH_TOKEN"]
url = f"{api_url.rstrip('/')}/repos/{repo_slug}/commits/{sha}/check-runs"
req = urllib.request.Request(
    url,
    headers={
        "Authorization": f"Bearer {token}",
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "ground-control-v2-deploy",
    },
)
try:
    with urllib.request.urlopen(req, timeout=20) as resp:
        data = json.loads(resp.read().decode("utf-8"))
except urllib.error.HTTPError as exc:
    detail = exc.read().decode("utf-8", errors="replace")[:300]
    sys.stderr.write(f"GitHub check-runs API failed with HTTP {exc.code}: {detail}\n")
    sys.exit(1)

runs = data.get("check_runs") or []
if not runs:
    state = "none"
elif any(r.get("status") != "completed" for r in runs):
    state = "pending"
elif all(r.get("conclusion") in ("success", "skipped", "neutral") for r in runs):
    state = "green"
else:
    state = "red"
sys.stdout.write(state)
PY
}

APP_ID="$(read_env_setting GROUNDCONTROL_GITHUB_APP_ID)"
PEM_PATH="$(read_env_setting GROUNDCONTROL_GITHUB_PEM_PATH)"
GITHUB_API_URL="$(read_env_setting GROUNDCONTROL_GITHUB_API_URL)"
GITHUB_API_URL="${GITHUB_API_URL:-https://api.github.com}"
CONTROL_TOKEN_FILE="$(read_env_setting GROUNDCONTROL_ADMIN_TOKEN_FILE)"
if [[ -z "$CONTROL_TOKEN_FILE" ]]; then
  CONTROL_TOKEN_FILE="$(read_env_setting GROUNDCONTROL_LEAD_TOOLS_TOKEN_FILE)"
fi

GH_TOKEN=""
if [[ -n "$APP_ID" && -n "$PEM_PATH" ]]; then
  if [[ ! -r "$PEM_PATH" ]]; then
    log "ERROR: GitHub App PEM is not readable: $PEM_PATH"
    exit 1
  fi
  GH_TOKEN="$(mint_github_app_token "$APP_ID" "$PEM_PATH" "$GITHUB_API_URL" "$GC_REPO_SLUG")"
  ASKPASS_SCRIPT="$(mktemp "${TMPDIR:-/tmp}/gc-git-askpass.XXXXXX")"
  chmod 0700 "$ASKPASS_SCRIPT"
  cat > "$ASKPASS_SCRIPT" <<'SH'
#!/usr/bin/env bash
case "${1:-}" in
  *Username*) printf '%s\n' "x-access-token" ;;
  *) printf '%s\n' "${GC_GIT_TOKEN:-}" ;;
esac
SH
fi

run_git() {
  if [[ -n "$GH_TOKEN" && -n "$ASKPASS_SCRIPT" ]]; then
    GIT_TERMINAL_PROMPT=0 GIT_ASKPASS="$ASKPASS_SCRIPT" GC_GIT_TOKEN="$GH_TOKEN" git "$@"
  else
    GIT_TERMINAL_PROMPT=0 git "$@"
  fi
}

if [[ ! -d "$REPO_DIR/.git" ]]; then
  log "Cloning $GC_REPO_URL into $REPO_DIR"
  run_git clone --branch main --single-branch "$GC_REPO_URL" "$REPO_DIR"
else
  run_git -C "$REPO_DIR" fetch --quiet origin main
fi

if [[ -n "$GC_TARGET_SHA" ]]; then
  TARGET_SHA="$GC_TARGET_SHA"
  if ! git -C "$REPO_DIR" cat-file -e "${TARGET_SHA}^{commit}" 2>/dev/null; then
    run_git -C "$REPO_DIR" fetch --quiet origin "$TARGET_SHA"
  fi
else
  TARGET_SHA="$(git -C "$REPO_DIR" rev-parse origin/main)"
fi

DEPLOYED_SHA=""
if [[ -f "$CURRENT_LINK/SHA" ]]; then
  DEPLOYED_SHA="$(tr -d '[:space:]' < "$CURRENT_LINK/SHA")"
fi

if [[ "$TARGET_SHA" == "$DEPLOYED_SHA" ]]; then
  release_landing_hold "${TARGET_SHA:0:7} is already deployed"
  rm -f "$DEFER_MARKER"
  exit 0
fi

if grep -qxF "$TARGET_SHA" "$FAILED_SHAS"; then
  log "Skipping $TARGET_SHA (previously failed startup healthcheck; listed in $FAILED_SHAS)"
  release_landing_hold "${TARGET_SHA:0:7} previously failed its startup healthcheck"
  exit 0
fi

if [[ "$GC_REQUIRE_GREEN_CI" == "true" ]]; then
  if [[ -n "$GH_TOKEN" ]]; then
    CI_STATE="$(check_runs_state_with_token "$GITHUB_API_URL" "$GC_REPO_SLUG" "$TARGET_SHA")"
  elif command -v gh >/dev/null 2>&1; then
    CI_STATE="$(gh api "repos/${GC_REPO_SLUG}/commits/${TARGET_SHA}/check-runs" --jq '
      (.check_runs // []) as $runs |
      if ($runs | length) == 0 then "none"
      elif any($runs[]; .status != "completed") then "pending"
      elif all($runs[]; (.conclusion == "success" or .conclusion == "skipped" or .conclusion == "neutral")) then "green"
      else "red"
      end
    ')"
  else
    log "ERROR: neither GitHub App credentials (GROUNDCONTROL_GITHUB_APP_ID/GROUNDCONTROL_GITHUB_PEM_PATH) nor gh CLI are available to verify main CI"
    exit 1
  fi
  if [[ "$CI_STATE" != "green" ]]; then
    log "Holding deploy of ${TARGET_SHA:0:7}: GitHub Actions CI on main is '$CI_STATE'"
    release_landing_hold "main CI for ${TARGET_SHA:0:7} is '$CI_STATE'"
    exit 0
  fi
fi

# Drop GitHub installation token and askpass helper before building or restarting.
GH_TOKEN=""
if [[ -n "$ASKPASS_SCRIPT" && -f "$ASKPASS_SCRIPT" ]]; then
  rm -f "$ASKPASS_SCRIPT"
  ASKPASS_SCRIPT=""
fi

git -C "$REPO_DIR" checkout --quiet --force "$TARGET_SHA"
RELEASE_DIR="$GC_DEPLOY_ROOT/releases/$TARGET_SHA"
if release_is_staged "$RELEASE_DIR" "$TARGET_SHA"; then
  log "Reusing prepared release ${TARGET_SHA:0:7} from $RELEASE_DIR (current: ${DEPLOYED_SHA:-none}); skipping Maven build"
else
  log "Preparing release ${TARGET_SHA:0:7} (current: ${DEPLOYED_SHA:-none})"
  STAGING_DIR="${RELEASE_DIR}.staging.$$"
  rm -rf "$STAGING_DIR"
  mkdir -p "$STAGING_DIR"

  (
    cd "$REPO_DIR"
    ./mvnw -B -DskipTests clean package
  )
  cp -a "$REPO_DIR/target/quarkus-app" "$STAGING_DIR/quarkus-app"
  printf '%s\n' "$TARGET_SHA" > "$STAGING_DIR/SHA"
  rm -rf "$RELEASE_DIR"
  mv "$STAGING_DIR" "$RELEASE_DIR"
  STAGING_DIR=""
fi

# Check whether daemon was already paused before we touch it.
WAS_PAUSED="false"
DAEMON_UP="false"
if STATUS_JSON="$(curl -fsS --max-time 3 "${GC_API_BASE}/api/control/status" 2>/dev/null)"; then
  DAEMON_UP="true"
  if echo "$STATUS_JSON" | grep -q '"paused":true'; then
    WAS_PAUSED="true"
  fi
fi

if [[ "$DAEMON_UP" == "true" ]]; then
  INITIAL_RUNNING="$(read_status_count "$STATUS_JSON" runningAgents)"
  INITIAL_CLAIMED="$(read_status_count "$STATUS_JSON" claimedJobs)"
  if [[ "$INITIAL_RUNNING" != "0" || "$INITIAL_CLAIMED" != "0" ]]; then
    if [[ "$WAS_PAUSED" == "true" ]]; then
      log "Deferring deploy of ${TARGET_SHA:0:7}: daemon busy (runningAgents=${INITIAL_RUNNING}, claimedJobs=${INITIAL_CLAIMED}) and already paused; will retry on next updater tick"
      exit 0
    fi
    NOW_EPOCH="$(date +%s)"
    FIRST_DEFERRED=""
    if [[ -f "$DEFER_MARKER" ]]; then
      FIRST_DEFERRED="$(tr -d '[:space:]' < "$DEFER_MARKER")"
    fi
    if [[ ! "$FIRST_DEFERRED" =~ ^[0-9]+$ ]]; then
      FIRST_DEFERRED="$NOW_EPOCH"
      printf '%s\n' "$FIRST_DEFERRED" > "$DEFER_MARKER"
    fi
    DEFERRED_FOR=$(( NOW_EPOCH - FIRST_DEFERRED ))
    if (( GC_MAX_DEFER_SECONDS > 0 && DEFERRED_FOR < GC_MAX_DEFER_SECONDS )); then
      log "Deferring deploy of ${TARGET_SHA:0:7}: daemon busy (runningAgents=${INITIAL_RUNNING}, claimedJobs=${INITIAL_CLAIMED}); not draining so worker slots stay open (deferred ${DEFERRED_FOR}s of ${GC_MAX_DEFER_SECONDS}s cap); will retry on next updater tick"
      exit 0
    fi
    log "Deferral cap reached for ${TARGET_SHA:0:7} after ${DEFERRED_FOR}s (cap ${GC_MAX_DEFER_SECONDS}s); daemon busy (runningAgents=${INITIAL_RUNNING}, claimedJobs=${INITIAL_CLAIMED}); landing: holding new pickups and new steps until the steps in progress finish (waiting up to ${GC_DRAIN_TIMEOUT_SECONDS}s this tick)"
    printf '%s\n' "$TARGET_SHA" > "$LANDING_MARKER"
    api_post_control "/api/control/drain" || true
  elif [[ "$WAS_PAUSED" == "false" ]]; then
    log "Daemon idle; draining new pickups and re-verifying idle (drain timeout ${GC_DRAIN_TIMEOUT_SECONDS}s)"
    api_post_control "/api/control/drain" || true
  else
    log "Daemon already paused and idle; draining new pickups and re-verifying idle without changing pause state (drain timeout ${GC_DRAIN_TIMEOUT_SECONDS}s)"
    api_post_control "/api/control/drain" || true
  fi
  DRAINED="false"
  RUNNING="unknown"
  CLAIMED="unknown"
  DEADLINE=$(( $(date +%s) + GC_DRAIN_TIMEOUT_SECONDS ))
  while true; do
    if DRAIN_JSON="$(curl -fsS --max-time 3 "${GC_API_BASE}/api/control/status" 2>/dev/null)"; then
      RUNNING="$(read_status_count "$DRAIN_JSON" runningAgents)"
      CLAIMED="$(read_status_count "$DRAIN_JSON" claimedJobs)"
      if [[ "$RUNNING" == "0" && "$CLAIMED" == "0" ]]; then
        DRAINED="true"
        break
      fi
    else
      RUNNING="unknown"
      CLAIMED="unknown"
    fi
    if (( $(date +%s) >= DEADLINE )); then
      break
    fi
    log "Waiting for daemon to drain (runningAgents=${RUNNING}, claimedJobs=${CLAIMED})..."
    sleep 5
  done
  if [[ "$DRAINED" != "true" ]]; then
    if [[ -f "$LANDING_MARKER" ]]; then
      log "Still landing ${TARGET_SHA:0:7}: steps in progress have not finished after ${GC_DRAIN_TIMEOUT_SECONDS}s (runningAgents=${RUNNING}, claimedJobs=${CLAIMED}); keeping new pickups and new steps held; will continue on next updater tick"
      exit 0
    fi
    log "Deferring deploy of ${TARGET_SHA:0:7}: the daemon was still busy after ${GC_DRAIN_TIMEOUT_SECONDS}s after draining (runningAgents=${RUNNING}, claimedJobs=${CLAIMED}); undraining and will retry on next updater tick"
    api_post_control "/api/control/undrain" || true
    exit 0
  fi
fi

rm -f "$DEFER_MARKER" "$LANDING_MARKER"

OLD_TARGET=""
if [[ -L "$CURRENT_LINK" ]]; then
  OLD_TARGET="$(readlink -f "$CURRENT_LINK" || true)"
  if [[ -n "$OLD_TARGET" ]]; then
    ln -sfn "$OLD_TARGET" "$PREVIOUS_LINK"
  fi
fi

# Atomic symlink swap.
TMP_LINK="$GC_DEPLOY_ROOT/.current.tmp.$$"
ln -s "$RELEASE_DIR" "$TMP_LINK"
mv -Tf "$TMP_LINK" "$CURRENT_LINK"

log "Restarting ${GC_RESTART_CMD:-$GC_SERVICE_NAME} on ${TARGET_SHA:0:7}"
restart_service

HEALTHY="false"
HEALTH_DEADLINE=$(( $(date +%s) + GC_HEALTH_TIMEOUT_SECONDS ))
while (( $(date +%s) < HEALTH_DEADLINE )); do
  if curl -fsS --max-time 2 "${GC_API_BASE}/api/control/status" >/dev/null 2>&1; then
    HEALTHY="true"
    break
  fi
  sleep 1
done

if [[ "$HEALTHY" != "true" ]]; then
  log "ERROR: ${TARGET_SHA:0:7} failed healthcheck after ${GC_HEALTH_TIMEOUT_SECONDS}s — rolling back!"
  printf '%s\n' "$TARGET_SHA" >> "$FAILED_SHAS"
  if [[ -n "$OLD_TARGET" && -d "$OLD_TARGET" ]]; then
    TMP_ROLLBACK="$GC_DEPLOY_ROOT/.current.rollback.$$"
    ln -s "$OLD_TARGET" "$TMP_ROLLBACK"
    mv -Tf "$TMP_ROLLBACK" "$CURRENT_LINK"
    restart_service || true
    log "Rolled back to $(basename "$OLD_TARGET")"
  fi
  exit 1
fi

# No control calls after restart: the daemon restores its own persisted pause state, and the in-memory drain clears on restart.

if [[ -f "$REPO_DIR/deploy/deploy-release.sh" ]]; then
  install -m 0755 "$REPO_DIR/deploy/deploy-release.sh" "$GC_DEPLOY_ROOT/current-deploy-release.sh"
fi

log "Deployed ${TARGET_SHA:0:7} successfully."

# Prune old releases (keep active current/previous + latest $GC_KEEP_RELEASES).
CUR_REAL="$(readlink -f "$CURRENT_LINK" || true)"
PREV_REAL="$(readlink -f "$PREVIOUS_LINK" || true)"
mapfile -t OLD_RELEASES < <(ls -1dt "$GC_DEPLOY_ROOT/releases"/* 2>/dev/null | tail -n +"$((GC_KEEP_RELEASES + 1))")
for dir in "${OLD_RELEASES[@]:-}"; do
  [[ -z "$dir" ]] && continue
  if [[ "$dir" != "$CUR_REAL" && "$dir" != "$PREV_REAL" ]]; then
    rm -rf "$dir"
  fi
done
