#!/usr/bin/env bash
# set-slack-webhook.sh : store the watcher app's Slack incoming-webhook URL (for #loop-alerts), encrypted, in
# secrets.sops.yaml as watcher_leads_webhook (replacing the Mattermost one). Rick runs it on tasmania; input is hidden.
# Then: apply the watcher-webhook stack so the ground-control watcher posts to Slack.
set -euo pipefail
cd "$(dirname "$0")/.."
read -rsp "Webhook URL for #loop-alerts (https://hooks.slack.com/services/...): " U; echo
[[ $U == https://hooks.slack.com/services/* ]] || { echo "not a Slack webhook URL; nothing saved" >&2; exit 1; }
printf '"%s"' "$U" | sops set --value-stdin secrets.sops.yaml '["watcher_leads_webhook"]'
unset U
echo "saved watcher_leads_webhook (Slack) in stacks/lead-channel/secrets.sops.yaml"
