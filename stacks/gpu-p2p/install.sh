#!/usr/bin/env bash
# Runs ON greenland and australia (apply.sh): installs the NVIDIA driver options Flare needs for PCIe TP>1 into
# /etc/modprobe.d. A host-specific homelab-nvidia-p2p.<host>.conf wins over homelab-nvidia-p2p.conf (greenland's).
# australia: Rick's yes 2026-12-21 ("apply the settings except relaxed ordering"), same options minus relaxed ordering.
# Rick's yes 2026-12-12 ~06:20Z (terminal), after the sourced findings in stacks/gpu-p2p/pcie-p2p-findings.md.
# Installing does NOT change the running driver: the options apply at the next driver load, which reload.sh does
# (by hand, it stops the desktop session) or the next boot. The nvidia modules are not in the initramfs (checked
# 06:2xZ with lsinitramfs), so no update-initramfs is needed.
# Undo: git rm homelab-nvidia-p2p.conf, commit, apply (this removes the installed file), then reload.sh auto.
# Also (Rick's yes 2026-12-12 ~06:30Z): homelab-iommu.cfg into /etc/default/grub.d adds iommu=pt to the kernel command
# line from the next boot on, so the passthrough reload.sh sets by hand survives a reboot. No reboot is done here.
# Undo: git rm homelab-iommu.cfg, commit, apply (removes it and reruns update-grub).
set -euo pipefail
cd "$(dirname "$0")"
CONF=homelab-nvidia-p2p.conf
[ -f "homelab-nvidia-p2p.$(hostname -s).conf" ] && CONF="homelab-nvidia-p2p.$(hostname -s).conf"
if [ -f "$CONF" ]; then
  sudo install -m 644 "$CONF" /etc/modprobe.d/homelab-nvidia-p2p.conf
else
  sudo rm -f /etc/modprobe.d/homelab-nvidia-p2p.conf
fi
if [ -f homelab-iommu.cfg ]; then
  sudo install -m 644 homelab-iommu.cfg /etc/default/grub.d/homelab-iommu.cfg
else
  sudo rm -f /etc/default/grub.d/homelab-iommu.cfg
fi
sudo update-grub 2>&1 | tail -2
echo "gpu-p2p: next boot kernel line: $(sudo grep -m1 -oE 'vmlinuz[^ ]* .*' /boot/grub/grub.cfg)"
echo "gpu-p2p: installed: $(ls /etc/modprobe.d/homelab-nvidia-p2p.conf 2>/dev/null || echo none); running driver: $(grep -E '^(EnablePCIERelaxedOrderingMode|EnableResizableBar)' /proc/driver/nvidia/params | tr '\n' ' ')"
