#!/usr/bin/env bash
# Runs ON tasmania via apply.sh, as a user with full sudo (Rick): creates the dedicated `ground-control` account that
# runs ground-control-v2 (Rick 2026-12-14: "ground-control is an appropriate user because it will only be able to
# access things you and the stack allow it to"). Everything else (units, config, secrets, tools) is the
# ground-control-v2 stack, applied by lab-lead.
set -euo pipefail
cd "$(dirname "$0")"

U=ground-control; ID=2001

getent group "$U" >/dev/null || sudo groupadd --gid "$ID" "$U"
id "$U" >/dev/null 2>&1 || sudo useradd --uid "$ID" --gid "$ID" --create-home --home-dir "/home/$U" --shell /bin/bash "$U"
# No password (locked), no ssh keys, no supplementary groups: in particular NOT docker (root-equivalent) and NOT
# lab-lead (whose home holds the sops age key and the rendered secrets). Only root reaches this account (sudo -iu).
sudo usermod --lock "$U"
sudo gpasswd -d "$U" docker >/dev/null 2>&1 || true
sudo chmod 750 "/home/$U"

sudo visudo -cf sudoers/ground-control.sudoers >/dev/null
sudo install -o root -g root -m 440 sudoers/ground-control.sudoers /etc/sudoers.d/ground-control

echo "ground-control-user ($(hostname -s)): $(id "$U") home=$(stat -c %a "/home/$U") sudoers=$(sudo test -f /etc/sudoers.d/ground-control && echo yes || echo no)"
