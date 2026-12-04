#!/usr/bin/env bash
# Runs ON the host (apply.sh): installs and enables gpu-power.service, which sets the GPU power limits at every boot,
# and applies them now (setting a limit is safe under load).
set -euo pipefail
cd "$(dirname "$0")"
unit=gpu-power.${HOMELAB_HOST:?}.service   # per-host limits
[ -f "$unit" ] || { echo "gpu-power: no limits defined for $HOMELAB_HOST"; exit 1; }
sudo install -m 644 "$unit" /etc/systemd/system/gpu-power.service
# australia: the hand-made nvidia-power-cap.service (2026-10) did the same job before this stack; disable it so only
# this unit sets the limits. Its file is left in /etc until Rick says to delete it.
if [ "$HOMELAB_HOST" = australia ] && systemctl is-enabled -q nvidia-power-cap.service 2>/dev/null; then
  sudo systemctl disable nvidia-power-cap.service
fi
sudo systemctl daemon-reload
sudo systemctl enable gpu-power.service >/dev/null
sudo systemctl restart gpu-power.service
echo "gpu-power: $(systemctl is-enabled gpu-power.service), limits now:"
nvidia-smi --query-gpu=pci.bus_id,power.limit --format=csv,noheader
