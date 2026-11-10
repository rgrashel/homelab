#!/usr/bin/env bash
# Install the lab-lead session's start-at-boot user service on tasmania. Safe to run again.
set -euo pipefail
cd "$(dirname "$0")"
sudo loginctl enable-linger "$USER"
install -d ~/.config/systemd/user
install -m 0644 systemd-user/lab-lead.service ~/.config/systemd/user/lab-lead.service
systemctl --user daemon-reload
systemctl --user enable lab-lead.service
systemctl --user start lab-lead.service      # does nothing while a lab-lead tmux session is already running
echo "linger: $(loginctl show-user "$USER" -p Linger --value); service: $(systemctl --user is-enabled lab-lead.service), $(systemctl --user is-active lab-lead.service)"
