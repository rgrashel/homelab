#!/usr/bin/env bash
# Runs ON each host in HOSTS via apply.sh. lab-lead's scoped sudo can install homelab-* units and start them, so the
# root write is done by homelab-lab-lead-sudo.service (see systemd/). Idempotent.
set -euo pipefail
cd "$(dirname "$0")"
sudo -n /usr/local/sbin/homelab-install-units "$(realpath systemd)"
sudo -n systemctl start homelab-lab-lead-sudo.service
[ "$(sudo -n /usr/bin/id -u 2>/dev/null)" = 0 ] && echo "lab-lead-sudo ($(hostname -s)): full sudo" || { echo "lab-lead-sudo: full rule not active"; exit 1; }
