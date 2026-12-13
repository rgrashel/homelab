#!/usr/bin/env bash
# Runs ON each host in HOSTS via apply.sh. Security initiative (Rick 2026-12-13: "I just want the homelab to be secure
# and not use my creds everywhere"). Codifies the Phase A fixes made by hand during the Orca trial, and adds
# australia-dev's /home/rick 0750 (ui-design-lead checked 2026-12-13: :8081 is served by tailscaled as root, no impact).
# Changes nothing else: no sudoers file is removed here (removals need Rick's yes, one by one).
set -euo pipefail
cd "$(dirname "$0")"
H="${HOMELAB_HOST:-$(hostname -s)}"

# 1. SSH: keys only. Validate before reloading; a reload keeps open sessions.
sudo install -o root -g root -m 644 10-keys-only.conf /etc/ssh/sshd_config.d/10-keys-only.conf
sudo sshd -t
sudo systemctl try-reload-or-restart ssh.service

# 2. Rick's home folder: no access for other local users.
[ "$(stat -c %a /home/rick)" = 750 ] || sudo chmod 0750 /home/rick

# 3. sudoers drop-ins: root-owned, 0440 (sudo ignores or warns on looser modes).
for f in /etc/sudoers.d/*; do
  [ -f "$f" ] || continue
  sudo chown root:root "$f"
  sudo chmod 0440 "$f"
done
sudo visudo -c >/dev/null

echo "host-hardening ($H): ssh $(sudo sshd -T | grep -E '^(passwordauthentication|kbdinteractiveauthentication) ' | tr '\n' ' ')home=$(stat -c %a /home/rick) sudoers=$(sudo stat -c %a /etc/sudoers.d/* | sort -u | tr '\n' ' ')"
