#!/usr/bin/env bash
# Apply a stack from this repo to the host it runs on.   Usage: ./apply.sh monitoring
# Validates first; refuses to apply uncommitted changes, so what runs is always what git records.
set -euo pipefail
cd "$(dirname "$0")"
stack=${1:?usage: ./apply.sh <stack>}
dir=stacks/$stack
[ -f "$dir/compose.yaml" ] || { echo "no such stack: $stack"; exit 1; }
if [ -n "$(git status --porcelain -- "$dir" apply.sh)" ]; then echo "uncommitted changes in $dir: commit first"; exit 1; fi
docker compose -f "$dir/compose.yaml" config -q
case $stack in
  monitoring)
    [ -s "$dir/secrets/grafana-admin-password" ] || { echo "missing $dir/secrets/grafana-admin-password (root-only file, not in git)"; exit 1; }
    docker run --rm --entrypoint promtool -v "$PWD/$dir/prometheus:/cfg:ro" \
      "$(docker compose -f "$dir/compose.yaml" config --images | grep prometheus)" check config /cfg/prometheus.yml
    docker compose -f "$dir/compose.yaml" up -d --remove-orphans
    curl -fsS -X POST 127.0.0.1:9090/-/reload >/dev/null 2>&1 || true
    sudo tailscale serve --bg --https=443 http://127.0.0.1:3000 >/dev/null
    ;;
  *) docker compose -f "$dir/compose.yaml" up -d --remove-orphans ;;
esac
echo "applied $stack at $(git rev-parse --short HEAD) $(date -u +%FT%TZ)"
