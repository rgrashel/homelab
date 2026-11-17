#!/usr/bin/env bash
# set-slack-tokens.sh : store the "loop" Slack app's tokens, encrypted, in secrets.sops.yaml as slack_bot and slack_app.
# Rick runs it on tasmania. Input is hidden; the tokens never appear on the screen, in shell history or on a command
# line. Checks the bot token with Slack's auth.test first.
set -euo pipefail
cd "$(dirname "$0")"
read -rsp "Bot User OAuth Token for loop (xoxb-...): " B; echo
read -rsp "App-Level Token for loop (xapp-..., scope connections:write): " A; echo
[[ $B == xoxb-* ]] || { echo "not an xoxb- token; nothing saved" >&2; exit 1; }
[[ $A == xapp-* ]] || { echo "not an xapp- token; nothing saved" >&2; exit 1; }
r=$(printf 'Authorization: Bearer %s\n' "$B" | curl -sS -H @- https://slack.com/api/auth.test)
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d.get("ok"), d.get("error"); print("bot token ok: user", d["user"], "in", d["team"])' "$r" \
  || { echo "Slack rejected the bot token; nothing saved" >&2; exit 1; }
[ -f secrets.sops.yaml ] || { printf 'slack_bot: ""\nslack_app: ""\n' > secrets.sops.yaml; sops encrypt -i secrets.sops.yaml; }
printf '"%s"' "$B" | sops set --value-stdin secrets.sops.yaml '["slack_bot"]'
printf '"%s"' "$A" | sops set --value-stdin secrets.sops.yaml '["slack_app"]'
unset A B
echo "saved slack_bot and slack_app in stacks/loop-command/secrets.sops.yaml"
