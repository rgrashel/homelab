#!/usr/bin/env bash
# Renders the #loop-alerts webhook (the watcher app's, kept in lead-channel's sops file) into secrets/ (mode 600).
set -euo pipefail
cd "$(dirname "$0")"
rm -rf secrets; install -d -m 700 secrets; umask 077
sops decrypt --extract '["watcher_leads_webhook"]' ../lead-channel/secrets.sops.yaml > secrets/loop_alerts_webhook
