#!/usr/bin/env bash
# Runs ON the host (apply.sh): systemd-networkd-wait-online waits for any one link, not all (see 10-any-link.conf).
set -euo pipefail
cd "$(dirname "$0")"
D=/etc/systemd/system/systemd-networkd-wait-online.service.d
sudo install -d "$D"
if ! sudo cmp -s 10-any-link.conf "$D/10-any-link.conf"; then
  sudo install -m 644 10-any-link.conf "$D/10-any-link.conf"; sudo systemctl daemon-reload
  echo "network-wait: drop-in installed"
fi
sudo systemctl reset-failed systemd-networkd-wait-online.service 2>/dev/null || true
systemctl cat systemd-networkd-wait-online.service | grep '^ExecStart=/'
