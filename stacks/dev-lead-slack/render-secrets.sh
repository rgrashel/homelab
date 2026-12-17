#!/usr/bin/env bash
# secrets/env (mode 600, lab-lead): since 2026-12-17 the shirelto-lead bot token (stack lead-channel's
# slack_bot_shirelto_lead), as dev-lead now acts as shirelto-lead. The old dev-lead bot token stays in secrets.sops.yaml.
set -euo pipefail
cd "$(dirname "$0")"
install -d -m 700 secrets "$HOME/.local/state/dev-lead-slack"
t=$(sops decrypt --extract '["slack_bot_shirelto_lead"]' ../lead-channel/secrets.sops.yaml)
[[ $t == xoxb-* ]] || { echo "dev-lead-slack: no bot token yet (Rick: set-token.sh)"; exit 1; }
umask 077; printf 'SLACK_BOT_TOKEN=%s\n' "$t" > secrets/env; unset t
