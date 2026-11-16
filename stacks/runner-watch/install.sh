#!/usr/bin/env bash
# Runs ON australia-dev (apply.sh): installs runner-watch as a user timer (linger is on). Needs ~/.local/bin/gh
# (stack lead-github) and secrets/loop_alerts_webhook (render-secrets.sh). A dry run must pass before the timer is enabled.
set -euo pipefail
cd "$(dirname "$0")"
chmod 700 secrets; chmod 600 secrets/loop_alerts_webhook
python3 -I runner-watch.py --dry-run
d=~/.config/systemd/user; install -d "$d"
install -m 644 systemd-user/runner-watch.service systemd-user/runner-watch.timer "$d/"
systemctl --user daemon-reload
systemctl --user enable --now runner-watch.timer >/dev/null
echo "runner-watch: timer $(systemctl --user is-active runner-watch.timer), next $(systemctl --user show runner-watch.timer -p NextElapseUSecRealtime --value)"
