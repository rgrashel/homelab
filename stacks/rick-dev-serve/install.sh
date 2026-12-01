#!/usr/bin/env bash
# Runs ON rick-dev as rick (apply.sh): tailnet-only HTTPS for the shirelto workstation dev stack Rick runs in this VM
# (Rick 2026-11-20, a request from his Codex session there). The dev stack keeps its loopback bindings; Tailscale Serve
# terminates HTTPS with the tailnet certificate and proxies:
#   https://rick-dev.tail6fa71e.ts.net/        -> 127.0.0.1:15174  app (Vite; WebSocket upgrades pass for hot reload)
#   https://rick-dev.tail6fa71e.ts.net:8443/   -> 127.0.0.1:18333  document storage (Host, path and query preserved)
#   https://rick-dev.tail6fa71e.ts.net:10000/  -> 127.0.0.1:18026  Mailpit gate (Caddyfile) -> 127.0.0.1:18025
#   https://rick-dev.tail6fa71e.ts.net:5443/   -> 127.0.0.1:5179   Rick's website dev server (Vite, an agent session; Rick 2026-11-30)
# Funnel stays off (checked: the apply fails if any route has it), so nothing here is reachable from the internet.
# Refuses to replace a Serve route it did not set. apply.sh runs this file (the stack has no compose.yaml); it starts
# gate.compose.yaml itself.
set -euo pipefail
cd "$(dirname "$0")"
docker compose -f gate.compose.yaml up -d --remove-orphans --quiet-pull >/dev/null 2>&1
docker compose -f gate.compose.yaml restart mailpit-gate >/dev/null 2>&1   # Caddy reads the Caddyfile only at start
declare -A want=([443]=http://127.0.0.1:15174 [8443]=http://127.0.0.1:18333 [10000]=http://127.0.0.1:18026 [5443]=http://127.0.0.1:5179)
cur=$(sudo tailscale serve status --json)
# Retired: :3443 served dsh web (stack dsh-cli, removed 2026-12-01). Turn it off if it still points there; this line can
# go once the apply has run on rick-dev.
[ "$(echo "$cur" | jq -r '.Web["rick-dev.tail6fa71e.ts.net:3443"].Handlers["/"].Proxy // empty')" = http://127.0.0.1:3081 ] && sudo tailscale serve --https=3443 off >/dev/null
for port in 443 8443 10000 5443; do
  have=$(echo "$cur" | jq -r --arg hp "rick-dev.tail6fa71e.ts.net:$port" '.Web[$hp].Handlers["/"].Proxy // empty')
  if [ -n "$have" ] && [ "$have" != "${want[$port]}" ]; then echo "rick-dev-serve: port $port already serves $have; not replacing"; exit 1; fi
  [ "$have" = "${want[$port]}" ] || sudo tailscale serve --bg --https=$port "${want[$port]}" >/dev/null
done
funnel=$(sudo tailscale serve status --json | jq -r '.AllowFunnel // {} | length')
[ "$funnel" = 0 ] || { echo "rick-dev-serve: Funnel is ON for $funnel route(s); turn it off"; exit 1; }
echo "rick-dev-serve: gate $(docker inspect -f '{{.State.Status}}' mailpit-gate), Funnel off"
sudo tailscale serve status
