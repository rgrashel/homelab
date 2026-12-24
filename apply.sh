#!/usr/bin/env bash
# Apply a stack from this repo.   Usage: ./apply.sh <stack> [host]   (APPLY_USER=<user> to log in as another user)
# With no host, applies to every host listed in stacks/<stack>/HOSTS. Runs on tasmania (the control node):
# tasmania itself is applied in place; other hosts get a copy in ~/.homelab/stacks/<stack> over SSH
# (hosts/tasmania/ssh_config). Refuses uncommitted changes, so what runs is always what git records.
set -euo pipefail
cd "$(dirname "$0")"
stack=${1:?usage: ./apply.sh <stack> [host]}
dir=stacks/$stack
# A stack is either a compose project (compose.yaml) or a host install (install.sh, run on the target machine).
[ -f "$dir/compose.yaml" ] || [ -x "$dir/install.sh" ] || { echo "no such stack: $stack"; exit 1; }
if [ -n "$(git status --porcelain -- "$dir" apply.sh hosts)" ]; then echo "uncommitted changes: commit first"; exit 1; fi
hosts=${2:-$(cat "$dir/HOSTS")}
if [ "$(id -un)" = "lab-lead" ] && [ -f hosts/tasmania/ssh_config.lab-lead ]; then
  SSH="ssh -F hosts/tasmania/ssh_config.lab-lead"
else
  SSH="ssh -F hosts/tasmania/ssh_config"
fi
# APPLY_USER=<user>: log in to the remote host as that user instead of the config's (lab-lead), for stacks that belong to
# a lead's own user (stacks/lead-users, security initiative step 8; lab-lead's key is in its authorized_keys).
if [ -n "${APPLY_USER:-}" ]; then
  [[ $APPLY_USER =~ ^[a-z][a-z0-9-]*$ ]] || { echo "bad APPLY_USER"; exit 1; }
  SSH="$SSH -l $APPLY_USER"
fi
self=$(hostname)

# Mounted config files can change without the container changing: make the service re-read them.
# A just-recreated container needs a few seconds before it listens, so retry.
RELOAD_ALLOY='for i in $(seq 1 20); do curl -fsS -X POST 127.0.0.1:12345/-/reload >/dev/null 2>&1 && exit 0; sleep 1; done; echo "alloy did not reload"; exit 1'
reload_config() {
  case $stack in
    alloy) if [ -n "$1" ]; then $SSH "$1" "$RELOAD_ALLOY"; else bash -c "$RELOAD_ALLOY"; fi ;;
    # Caddy (admin API off) reads its Caddyfile only at start: restart it when caddy/ changed since the last apply.
    lab)
      h=$(find "$dir/caddy" "$dir/dnsmasq" "$dir/site" -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -c1-16)
      if [ "$(cat "$dir/.config-applied" 2>/dev/null)" != "$h" ]; then docker compose -f "$dir/compose.yaml" restart caddy dns; echo "$h" > "$dir/.config-applied"; fi ;;
    # LiteLLM reads config/ only at start: restart it when those files changed since the last apply.
    litellm)
      h=$(find "$dir/config" -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -c1-16)
      if [ "$(cat "$dir/.config-applied" 2>/dev/null)" != "$h" ]; then docker compose -f "$dir/compose.yaml" restart litellm; echo "$h" > "$dir/.config-applied"; fi ;;
    # The apt cache (nginx) reads apt-cache.conf only at start: restart it when the file changed. Not a reload: rsync
    # replaces the file, and a single-file bind mount keeps showing the container the old one until it restarts.
    package-proxy)
      h=$(sha256sum "$dir/config/apt-cache.conf" | cut -c1-16)
      cmd='docker restart apt-proxy >/dev/null'
      if [ "$(cat "$dir/.config-applied" 2>/dev/null)" != "$h" ]; then
        if [ -n "$1" ]; then $SSH "$1" "$cmd"; else bash -c "$cmd"; fi && echo "$h" > "$dir/.config-applied"
      fi ;;
  esac
}

apply_local() {
  # Secrets: each stack's render-secrets.sh decrypts its sops file (age key in ~/.config/sops/age/keys.txt)
  # into the stack's secrets/ folder (git-ignored, mode 600).
  if [ -x "$dir/render-secrets.sh" ]; then HOMELAB_HOST=$self "$dir/render-secrets.sh"; fi
  if [ -f "$dir/env/$self.env" ]; then cp "$dir/env/$self.env" "$dir/.env"; fi
  if [ ! -f "$dir/compose.yaml" ]; then (cd "$dir" && HOMELAB_HOST=$self ./install.sh); return; fi
  HOMELAB_HOST=$self docker compose -f "$dir/compose.yaml" config -q
  if [ "$stack" = monitoring ]; then
    docker run --rm --entrypoint promtool -v "$PWD/$dir/prometheus:/etc/prometheus:ro" \
      "$(docker compose -f "$dir/compose.yaml" config --images | grep prometheus)" check config /etc/prometheus/prometheus.yml
    # The generated dashboards must match their generator.
    t=$(mktemp -d); python3 "$dir/grafana/make-dashboards.py" "$t/dashboards" >/dev/null
    for f in "$t"/dashboards/*/*.json; do
      rel=${f#"$t"/dashboards/}
      cmp -s "$f" "$dir/grafana/dashboards/$rel" || { echo "stale: $rel (run grafana/make-dashboards.py grafana/dashboards)"; rm -rf "$t"; exit 1; }
    done
    rm -rf "$t"
  fi
  # Stacks that build their own image (lab): rebuild so a Dockerfile change is applied like any other change.
  if grep -q "^    build:" "$dir/compose.yaml"; then HOMELAB_HOST=$self docker compose -f "$dir/compose.yaml" build --quiet; fi
  HOMELAB_HOST=$self docker compose -f "$dir/compose.yaml" up -d --remove-orphans
  if [ "$stack" = monitoring ]; then
    # Grafana reads provisioning only at start: restart it when those files changed since the last apply.
    h=$(find "$dir/grafana" -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -c1-16)
    if [ "$(cat "$dir/.grafana-applied" 2>/dev/null)" != "$h" ]; then docker compose -f "$dir/compose.yaml" restart grafana; echo "$h" > "$dir/.grafana-applied"; fi
    curl -fsS -X POST 127.0.0.1:9090/-/reload >/dev/null 2>&1 || true
    # The OTLP logs gateway reads otel/ only at start: restart it when that changed.
    h=$(find "$dir/otel" -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -c1-16)
    if [ "$(cat "$dir/.otel-applied" 2>/dev/null)" != "$h" ]; then docker compose -f "$dir/compose.yaml" restart otel-gateway; echo "$h" > "$dir/.otel-applied"; fi
  fi
  # Timers (nightly backups) come from the stack's systemd/ folder.
  if [ -d "$dir/systemd" ]; then
    # Through stacks/lab-user's checking helper when the host has it (lab-lead may run only that), else as before.
    if [ -x /usr/local/sbin/homelab-install-units ]; then sudo -n /usr/local/sbin/homelab-install-units "$(realpath "$dir/systemd")"
    else
      for u in "$dir"/systemd/*; do sudo install -m 0644 "$u" /etc/systemd/system/; done
      sudo systemctl daemon-reload
      for t in "$dir"/systemd/*.timer; do sudo systemctl enable --now "$(basename "$t")" >/dev/null 2>&1; done
    fi
  fi
  reload_config ""
  # A stack's own settings that live inside its data (not in compose): its post-apply.sh, if any.
  if [ -x "$dir/post-apply.sh" ]; then "$dir/post-apply.sh"; fi
}

# Installs a remote stack's systemd/ units and enables its timers ($1 = stack); run through ssh as: bash -c "$REMOTE_UNITS" _ <stack>
# (through stacks/lab-user's checking helper when the host has it, as in apply_local).
REMOTE_UNITS='bash -c '"'"'cd .homelab/stacks/$1/systemd && if [ -x /usr/local/sbin/homelab-install-units ]; then sudo -n /usr/local/sbin/homelab-install-units "$PWD"; else for u in *; do sudo install -m 0644 "$u" /etc/systemd/system/; done && sudo systemctl daemon-reload && for t in *.timer; do [ -e "$t" ] && sudo systemctl enable --now "$t" >/dev/null; done; echo "units installed: $(ls | tr "\n" " ")"; fi'"'"' _'
apply_remote() {
  local h=$1
  $SSH "$h" "mkdir -p .homelab/stacks/$stack"
  # Secrets a remote host needs are rendered here for that host only (HOMELAB_HOST), shipped, then removed here.
  if [ -x "$dir/render-secrets.sh" ]; then HOMELAB_HOST=$h "$dir/render-secrets.sh"; fi
  rsync -a --delete -e "$SSH" --exclude ".grafana-applied" --exclude ".config-applied" "$dir/" "$h:.homelab/stacks/$stack/"
  if [ -x "$dir/render-secrets.sh" ]; then
    if grep -qw "$self" "$dir/HOSTS"; then HOMELAB_HOST=$self "$dir/render-secrets.sh"; else rm -rf "$dir/secrets"; fi
  fi
  # Per-machine settings: env/<host>.env becomes the stack's .env on that machine (compose reads it for ${VARS}).
  if [ -f "$dir/env/$h.env" ]; then $SSH "$h" "cp .homelab/stacks/$stack/env/$h.env .homelab/stacks/$stack/.env"; fi
  # An RGB-only change must never reinstall the controller or reapply a fan curve.
  if [ "$stack" = openlinkhub ] && [ "${OPENLINKHUB_LIGHTS_ONLY:-0}" = 1 ]; then
    $SSH "$h" "cd .homelab/stacks/$stack && ./install.sh --lights-only"
    return
  fi
  if [ ! -f "$dir/compose.yaml" ]; then $SSH "$h" "cd .homelab/stacks/$stack && HOMELAB_HOST=$h ./install.sh"; return; fi
  local build=""; if grep -q "^    build:" "$dir/compose.yaml"; then build="HOMELAB_HOST=$h docker compose build --quiet && "; fi
  $SSH "$h" "cd .homelab/stacks/$stack && HOMELAB_HOST=$h docker compose config -q && ${build}HOMELAB_HOST=$h docker compose up -d --remove-orphans"
  # Timers from the stack's systemd/ folder, as apply_local does (2026-11-11: local-registry's cleanup timer was never
  # installed on australia because remote applies skipped this).
  if [ -d "$dir/systemd" ]; then $SSH "$h" "$REMOTE_UNITS" "$stack"; fi
  reload_config "$h"
}

for h in $hosts; do
  grep -qw "$h" "$dir/HOSTS" || { echo "$h is not listed in $dir/HOSTS"; exit 1; }
  echo "== $stack -> $h"
  if [ "$h" = "$self" ]; then [ -z "${APPLY_USER:-}" ] || { echo "APPLY_USER is for remote hosts"; exit 1; }; apply_local; else apply_remote "$h"; fi
done
echo "applied $stack ($hosts${APPLY_USER:+ as $APPLY_USER}) at $(git rev-parse --short HEAD) $(date -u +%FT%TZ)"
