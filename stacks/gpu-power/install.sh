#!/usr/bin/env bash
# Runs ON the host (apply.sh, as lab-lead): installs systemd/homelab-gpu-power.service through stacks/lab-user's
# homelab-install-units, enables it, and applies the limits now (setting a limit is safe under load).
set -euo pipefail
cd "$(dirname "$0")"
sudo -n /usr/local/sbin/homelab-install-units "$PWD/systemd"
# The old root-installed gpu-power.service (per-host bus ids, before 2026-12-14) and australia's hand-made
# nvidia-power-cap.service (2026-10) did the same job: disabled so only this unit sets the limits. Their files stay in
# /etc/systemd/system until Rick says to delete them.
for old in gpu-power.service nvidia-power-cap.service; do
  if systemctl is-enabled -q "$old" 2>/dev/null; then sudo -n systemctl disable "$old"; fi
done
sudo -n systemctl enable homelab-gpu-power.service
sudo -n systemctl restart homelab-gpu-power.service
echo "gpu-power: $(systemctl is-enabled homelab-gpu-power.service), limits now:"
nvidia-smi --query-gpu=pci.bus_id,uuid,power.limit --format=csv,noheader
