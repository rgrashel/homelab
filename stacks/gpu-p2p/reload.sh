#!/usr/bin/env bash
# Runs by hand (apply.sh does not run it), from ~/.homelab/stacks/gpu-p2p after an apply: on greenland as rick, on
# australia as lab-lead (2026-12-21):
#   reload.sh identity   IOMMU passthrough for the 4 GPU groups, then load the driver with /etc/modprobe.d options
#   reload.sh auto       undo: the groups back to the boot default (translated, DMA-FQ), same driver reload
# Why and sources: stacks/gpu-p2p/pcie-p2p-findings.md (NVIDIA CUDA Programming Guide 3.4.2.5; kernel ABI
# sysfs-kernel-iommu_groups: the type can change only while no driver is bound to a device in the group).
# The IOMMU type does not survive a reboot (boot default is translated; iommu=pt on the kernel line would keep it).
# Disruption: the NVIDIA driver is unloaded for about a minute, so the kiosk dashboard / desktop session, fan curve,
# fan lights, DCGM exporter and persistence daemon stop and are started again. Refuses while any GPU compute job runs.
# Whatever happens (an error included), the EXIT trap loads the driver and starts everything again.
set -euo pipefail
MODE=${1:-}
case $MODE in identity|auto) ;; *) echo "usage: reload.sh identity|auto"; exit 1 ;; esac
GPUS=($(lspci -D -d 10de: | awk '/VGA|3D/{print $1}'))   # every NVIDIA GPU (australia 4, greenland 2 since 2026-12-15)
USER_UNITS=()   # lab-lead user units that hold the driver
case $(hostname -s) in
  australia)   # power-lights is a lab-lead user unit there. OpenLinkHub drives the case fans from GPU temperature and
    # runs nvidia-smi every second, which loads the driver again at once (2026-12-21 21:42Z the IOMMU write was refused
    # for that): it stops for the reload window too (GPUs idle then; the fans hold for under a minute).
    STOP_UNITS=(kiosk-console-keeper display-manager OpenLinkHub nvidia-persistenced)
    START_UNITS=(nvidia-persistenced homelab-gpu-power OpenLinkHub display-manager kiosk-console-keeper)
    USER_UNITS=(power-lights) ;;
  *)
    STOP_UNITS=(kiosk-console-keeper display-manager power-lights gpu-fan nvidia-persistenced)
    START_UNITS=(nvidia-persistenced gpu-power gpu-fan power-lights console-on-gpu display-manager kiosk-console-keeper) ;;
esac
[ "${#GPUS[@]}" -ge 1 ] || { echo "no NVIDIA GPUs found ${#GPUS[@]}: ${GPUS[*]}"; exit 1; }

apps=$(nvidia-smi --query-compute-apps=pid,process_name --format=csv,noheader)
[ -z "$apps" ] || { echo "GPU compute jobs running, stop them first:"; echo "$apps"; exit 1; }
for g in "${GPUS[@]}"; do   # each group must hold only the GPU and its own audio function
  grp=$(basename "$(readlink /sys/bus/pci/devices/$g/iommu_group)")
  members=$(ls /sys/kernel/iommu_groups/$grp/devices | tr '\n' ' ')
  [ "$members" = "$g ${g%.0}.1 " ] || { echo "$g: group $grp has $members; refusing"; exit 1; }
done

unbound_audio=(); unbound_vt=(); dcgm_was_up=0
restore() {
  set +e
  echo "== restore: driver load and services"
  sudo modprobe nvidia_drm; sudo modprobe nvidia_uvm
  for a in "${unbound_audio[@]}"; do echo "$a" | sudo tee /sys/bus/pci/drivers/snd_hda_intel/bind >/dev/null; done
  for v in "${unbound_vt[@]}"; do echo 1 | sudo tee "$v/bind" >/dev/null; done
  for u in "${START_UNITS[@]}"; do sudo systemctl restart "$u" || echo "WARN: $u did not start"; done
  for u in "${USER_UNITS[@]}"; do systemctl --user start "$u" || echo "WARN: user $u did not start"; done
  [ "$dcgm_was_up" = 0 ] || docker start dcgm-exporter >/dev/null
  echo "== result $(date -u +%H:%M:%SZ)"
  for g in "${GPUS[@]}"; do
    grp=$(basename "$(readlink /sys/bus/pci/devices/$g/iommu_group)")
    echo "$g group $grp type $(cat /sys/kernel/iommu_groups/$grp/type) driver $(basename "$(readlink /sys/bus/pci/devices/$g/driver)" 2>/dev/null)"
  done
  grep -E '^(EnablePCIERelaxedOrderingMode|EnableResizableBar|RegistryDwords):' /proc/driver/nvidia/params
  nvidia-smi --query-gpu=index,pci.bus_id,power.limit,temperature.gpu,fan.speed --format=csv,noheader
  systemctl is-active "${START_UNITS[@]}" | paste -sd' '
  [ "${#USER_UNITS[@]}" = 0 ] || systemctl --user is-active "${USER_UNITS[@]}" | paste -sd' '
}
trap restore EXIT

echo "== stop $(date -u +%H:%M:%SZ)"
for u in "${STOP_UNITS[@]}"; do sudo systemctl stop "$u"; done
for u in "${USER_UNITS[@]}"; do systemctl --user stop "$u"; done
if [ "$(docker inspect -f '{{.State.Running}}' dcgm-exporter 2>/dev/null)" = true ]; then dcgm_was_up=1; docker stop dcgm-exporter >/dev/null; fi
for v in /sys/class/vtconsole/vtcon*; do
  if grep -q "frame buffer" "$v/name" && [ "$(cat "$v/bind")" = 1 ]; then echo 0 | sudo tee "$v/bind" >/dev/null; unbound_vt+=("$v"); fi
done
ok=0
for i in $(seq 1 15); do
  if sudo modprobe -r nvidia_drm nvidia_modeset nvidia_uvm nvidia 2>/dev/null; then ok=1; break; fi
  sleep 2
done
[ "$ok" = 1 ] || { echo "driver still in use:"; sudo fuser -v /dev/nvidia* /dev/dri/* 2>&1; lsmod | grep ^nvidia; exit 1; }
echo "== driver unloaded $(date -u +%H:%M:%SZ)"
for g in "${GPUS[@]}"; do
  a=${g%.0}.1
  if [ "$(basename "$(readlink /sys/bus/pci/devices/$a/driver)" 2>/dev/null)" = snd_hda_intel ]; then
    echo "$a" | sudo tee /sys/bus/pci/drivers/snd_hda_intel/unbind >/dev/null; unbound_audio+=("$a")
  fi
  grp=$(basename "$(readlink /sys/bus/pci/devices/$g/iommu_group)")
  # EPERM from the kernel = a device in the group still has a driver (iommu.c iommu_group_store_type, owner_cnt):
  # show who, and give an asynchronous release a few seconds. 06:22Z the first try was refused this way.
  for m in /sys/kernel/iommu_groups/$grp/devices/*; do
    echo "  ${m##*/} driver: $(basename "$(readlink "$m/driver")" 2>/dev/null || true)"
  done
  done_type=0
  for i in 1 2 3 4 5; do
    if echo "$MODE" | sudo tee /sys/kernel/iommu_groups/$grp/type >/dev/null 2>&1; then done_type=1; break; fi
    sleep 1
  done
  [ "$done_type" = 1 ] || { echo "$g group $grp: type write refused 5 times"; exit 1; }
  echo "$g group $grp -> $(cat /sys/kernel/iommu_groups/$grp/type)"
done
