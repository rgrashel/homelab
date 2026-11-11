#!/usr/bin/env bash
# set-oauth-client.sh : store the homelab's Tailscale OAuth client (Rick creates it in the admin console: Settings ->
# Trust credentials -> Generate; scopes Devices Core write + Keys Auth Keys write) encrypted in
# tools/tailscale/secrets.sops.yaml. Input is hidden. Checks the client with Tailscale before saving.
set -euo pipefail
cd "$(dirname "$0")"
read -rsp "OAuth client ID: " ID; echo
read -rsp "OAuth client secret (tskey-client-...): " SEC; echo
[[ $SEC == tskey-client-* ]] || { echo "not a tskey-client- secret; nothing saved" >&2; exit 1; }
tok=$(printf 'client_id=%s&client_secret=%s' "$ID" "$SEC" | curl -sS -d @- https://api.tailscale.com/api/v2/oauth/token \
      | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("access_token",""))')
[ -n "$tok" ] || { echo "Tailscale rejected the client; nothing saved" >&2; exit 1; }
n=$(printf 'Authorization: Bearer %s\n' "$tok" | curl -sS -H @- https://api.tailscale.com/api/v2/tailnet/-/devices \
    | python3 -c 'import json,sys; print(len(json.load(sys.stdin).get("devices",[])))')
echo "client ok: sees $n devices"
[ -f secrets.sops.yaml ] || { printf 'oauth_client_id: x\n' > secrets.sops.yaml; sops encrypt -i secrets.sops.yaml; }
printf '"%s"' "$ID" | sops set --value-stdin secrets.sops.yaml '["oauth_client_id"]'
printf '"%s"' "$SEC" | sops set --value-stdin secrets.sops.yaml '["oauth_client_secret"]'
unset ID SEC tok
echo "saved in tools/tailscale/secrets.sops.yaml"
