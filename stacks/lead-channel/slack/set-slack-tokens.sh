#!/usr/bin/env bash
# set-slack-tokens.sh LEAD : store one lead's Slack app tokens, encrypted, in secrets.sops.yaml as
# slack_bot_<lead> (xoxb-) and slack_app_<lead> (xapp-). Rick runs it on tasmania. Input is hidden; the tokens never
# appear on the screen, in shell history or on a command line. Checks the bot token with Slack's auth.test first.
set -euo pipefail
cd "$(dirname "$0")/.."
lead=${1:?usage: set-slack-tokens.sh LEAD   (lab-lead | ground-control-lead | shirelto-lead | ui-design-lead)}
case $lead in lab-lead|ground-control-lead|shirelto-lead|ui-design-lead) ;; *) echo "unknown lead: $lead" >&2; exit 1;; esac
k=${lead//-/_}
read -rsp "Bot User OAuth Token for $lead (xoxb-...): " B; echo
read -rsp "App-Level Token for $lead (xapp-...): " A; echo
[[ $B == xoxb-* ]] || { echo "not an xoxb- token; nothing saved" >&2; exit 1; }
[[ $A == xapp-* ]] || { echo "not an xapp- token; nothing saved" >&2; exit 1; }
# auth.test with the token sent as a header read from stdin (not visible in ps).
r=$(printf 'Authorization: Bearer %s\n' "$B" | curl -sS -H @- https://slack.com/api/auth.test)
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d.get("ok"), d.get("error"); print("bot token ok: user", d["user"], "in", d["team"])' "$r" \
  || { echo "Slack rejected the bot token; nothing saved" >&2; exit 1; }
printf '"%s"' "$B" | sops set --value-stdin secrets.sops.yaml "[\"slack_bot_$k\"]"
printf '"%s"' "$A" | sops set --value-stdin secrets.sops.yaml "[\"slack_app_$k\"]"
unset A B
echo "saved slack_bot_$k and slack_app_$k in stacks/lead-channel/secrets.sops.yaml (commit it: git -C ~/homelab commit -am 'lead-channel: Slack tokens for $lead')"
