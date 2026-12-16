#!/usr/bin/env bash
# tailscale-operator: set the node's Tailscale operator (one user per node) from env/<host>.env OPERATOR.
# The operator manages Tailscale without sudo, including Serve and Funnel port targets; serving files, directories or
# sockets still needs root (https://tailscale.com/docs/reference/troubleshooting/linux/linux-operator-permission).
set -euo pipefail
cd "$(dirname "$0")"
H=$(hostname -s); . "env/$H.env"
id "$OPERATOR" >/dev/null
cur=$(sudo tailscale debug prefs | python3 -c 'import json,sys; print(json.load(sys.stdin).get("OperatorUser",""))')
[ "$cur" = "$OPERATOR" ] || sudo tailscale set --operator="$OPERATOR"
echo "tailscale-operator: $(sudo tailscale debug prefs | python3 -c 'import json,sys; print(json.load(sys.stdin).get("OperatorUser",""))')"
