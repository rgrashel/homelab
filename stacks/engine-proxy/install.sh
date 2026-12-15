#!/usr/bin/env bash
# engine-proxy: puts the host's local engine (127.0.0.1:30000) on its tailnet address for LiteLLM, monitoring and tasmania.
# greenland: sockets/greenland.socket via systemd-socket-proxyd (installed with plain sudo, as before).
# australia (2026-12-15): systemd/homelab-engine-proxy.service (socat, from host-packages) via homelab-install-units;
# the hand-made sglang-greenland.socket is disabled first (unit files left in place).
set -euo pipefail
cd "$(dirname "$0")"
host=$(hostname -s)
case $host in
greenland)
  changed=0
  for u in sockets/greenland.socket:engine-proxy.socket engine-proxy.service:engine-proxy.service; do
    src=${u%%:*}; dst=/etc/systemd/system/${u##*:}
    if ! sudo cmp -s "$src" "$dst"; then sudo install -m 644 "$src" "$dst"; changed=1; fi
  done
  if [ $changed = 1 ]; then sudo systemctl daemon-reload; sudo systemctl stop engine-proxy.service 2>/dev/null || true; sudo systemctl restart engine-proxy.socket; echo "engine-proxy: units installed"; fi
  sudo systemctl enable --now engine-proxy.socket >/dev/null 2>&1
  systemctl is-active engine-proxy.socket ;;
australia)
  [ -x /usr/bin/socat ] || { echo "engine-proxy: socat missing; apply host-packages first"; exit 1; }
  for u in sglang-greenland.socket sglang-greenland.service; do
    systemctl is-enabled -q $u 2>/dev/null && sudo -n systemctl disable $u >/dev/null 2>&1 || true
    sudo -n systemctl stop $u 2>/dev/null || true
  done
  sudo -n /usr/local/sbin/homelab-install-units "$PWD/systemd"
  sudo -n systemctl enable homelab-engine-proxy.service >/dev/null 2>&1
  sudo -n systemctl restart homelab-engine-proxy.service
  systemctl is-active homelab-engine-proxy.service ;;
*) echo "engine-proxy: not for $host"; exit 1 ;;
esac
