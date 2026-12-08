#!/usr/bin/env bash
# Runs ON the host (apply.sh): installs and (re)starts gpu-fan.service, the GPU fan curve in gpu-fan.py.
set -euo pipefail
cd "$(dirname "$0")"
sudo install -D -m 755 gpu-fan.py /usr/local/lib/homelab/gpu-fan.py
sudo install -m 644 gpu-fan.service /etc/systemd/system/gpu-fan.service
sudo systemctl daemon-reload
sudo systemctl enable gpu-fan.service >/dev/null
sudo systemctl restart gpu-fan.service
sleep 5
echo "gpu-fan: $(systemctl is-active gpu-fan.service), now:"
nvidia-smi --query-gpu=pci.bus_id,temperature.gpu,fan.speed --format=csv,noheader
