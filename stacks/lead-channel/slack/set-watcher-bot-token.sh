#!/usr/bin/env bash
# set-watcher-bot-token.sh : store the `watcher` Slack app's bot token (xoxb-..., scopes chat:write + files:write) encrypted
# in secrets.sops.yaml as watcher_bot_token. Rick runs it on tasmania; input is hidden. 2026-11-19: the loop posts design
# mockups (PNG attached) to #design-review, which a webhook cannot do (no file uploads).
# Then lab-lead applies the watcher-webhook stack, which installs it for the ground-control watcher on australia-dev.
set -euo pipefail
cd "$(dirname "$0")/.."
read -rsp "watcher bot token (xoxb-...): " T; echo
[[ $T == xoxb-* ]] || { echo "not a bot token (xoxb-); nothing saved" >&2; exit 1; }
printf '"%s"' "$T" | sops set --value-stdin secrets.sops.yaml '["watcher_bot_token"]'
unset T
echo "saved watcher_bot_token in stacks/lead-channel/secrets.sops.yaml; tell lab-lead"
