#!/usr/bin/env bash
# Runs ON tasmania (apply.sh): installs brief-check-watch as a lab-lead user timer. A dry run must pass first.
set -euo pipefail
cd "$(dirname "$0")"
python3 -I brief-check-watch.py --dry-run
d=~/.config/systemd/user; install -d "$d"
install -m 644 systemd-user/brief-check-watch.service systemd-user/brief-check-watch.timer "$d/"
systemctl --user daemon-reload
systemctl --user enable --now brief-check-watch.timer >/dev/null
echo "brief-check-watch: timer $(systemctl --user is-active brief-check-watch.timer)"
