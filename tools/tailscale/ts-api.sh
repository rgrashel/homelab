#!/usr/bin/env bash
# ts-api.sh METHOD PATH [JSON] : call the Tailscale API as the homelab's OAuth client (tools/tailscale/secrets.sops.yaml).
#   ts-api.sh GET /tailnet/-/devices
#   ts-api.sh DELETE /device/<id>
#   ts-api.sh POST /tailnet/-/keys '{"capabilities":{"devices":{"create":{"reusable":true,"tags":["tag:x"]}}}}'
# The short-lived access token never touches disk or a command line.
set -euo pipefail
cd "$(dirname "$0")"
m=${1:?method}; p=${2:?path}; body=${3:-}
x() { sops decrypt --extract "[\"$1\"]" secrets.sops.yaml; }
tok=$(printf 'client_id=%s&client_secret=%s' "$(x oauth_client_id)" "$(x oauth_client_secret)" \
      | curl -sS -d @- https://api.tailscale.com/api/v2/oauth/token | python3 -c 'import json,sys; print(json.load(sys.stdin)["access_token"])')
printf 'Authorization: Bearer %s\n' "$tok" | curl -sS -X "$m" -H @- ${body:+-H 'Content-Type: application/json' --data "$body"} \
  "https://api.tailscale.com/api/v2$p"
