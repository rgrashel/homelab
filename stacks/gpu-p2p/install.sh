#!/usr/bin/env bash
# Runs ON greenland (apply.sh): installs the NVIDIA driver options Flare needs for PCIe TP>1 into /etc/modprobe.d.
# Rick's yes 2026-12-12 ~06:20Z (terminal), after the sourced findings in stacks/flare/pcie-p2p-findings.md.
# Installing does NOT change the running driver: the options apply at the next driver load, which reload.sh does
# (by hand, it stops the desktop session) or the next boot. The nvidia modules are not in the initramfs (checked
# 06:2xZ with lsinitramfs), so no update-initramfs is needed.
# Undo: git rm homelab-nvidia-p2p.conf, commit, apply (this removes the installed file), then reload.sh auto.
set -euo pipefail
cd "$(dirname "$0")"
if [ -f homelab-nvidia-p2p.conf ]; then
  sudo install -m 644 homelab-nvidia-p2p.conf /etc/modprobe.d/homelab-nvidia-p2p.conf
else
  sudo rm -f /etc/modprobe.d/homelab-nvidia-p2p.conf
fi
echo "gpu-p2p: installed: $(ls /etc/modprobe.d/homelab-nvidia-p2p.conf 2>/dev/null || echo none); running driver: $(grep -E '^(EnablePCIERelaxedOrderingMode|EnableResizableBar)' /proc/driver/nvidia/params | tr '\n' ' ')"
