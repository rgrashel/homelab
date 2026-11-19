#!/usr/bin/env bash
# Runs ON australia-dev (apply.sh): installs the #leads webhook URL for the ground-control watcher (runs as rick),
# at the path ground-control-lead named (#1933): ~/.config/ground-control/leads-webhook, mode 600, the URL only.
# Managed here; do not edit by hand. The webhook posts as the separate `watcher` bot (see make-watcher-webhook.sh).
set -euo pipefail
cd "$(dirname "$0")"
install -d -m 700 "$HOME/.config/ground-control"
install -m 600 secrets/leads-webhook "$HOME/.config/ground-control/leads-webhook"
# The watcher app's bot token (xoxb-, chat:write + files:write): the loop posts design mockups with the PNG attached to
# #design-review (ground-control-lead, 2026-11-19). The token only, mode 600.
if [ -s secrets/watcher-bot-token ]; then
  install -m 600 secrets/watcher-bot-token "$HOME/.config/ground-control/watcher-bot-token"
  echo "watcher bot token installed: $HOME/.config/ground-control/watcher-bot-token"
fi
rm -rf secrets
echo "watcher webhook installed: $HOME/.config/ground-control/leads-webhook"
