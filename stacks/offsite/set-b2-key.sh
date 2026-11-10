#!/usr/bin/env bash
# Rick runs this once: stores the Backblaze B2 application key in secrets.sops.yaml (encrypted for the home lab
# age key). Nothing is echoed or written in clear text.
#   ssh -t rick@100.111.97.35 ~/homelab/stacks/offsite/set-b2-key.sh
set -euo pipefail
cd "$(dirname "$0")"
read -rp  "B2 keyID: " id
read -rsp "B2 applicationKey (hidden): " key; echo
[ -n "$id" ] && [ -n "$key" ] || { echo "both are needed"; exit 1; }
[ -f secrets.sops.yaml ] || echo '{}' | sops encrypt --filename-override secrets.sops.yaml --input-type json --output-type yaml /dev/stdin > secrets.sops.yaml
printf '%s' "$id"  | python3 -c 'import json,sys;print(json.dumps(sys.stdin.read()))' | sops set --value-stdin secrets.sops.yaml '["b2_key_id"]'
printf '%s' "$key" | python3 -c 'import json,sys;print(json.dumps(sys.stdin.read()))' | sops set --value-stdin secrets.sops.yaml '["b2_application_key"]'
unset key
echo "stored (encrypted) in $(pwd)/secrets.sops.yaml"
