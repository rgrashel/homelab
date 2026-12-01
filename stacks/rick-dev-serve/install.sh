#!/usr/bin/env bash
# Runs ON rick-dev as rick (apply.sh): tailnet-only HTTPS for the shirelto workstation dev stack Rick runs in this VM
# (Rick 2026-11-20, a request from his Codex session there). The dev stack keeps its loopback bindings; Tailscale Serve
# terminates HTTPS with the tailnet certificate and proxies:
#   https://rick-dev.tail6fa71e.ts.net/        -> 127.0.0.1:15174  app (Vite; WebSocket upgrades pass for hot reload)
#   https://rick-dev.tail6fa71e.ts.net:8443/   -> 127.0.0.1:18333  document storage (Host, path and query preserved)
#   https://rick-dev.tail6fa71e.ts.net:5443/   -> 127.0.0.1:5179   Rick's website dev server (Vite, an agent session; Rick 2026-11-30)
# Funnel stays off (checked: the apply fails if any route has it), so nothing here is reachable from the internet.
# Refuses to replace a Serve route it did not set.
set -euo pipefail
cd "$(dirname "$0")"
declare -A want=([443]=http://127.0.0.1:15174 [8443]=http://127.0.0.1:18333 [5443]=http://127.0.0.1:5179)
cur=$(sudo tailscale serve status --json)
# Retired 2026-12-01 (Rick: "We don't need anything mailpit specific"): the Mailpit gate (Caddy container mailpit-gate)
# and its :10000 route. Removed here if still present; these lines can go once this apply has run on rick-dev.
if [ "$(echo "$cur" | jq -r '.Web["rick-dev.tail6fa71e.ts.net:10000"].Handlers["/"].Proxy // empty')" = http://127.0.0.1:18026 ]; then
  sudo tailscale serve --https=10000 off >/dev/null; fi
if docker inspect mailpit-gate >/dev/null 2>&1; then docker rm -f mailpit-gate >/dev/null; fi
for port in 443 8443 5443; do
  have=$(echo "$cur" | jq -r --arg hp "rick-dev.tail6fa71e.ts.net:$port" '.Web[$hp].Handlers["/"].Proxy // empty')
  if [ -n "$have" ] && [ "$have" != "${want[$port]}" ]; then echo "rick-dev-serve: port $port already serves $have; not replacing"; exit 1; fi
  [ "$have" = "${want[$port]}" ] || sudo tailscale serve --bg --https=$port "${want[$port]}" >/dev/null
done
funnel=$(sudo tailscale serve status --json | jq -r '.AllowFunnel // {} | length')
[ "$funnel" = 0 ] || { echo "rick-dev-serve: Funnel is ON for $funnel route(s); turn it off"; exit 1; }
echo "rick-dev-serve: Funnel off"
sudo tailscale serve status
