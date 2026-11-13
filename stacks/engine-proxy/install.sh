#!/usr/bin/env bash
# Runs ON the host (apply.sh): installs and enables the engine-proxy socket (see engine-proxy.socket).
set -euo pipefail
cd "$(dirname "$0")"
changed=0
for u in engine-proxy.socket engine-proxy.service; do
  if ! sudo cmp -s "$u" "/etc/systemd/system/$u"; then sudo install -m 644 "$u" "/etc/systemd/system/$u"; changed=1; fi
done
if [ $changed = 1 ]; then sudo systemctl daemon-reload; sudo systemctl stop engine-proxy.service 2>/dev/null || true; sudo systemctl restart engine-proxy.socket; echo "engine-proxy: units installed"; fi
sudo systemctl enable --now engine-proxy.socket >/dev/null 2>&1
systemctl is-active engine-proxy.socket
