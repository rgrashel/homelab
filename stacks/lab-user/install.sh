#!/usr/bin/env bash
# Runs ON each host in HOSTS via apply.sh: provisions the dedicated `lab-lead` account (UID/GID 2000).
# Phase 1 is strictly additive: `rick` and all running services under `rick` are untouched.
set -euo pipefail
cd "$(dirname "$0")"

H="${HOMELAB_HOST:-$(hostname -s)}"
USER_NAME="lab-lead"
UID_NUM=2000
GID_NUM=2000

# 1. Group & user (fixed UID/GID 2000 across all lab hosts)
if ! getent group "$USER_NAME" >/dev/null; then
  sudo groupadd --gid "$GID_NUM" "$USER_NAME"
fi
if ! id "$USER_NAME" >/dev/null 2>&1; then
  sudo useradd --uid "$UID_NUM" --gid "$GID_NUM" --create-home --home-dir "/home/$USER_NAME" --shell /bin/bash "$USER_NAME"
fi

# 2. Supplementary groups per host
# NOTE: `docker` group is root-equivalent on hosts where granted. On rick-dev too since 2026-12-16 (full sudo there anyway).
case "$H" in
  tasmania|greenland|australia-dev)
    getent group docker >/dev/null && sudo usermod -aG docker "$USER_NAME"
    ;;
  australia)
    getent group docker >/dev/null && sudo usermod -aG docker "$USER_NAME"
    getent group libvirt >/dev/null && sudo usermod -aG libvirt "$USER_NAME"
    ;;
  rick-dev)
    # docker group since 2026-12-16 (apply.sh runs compose stacks such as exporters; lab-lead has full sudo there anyway).
    getent group docker >/dev/null && sudo usermod -aG docker "$USER_NAME"
    ;;
esac

# 3. Lingering on tasmania (for lab-lead's user systemd services in Phase 3)
# greenland too since 2026-12-13: the ds41-engine boot unit is lab-lead's user unit (security initiative step 5).
if [ "$H" = tasmania ] || [ "$H" = greenland ]; then
  sudo loginctl enable-linger "$USER_NAME"
fi

# 4. SSH directory + authorized_keys locked to tasmania's tailnet IP + known_hosts on tasmania
sudo install -d -o "$USER_NAME" -g "$USER_NAME" -m 700 "/home/$USER_NAME/.ssh"
if [ -f lab-lead.pub ]; then
  tmp=$(mktemp)
  trap 'rm -f "$tmp"' EXIT
  printf 'from="100.111.97.35" %s\n' "$(cat lab-lead.pub)" > "$tmp"
  sudo install -o "$USER_NAME" -g "$USER_NAME" -m 600 "$tmp" "/home/$USER_NAME/.ssh/authorized_keys"
  rm -f "$tmp"
  trap - EXIT
fi
# tasmania: lab-lead's own ssh config (host names -> tailnet IPs, user lab-lead, its key), so plain `ssh greenland` works
# in the lab-lead session (step 7, 2026-12-13).
if [ "$H" = tasmania ]; then
  sudo install -o "$USER_NAME" -g "$USER_NAME" -m 600 ../../hosts/tasmania/ssh_config.lab-lead "/home/$USER_NAME/.ssh/config"
fi
if [ "$H" = tasmania ] && [ -f ../../hosts/tasmania/known_hosts ]; then
  sudo install -o "$USER_NAME" -g "$USER_NAME" -m 644 ../../hosts/tasmania/known_hosts "/home/$USER_NAME/.ssh/known_hosts"
fi

# 5. Distinct Git identity for lab-lead
tmp_git=$(mktemp)
cat > "$tmp_git" <<'GIT'
[user]
	name = lab-lead
	email = lab-lead@lab.shirelto.com
GIT
sudo install -o "$USER_NAME" -g "$USER_NAME" -m 644 "$tmp_git" "/home/$USER_NAME/.gitconfig"
rm -f "$tmp_git"

# 6. Sudoers. Lab hosts: scoped (lab-hosts.sudoers). rick-dev: full admin, an exception to the scoped rule (Rick
# 2026-12-16: "I do need you to have admin rights to my rick-dev environment. To install things, look at things,
# monitoring things"; until then rick-dev had no sudo for lab-lead). Applied once by rick (lab-lead cannot sudo there yet).
if [ "$H" = rick-dev ]; then
  sudo visudo -cf sudoers/rick-dev.sudoers >/dev/null
  sudo install -o root -g root -m 440 sudoers/rick-dev.sudoers /etc/sudoers.d/lab-lead
else
  # The unit installer apply.sh uses (see homelab-install-units); installed before the sudoers rule that names it.
  sudo install -o root -g root -m 755 homelab-install-units /usr/local/sbin/homelab-install-units
  sudo visudo -cf sudoers/lab-hosts.sudoers >/dev/null
  sudo install -o root -g root -m 440 sudoers/lab-hosts.sudoers /etc/sudoers.d/lab-lead
fi

# 7. Package helper on every machine, rick-dev included (Rick, 2026-12-13): apt through homelab-packages only.
sudo install -o root -g root -m 755 homelab-packages /usr/local/sbin/homelab-packages
sudo visudo -cf sudoers/packages.sudoers >/dev/null
sudo install -o root -g root -m 440 sudoers/packages.sudoers /etc/sudoers.d/lab-lead-packages

echo "lab-user ($H): $(id "$USER_NAME") sudoers=$(sudo test -f /etc/sudoers.d/lab-lead && echo scoped || echo none) packages=$(sudo test -f /etc/sudoers.d/lab-lead-packages && echo yes || echo no)"
