#!/usr/bin/env bash
# One-time (idempotent): the #leads incoming webhook for the ground-control watcher's flag posts (#leads plan,
# 2026-11-11, ground-control-lead's brief 2). Stores the URL in secrets.sops.yaml as watcher_leads_webhook; never
# prints it. Run on tasmania as rick.
#
# The webhook is owned by its own account `watcher` (a bot, in team islands and #leads): a webhook post carries its
# OWNER's user id, and the lead bridge treats posts by rgrashel as Rick's and posts by a lead bot as that lead's.
# Owned by `watcher`, its posts reach no lead session and only notify the people they @mention.
set -euo pipefail
cd "$(dirname "$0")"
mm() { docker exec mattermost mmctl --local "$@"; }
key=watcher_leads_webhook
if ! mm bot list --all 2>/dev/null | grep -q ": watcher("; then
  mm user create --username watcher --email watcher@localhost --password "$(openssl rand -base64 30)Aa1!" >/dev/null
  mm user convert watcher --bot >/dev/null
fi
mm team users add islands watcher >/dev/null 2>&1 || true
mm channel users add islands:leads watcher >/dev/null 2>&1 || true
if sops decrypt --extract "[\"$key\"]" secrets.sops.yaml >/dev/null 2>&1; then echo "webhook already stored"; exit 0; fi
uid=$(mm user search watcher --json | python3 -c 'import json,sys; d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d; print(d["id"])')
cid=$(mm channel search --team islands leads --json | python3 -c 'import json,sys; d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d; print(d["id"])')
id=$(mm webhook create-incoming --channel "$cid" --user "$uid" --display-name "ground-control watcher" \
       --description "Flag-only workflow failures (ground-control watcher)" --lock-to-channel --json \
     | python3 -c 'import json,sys; d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d; print(d["id"])')
printf '"https://chat.lab.shirelto.com/hooks/%s"' "$id" | sops set --value-stdin secrets.sops.yaml "[\"$key\"]"
echo "webhook created and stored as $key"
