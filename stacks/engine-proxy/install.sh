#!/usr/bin/env bash
# Runs ON the host (apply.sh): installs and enables the engine-proxy socket (see engine-proxy.socket).
set -euo pipefail
cd "$(dirname "$0")"
host=$(hostname -s)
[ -f "sockets/$host.socket" ] || { echo "engine-proxy: no sockets/$host.socket"; exit 1; }
# australia: the hand-made sglang-greenland.socket (2026-11-09) held 100.86.175.2:30000 for greenland only; this stack
# replaces it (2026-12-15, engine moved to australia; LiteLLM must reach it). Disabled, unit files left in place.
if [ "$host" = australia ] && systemctl is-enabled -q sglang-greenland.socket 2>/dev/null; then
  sudo systemctl disable --now sglang-greenland.socket sglang-greenland.service >/dev/null 2>&1 || true; echo "engine-proxy: disabled sglang-greenland.socket"
fi
changed=0
for u in "sockets/$host.socket:engine-proxy.socket" engine-proxy.service:engine-proxy.service; do
  src=${u%%:*}; dst=/etc/systemd/system/${u##*:}
  if ! sudo cmp -s "$src" "$dst"; then sudo install -m 644 "$src" "$dst"; changed=1; fi
done
if [ $changed = 1 ]; then sudo systemctl daemon-reload; sudo systemctl stop engine-proxy.service 2>/dev/null || true; sudo systemctl restart engine-proxy.socket; echo "engine-proxy: units installed"; fi
sudo systemctl enable --now engine-proxy.socket >/dev/null 2>&1
systemctl is-active engine-proxy.socket
