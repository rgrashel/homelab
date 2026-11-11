#!/usr/bin/env bash
# Idempotent: the incoming webhook for the ground-control watcher's flag posts, in channel loop-alerts (Rick 2026-11-11:
# flags get their own channel, not #leads; ground-control-lead's brief 2). Stores the URL in secrets.sops.yaml as watcher_leads_webhook; never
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
CH=loop-alerts
mm team users add islands watcher >/dev/null 2>&1 || true
mm channel search --team islands "$CH" >/dev/null 2>&1 || mm channel create --team islands --name "$CH" --display-name "loop-alerts" \
  --purpose "Automated flags from the loop's watchers (e.g. a failed AWS dev deploy). People talk in #leads." >/dev/null
# Rick, the watcher, and the leads (so an @mention of a lead resolves to a channel member).
for u in rgrashel watcher lab-lead ground-control-lead shirelto-lead; do mm channel users add "islands:$CH" "$u" >/dev/null 2>&1 || true; done
uid=$(mm user search watcher --json | python3 -c 'import json,sys; d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d; print(d["id"])')
cid=$(mm channel search --team islands "$CH" --json | python3 -c 'import json,sys; d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d; print(d["id"])')
# A stored webhook that already posts to $CH is kept; one that points elsewhere (the first one went to #leads) is replaced.
hooks() { mm webhook list islands --json | python3 -c "import json,sys; [print(w['id'], w['channel_id']) for w in json.load(sys.stdin) if w.get('display_name')=='ground-control watcher']"; }
if sops decrypt --extract "[\"$key\"]" secrets.sops.yaml >/dev/null 2>&1; then
  cur=$(sops decrypt --extract "[\"$key\"]" secrets.sops.yaml | sed 's#.*/hooks/##')
  if hooks | grep -q "^$cur $cid$"; then echo "webhook already stored for $CH"; exit 0; fi
  old=$cur
fi
id=$(mm webhook create-incoming --channel "$cid" --user "$uid" --display-name "ground-control watcher" \
       --description "Flag-only workflow failures (ground-control watcher)" --lock-to-channel --json \
     | python3 -c 'import json,sys; d=json.load(sys.stdin); d=d[0] if isinstance(d,list) else d; print(d["id"])')
printf '"https://chat.lab.shirelto.com/hooks/%s"' "$id" | sops set --value-stdin secrets.sops.yaml "[\"$key\"]"
if [ -n "${old:-}" ]; then mm webhook delete "$old" >/dev/null && echo "old webhook (other channel) deleted"; fi
echo "webhook for $CH created and stored as $key"
