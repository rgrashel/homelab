#!/usr/bin/env bash
# Apply a stack from this repo.   Usage: ./apply.sh <stack> [host]
# With no host, applies to every host listed in stacks/<stack>/HOSTS. Runs on tasmania (the control node):
# tasmania itself is applied in place; other hosts get a copy in ~/.homelab/stacks/<stack> over SSH
# (hosts/tasmania/ssh_config). Refuses uncommitted changes, so what runs is always what git records.
set -euo pipefail
cd "$(dirname "$0")"
stack=${1:?usage: ./apply.sh <stack> [host]}
dir=stacks/$stack
[ -f "$dir/compose.yaml" ] || { echo "no such stack: $stack"; exit 1; }
if [ -n "$(git status --porcelain -- "$dir" apply.sh hosts)" ]; then echo "uncommitted changes: commit first"; exit 1; fi
hosts=${2:-$(cat "$dir/HOSTS")}
SSH="ssh -F hosts/tasmania/ssh_config"
self=$(hostname)

# Mounted config files can change without the container changing: make the service re-read them.
# A just-recreated container needs a few seconds before it listens, so retry.
RELOAD_ALLOY='for i in $(seq 1 20); do curl -fsS -X POST 127.0.0.1:12345/-/reload >/dev/null 2>&1 && exit 0; sleep 1; done; echo "alloy did not reload"; exit 1'
reload_config() {
  case $stack in
    alloy) if [ -n "$1" ]; then $SSH "$1" "$RELOAD_ALLOY"; else bash -c "$RELOAD_ALLOY"; fi ;;
  esac
}

apply_local() {
  HOMELAB_HOST=$self docker compose -f "$dir/compose.yaml" config -q
  case $stack in
    monitoring)
      # Secrets: decrypted from the sops file in git (age key in ~/.config/sops/age/keys.txt) into secrets/ (git-ignored).
      install -d -m 700 "$dir/secrets"
      (umask 077; sops decrypt --extract '["grafana_admin_password"]' "$dir/secrets.sops.yaml" > "$dir/secrets/grafana-admin-password")
      docker run --rm --entrypoint promtool -v "$PWD/$dir/prometheus:/etc/prometheus:ro" \
        "$(docker compose -f "$dir/compose.yaml" config --images | grep prometheus)" check config /etc/prometheus/prometheus.yml
      # The generated dashboards must match their generator.
      t=$(mktemp -d); python3 "$dir/grafana/make-dashboards.py" "$t/dashboards" >/dev/null
      for f in "$t"/dashboards/*/*.json; do
        rel=${f#"$t"/dashboards/}
        cmp -s "$f" "$dir/grafana/dashboards/$rel" || { echo "stale: $rel (run grafana/make-dashboards.py grafana/dashboards)"; rm -rf "$t"; exit 1; }
      done
      rm -rf "$t"
      docker compose -f "$dir/compose.yaml" up -d --remove-orphans
      # Grafana reads provisioning only at start: restart it when those files changed since the last apply.
      h=$(find "$dir/grafana" -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -c1-16)
      if [ "$(cat "$dir/.grafana-applied" 2>/dev/null)" != "$h" ]; then docker compose -f "$dir/compose.yaml" restart grafana; echo "$h" > "$dir/.grafana-applied"; fi
      curl -fsS -X POST 127.0.0.1:9090/-/reload >/dev/null 2>&1 || true
      # Nightly backup to greenland: the timer units come from the repo.
      for u in "$dir"/systemd/*; do sudo install -m 0644 "$u" /etc/systemd/system/; done
      sudo systemctl daemon-reload
      sudo systemctl enable --now homelab-backup-monitoring.timer >/dev/null 2>&1
      ;;
    *) HOMELAB_HOST=$self docker compose -f "$dir/compose.yaml" up -d --remove-orphans
       reload_config "" ;;
  esac
}

apply_remote() {
  local h=$1
  $SSH "$h" "mkdir -p .homelab/stacks/$stack"
  rsync -a --delete -e "$SSH" --exclude ".grafana-applied" "$dir/" "$h:.homelab/stacks/$stack/"
  $SSH "$h" "cd .homelab/stacks/$stack && HOMELAB_HOST=$h docker compose config -q && HOMELAB_HOST=$h docker compose up -d --remove-orphans"
  reload_config "$h"
}

for h in $hosts; do
  grep -qw "$h" "$dir/HOSTS" || { echo "$h is not listed in $dir/HOSTS"; exit 1; }
  echo "== $stack -> $h"
  if [ "$h" = "$self" ]; then apply_local; else apply_remote "$h"; fi
done
echo "applied $stack ($hosts) at $(git rev-parse --short HEAD) $(date -u +%FT%TZ)"
