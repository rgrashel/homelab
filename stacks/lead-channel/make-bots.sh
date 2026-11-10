#!/usr/bin/env bash
# One-time (idempotent): create a Mattermost bot per lead, put it in team "islands" and channel "leads",
# and store its access token in secrets.sops.yaml as token_<lead with _ for ->. Never prints a token.
# Run on tasmania as rick. A lead that already has a stored token is left alone.
set -euo pipefail
cd "$(dirname "$0")"
LEADS="lab-lead ground-control-lead shirelto-lead"
mm() { docker exec mattermost mmctl --local "$@"; }
[ -f secrets.sops.yaml ] || { echo '{}' | sops encrypt --filename-override secrets.sops.yaml --input-type json --output-type yaml /dev/stdin > secrets.sops.yaml; }
for lead in $LEADS; do
  key="token_${lead//-/_}"
  # mmctl local mode cannot "bot create" (a bot needs an owner), so: a plain user with a throwaway password, converted.
  if ! mm bot list --all 2>/dev/null | grep -q ": $lead("; then
    mm user create --username "$lead" --email "$lead@localhost" --password "$(openssl rand -base64 30)Aa1!" >/dev/null
    mm user convert "$lead" --bot >/dev/null
  fi
  mm team users add islands "$lead" >/dev/null 2>&1 || true
  mm channel users add islands:leads "$lead" >/dev/null 2>&1 || true
  if sops decrypt --extract "[\"$key\"]" secrets.sops.yaml >/dev/null 2>&1; then echo "$lead: token already stored"; continue; fi
  mm token generate "$lead" "lead-channel" --json | python3 -c 'import json,sys; d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d; print(json.dumps(d["token"]))' \
    | sops set --value-stdin secrets.sops.yaml "[\"$key\"]"
  echo "$lead: token stored"
done
