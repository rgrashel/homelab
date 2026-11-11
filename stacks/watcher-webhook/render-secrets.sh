#!/usr/bin/env bash
# The ground-control watcher's #leads webhook URL (made by ../lead-channel/make-watcher-webhook.sh) -> secrets/leads-webhook.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf secrets; install -d -m 700 secrets; umask 077
sops decrypt --extract '["watcher_leads_webhook"]' ../lead-channel/secrets.sops.yaml > secrets/leads-webhook
