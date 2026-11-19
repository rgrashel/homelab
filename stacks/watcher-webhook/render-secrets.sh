#!/usr/bin/env bash
# The ground-control watcher's #leads webhook URL (made by ../lead-channel/make-watcher-webhook.sh) -> secrets/leads-webhook.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf secrets; install -d -m 700 secrets; umask 077
sops decrypt --extract '["watcher_leads_webhook"]' ../lead-channel/secrets.sops.yaml > secrets/leads-webhook
# The watcher app's bot token (chat:write, files:write) for posting mockups with files (2026-11-19), when Rick has stored it.
if python3 -c 'import sys,yaml; sys.exit(0 if "watcher_bot_token" in yaml.safe_load(open("../lead-channel/secrets.sops.yaml")) else 1)'; then
  sops decrypt --extract '["watcher_bot_token"]' ../lead-channel/secrets.sops.yaml > secrets/watcher-bot-token
fi
