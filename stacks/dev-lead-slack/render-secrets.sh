#!/usr/bin/env bash
# secrets/env (mode 600, lab-lead) from secrets.sops.yaml's slack_bot_dev_lead, which Rick sets with set-token.sh.
set -euo pipefail
cd "$(dirname "$0")"
install -d -m 700 secrets "$HOME/.local/state/dev-lead-slack"
t=$(sops decrypt --extract '["slack_bot_dev_lead"]' secrets.sops.yaml)
[[ $t == xoxb-* ]] || { echo "dev-lead-slack: no bot token yet (Rick: set-token.sh)"; exit 1; }
umask 077; printf 'SLACK_BOT_TOKEN=%s\n' "$t" > secrets/env; unset t
