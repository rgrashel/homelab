#!/usr/bin/env bash
# Runs ON the host (apply.sh): installs the distro packages listed in ./packages (comments and blank lines ignored).
set -euo pipefail
cd "$(dirname "$0")"
need=""; for p in $(sed 's/#.*//' packages); do dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"; done
if [ -n "$need" ]; then
  sudo apt-get update -qq
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends $need >/dev/null
  echo "dev-tools: installed$need"
fi
echo "dev-tools: $(for p in $(sed 's/#.*//' packages); do printf '%s %s; ' "$p" "$(dpkg-query -W -f='${Version}' "$p")"; done)"

# MySQL client option file for shirelto-lead: read-only login to local's MySQL over the tailnet (2026-11-16).
# Used only as: mysql --defaults-extra-file=~/.config/shirelto-local-readonly/my.cnf
# Not for the loop's user ground-control (ground-control#2835): MySQL is not in the loop's tool list (ground-control-lead 2026-12-13).
if [ -s secrets/database_readonly_password ] && [ "$(id -un)" != ground-control ]; then
  d=~/.config/shirelto-local-readonly; install -d -m 700 "$d"
  t=$(mktemp); chmod 600 "$t"
  printf '[client]\nuser=shirelto-readonly\npassword=%s\nhost=env-router-local.tail6fa71e.ts.net\nport=3306\n' "$(cat secrets/database_readonly_password)" > "$t"
  if cmp -s "$t" "$d/my.cnf"; then rm -f "$t"; else install -m 600 "$t" "$d/my.cnf"; rm -f "$t"; echo "dev-tools: updated $d/my.cnf"; fi
fi

rm -rf secrets

# Subnet routes: reach dev's VPC (10.1.0.0/16, advertised by env-router-dev) over the tailnet, for shirelto-lead's
# read-only sign-in to dev's Aurora on 3306 (Rick: read-only DB access in every environment "over the tailnet", 2026-11-15).
# The tailnet policy already allows it (grants * -> *). Also accepts tasmania's BMC /32 route; harmless here.
if [ "$(tailscale debug prefs | python3 -c 'import json,sys; print(json.load(sys.stdin)["RouteAll"])')" != True ]; then
  sudo tailscale set --accept-routes; echo "dev-tools: tailscale now accepts subnet routes"
fi

# Cache addresses for everything that builds here (the loop's builders and verifies, experiments, the leads): one
# lab-managed file, the same values the CI runners get (stacks/ci-runner, package-proxy). shirelto-lead 2026-11-26: a
# builder without npm_config_registry spent ~40 of 128 commands hunting for the npm cache. Source it; don't copy the values.
install -d -m 755 "$HOME/.config/homelab"
cat > "$HOME/.config/homelab/caches.env.tmp" <<'ENV'
# Written by homelab stack dev-tools. Australia's package caches (stack package-proxy), tailnet only.
npm_config_registry=http://100.86.175.2:4873/
MVNW_REPOURL=http://100.86.175.2:5007/central
IMAGE_CACHE_DOCKERHUB=australia.tail6fa71e.ts.net:5006
IMAGE_CACHE_MCR=australia.tail6fa71e.ts.net:5008
RIE_CACHE=australia.tail6fa71e.ts.net:5010
ENV
mv -f "$HOME/.config/homelab/caches.env.tmp" "$HOME/.config/homelab/caches.env"; chmod 644 "$HOME/.config/homelab/caches.env"

# shellcheck, pinned (2026-11-26, ground-control-lead for check-pipeline.sh / shirelto #1277): the official release
# binary into ~/.local/bin (on the roles' PATH, next to actionlint), checked by sha256. The CI runners get the same version.
SHELLCHECK=0.11.0
SHELLCHECK_SHA256=8c3be12b05d5c177a04c29e3c78ce89ac86f1595681cab149b65b97c4e227198   # shellcheck-v0.11.0.linux.x86_64.tar.xz
if [ "$("$HOME/.local/bin/shellcheck" --version 2>/dev/null | sed -n 's/^version: //p')" != "$SHELLCHECK" ]; then
  d=$(mktemp -d)
  curl -fsSL -o "$d/sc.tar.xz" "https://github.com/koalaman/shellcheck/releases/download/v$SHELLCHECK/shellcheck-v$SHELLCHECK.linux.x86_64.tar.xz"
  echo "$SHELLCHECK_SHA256  $d/sc.tar.xz" | sha256sum -c --quiet
  tar -xJf "$d/sc.tar.xz" -C "$d"; install -d "$HOME/.local/bin"; install -m 755 "$d/shellcheck-v$SHELLCHECK/shellcheck" "$HOME/.local/bin/shellcheck"; rm -rf "$d"
  echo "dev-tools: shellcheck $SHELLCHECK installed"
fi
echo "dev-tools: shellcheck $("$HOME/.local/bin/shellcheck" --version | sed -n 's/^version: //p')"

# Claude Code, pinned (2026-11-19): its auto-updater is off for the leads and the loop (DISABLE_AUTOUPDATER=1; it reinstalled
# the same version every few minutes and launches during the swap found no `claude`). Bump CLAUDE_CODE here and apply when
# nothing is running: npm replaces the files in place, so a launch during the install can fail.
CLAUDE_CODE=2.1.331
nodebin=$(ls -d "$HOME"/.nvm/versions/node/*/bin 2>/dev/null | sort -V | tail -1)
if [ -n "$nodebin" ]; then
  have=$(PATH=$nodebin:$PATH claude --version 2>/dev/null | awk '{print $1}' || true)   # none yet on a new user
  if [ "$have" != "$CLAUDE_CODE" ]; then
    PATH=$nodebin:$PATH npm install --global --no-fund --no-audit --allow-scripts=@anthropic-ai/claude-code "@anthropic-ai/claude-code@$CLAUDE_CODE" >/dev/null && echo "dev-tools: claude-code $have -> $CLAUDE_CODE"
  fi
  echo "dev-tools: claude-code $(PATH=$nodebin:$PATH claude --version 2>/dev/null | awk '{print $1}') (pinned $CLAUDE_CODE)"
fi
