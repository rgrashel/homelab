#!/usr/bin/env bash
# Runs ON rick-dev as rick (apply.sh): RETIRES this stack (Rick 2026-12-01: "Drop those routes, please. I want to re-tool
# this."). Turns off the Tailscale Serve routes it set, only where they still point at its targets. The stack folder is
# deleted in the next commit, once this has run.
set -euo pipefail
declare -A was=([443]=http://127.0.0.1:15174 [8443]=http://127.0.0.1:18333 [5443]=http://127.0.0.1:5179)
cur=$(sudo tailscale serve status --json)
for port in 443 8443 5443; do
  have=$(echo "$cur" | jq -r --arg hp "rick-dev.tail6fa71e.ts.net:$port" '.Web[$hp].Handlers["/"].Proxy // empty')
  if [ "$have" = "${was[$port]}" ]; then sudo tailscale serve --https=$port off >/dev/null; echo "rick-dev-serve: :$port off"; fi
done
sudo tailscale serve status
