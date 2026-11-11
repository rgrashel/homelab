#!/usr/bin/env bash
# Runs ON australia-dev (apply.sh): installs the #leads webhook URL for the ground-control watcher (runs as rick),
# at the path ground-control-lead named (#1933): ~/.config/ground-control/leads-webhook, mode 600, the URL only.
# Managed here; do not edit by hand. The webhook posts as the separate `watcher` bot (see make-watcher-webhook.sh).
set -euo pipefail
cd "$(dirname "$0")"
install -d -m 700 "$HOME/.config/ground-control"
install -m 600 secrets/leads-webhook "$HOME/.config/ground-control/leads-webhook"
rm -rf secrets
echo "watcher webhook installed: $HOME/.config/ground-control/leads-webhook"
