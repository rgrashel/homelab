#!/usr/bin/env bash
# homelab stack shutdown-capture (2026-12-15, Rick: "investigate why power down doesn't go all the way anymore").
# tasmania: receiver (homelab-netconsole-rx, UDP 6666 -> ~lab-lead/.local/state/netconsole/<ip>.log).
# GPU hosts: homelab-netconsole loads netconsole towards tasmania (settings in env/<host>.env).
set -euo pipefail
cd "$(dirname "$0")"
sudo -n /usr/local/sbin/homelab-install-units "$PWD/systemd"
if [ "${HOMELAB_HOST:?}" = tasmania ]; then u=homelab-netconsole-rx.service; else u=homelab-netconsole.service; [ -f .env ] || { echo "shutdown-capture: no env/$HOMELAB_HOST.env"; exit 1; }; fi
sudo -n systemctl enable "$u"
sudo -n systemctl restart "$u"
echo "shutdown-capture: $u $(systemctl is-active "$u")"
