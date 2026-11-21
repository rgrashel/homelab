#!/usr/bin/env bash
# Runs ON the host (apply.sh): installs and enables gpu-power.service, which sets the GPU power limits at every boot,
# and applies them now (setting a limit is safe under load).
set -euo pipefail
cd "$(dirname "$0")"
[ "${HOMELAB_HOST:?}" = greenland ] || { echo "gpu-power: no limits defined for $HOMELAB_HOST"; exit 1; }
sudo install -m 644 gpu-power.service /etc/systemd/system/gpu-power.service
sudo systemctl daemon-reload
sudo systemctl enable gpu-power.service >/dev/null
sudo systemctl restart gpu-power.service
echo "gpu-power: $(systemctl is-enabled gpu-power.service), limits now:"
nvidia-smi --query-gpu=pci.bus_id,power.limit --format=csv,noheader
