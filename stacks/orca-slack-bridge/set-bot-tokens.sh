#!/usr/bin/env bash
# set-bot-tokens.sh <bot-name> : store a new Slack app's xoxb- and xapp- tokens encrypted in secrets.sops.yaml.
set -euo pipefail
cd "$(dirname "$0")"
bot=${1:?usage: set-bot-tokens.sh <bot-name>}
key=${bot//-/_}

read -rsp "Slack Bot Token for $bot (xoxb-...): " BOT_TOK; echo
[[ $BOT_TOK == xoxb-* ]] || { echo "not an xoxb- token; nothing saved" >&2; exit 1; }
read -rsp "Slack App-Level Token for $bot (xapp-...): " APP_TOK; echo
[[ $APP_TOK == xapp-* ]] || { echo "not an xapp- token; nothing saved" >&2; exit 1; }

if [ ! -f secrets.sops.yaml ]; then
  printf 'slack_bot_%s: placeholder\n' "$key" > secrets.sops.yaml
  sops -e -i secrets.sops.yaml
fi

printf '"%s"' "$BOT_TOK" | sops set --value-stdin secrets.sops.yaml "[\"slack_bot_${key}\"]"
printf '"%s"' "$APP_TOK" | sops set --value-stdin secrets.sops.yaml "[\"slack_app_${key}\"]"
unset BOT_TOK APP_TOK
echo "saved slack_bot_${key} and slack_app_${key} in stacks/orca-slack-bridge/secrets.sops.yaml"
