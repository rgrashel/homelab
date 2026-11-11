#!/usr/bin/env bash
# set-leads-app.sh : store the leads' read-only GitHub App (shirelto-leads-reader) encrypted in tools/github/secrets.sops.yaml:
# app id, and the private key pasted in (hidden; end with the -----END ... KEY----- line). Rick runs it on tasmania.
# Checks the key with GitHub (finds the app's installation on org shirelto and its permissions) before saving.
set -euo pipefail
cd "$(dirname "$0")"
read -rp "App ID (number on the app's General page): " APP; [[ $APP =~ ^[0-9]+$ ]] || { echo "not a number; nothing saved" >&2; exit 1; }
echo "Paste the private key (.pem contents), then press Enter (input hidden):"
KEY=""; while IFS= read -rs line; do KEY+="$line"$'\n'; [[ $line == -----END*KEY----- ]] && break; done
[[ $KEY == -----BEGIN*PRIVATE\ KEY-----* ]] || { echo "that is not a PEM private key; nothing saved" >&2; exit 1; }
t=$(mktemp); trap 'rm -f "$t"' EXIT; printf '%s' "$KEY" > "$t"
b64() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
now=$(date +%s); h=$(printf '{"alg":"RS256","typ":"JWT"}' | b64); p=$(printf '{"iat":%d,"exp":%d,"iss":"%s"}' $((now-60)) $((now+540)) "$APP" | b64)
s=$(printf '%s.%s' "$h" "$p" | openssl dgst -sha256 -sign "$t" -binary | b64)
inst=$(printf 'Authorization: Bearer %s.%s.%s\n' "$h" "$p" "$s" | curl -fsS -H @- https://api.github.com/app/installations) \
  || { echo "GitHub rejected the app ID or key; nothing saved" >&2; exit 1; }
read -r ID PERMS < <(python3 -c 'import json,sys; d=[i for i in json.load(sys.stdin) if i["account"]["login"]=="shirelto"]; print(d[0]["id"], json.dumps(d[0]["permissions"])) if d else print("none -")' <<<"$inst")
[ "$ID" != none ] || { echo "the app is not installed on org shirelto yet (Install App -> shirelto); nothing saved" >&2; exit 1; }
echo "installation $ID on shirelto, permissions: $PERMS"
case "$PERMS" in *write*) echo "WARNING: the app has a write permission; it should be read-only" >&2;; esac
[ -f secrets.sops.yaml ] || { printf 'leads_app_id: x\n' > secrets.sops.yaml; sops encrypt -i secrets.sops.yaml; }
printf '"%s"' "$APP" | sops set --value-stdin secrets.sops.yaml '["leads_app_id"]'
printf '"%s"' "$ID"  | sops set --value-stdin secrets.sops.yaml '["leads_app_installation_id"]'
python3 -c 'import json,sys; sys.stdout.write(json.dumps(open(sys.argv[1]).read()))' "$t" | sops set --value-stdin secrets.sops.yaml '["leads_app_private_key"]'
unset KEY; echo "saved in tools/github/secrets.sops.yaml"
