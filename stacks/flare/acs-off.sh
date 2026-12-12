#!/usr/bin/env bash
# Runs ON greenland as rick, by hand: turns off PCIe ACS P2P redirection on the 4 root ports between the GPUs, so GPU-to-GPU
# traffic is not sent through the CPU root complex. Why and sources: pcie-p2p-findings.md (flare doctor FAIL "PCIe ACS",
# NVIDIA CUDA Programming Guide 3.4.2.5). Rick's yes 2026-12-12 ~06:15Z, as a measured experiment.
# Not persistent: any reboot restores the firmware default. Undo without reboot: acs-off.sh restore
# (writes back the values saved in /var/lib/flare-acs/saved-acsctl.txt).
# 2026-12-12 06:15Z: does NOT work on greenland while Secure Boot lockdown is on (setpci writes refused); see findings section 5.
# Bridges = the ones flare doctor named (evidence-20261212/flare-doctor-0613.txt); the script refuses if any is not the
# parent of a GPU (vendor 10de, class 0300/0302).
set -euo pipefail
BRIDGES=(0000:00:01.1 0000:20:01.1 0000:c0:01.1 0000:f0:01.1)
SAVE=/var/lib/flare-acs/saved-acsctl.txt
for b in "${BRIDGES[@]}"; do
  ok=0
  for d in /sys/bus/pci/devices/$b/0000:*; do
    [ -e "$d/vendor" ] && [ "$(cat "$d/vendor")" = 0x10de ] && [[ "$(cat "$d/class")" == 0x0300* || "$(cat "$d/class")" == 0x0302* ]] && ok=1
  done
  [ "$ok" = 1 ] || { echo "$b has no NVIDIA GPU below it; refusing"; exit 1; }
done
if [ "${1:-}" = restore ]; then
  [ -f "$SAVE" ] || { echo "no $SAVE"; exit 1; }
  while read -r b v; do sudo setpci -s "$b" ECAP_ACS+0x6.w="$v"; echo "$b ACSCtl restored to $v"; done < "$SAVE"
  exit 0
fi
sudo install -d -m 755 /var/lib/flare-acs
if [ ! -f "$SAVE" ]; then
  for b in "${BRIDGES[@]}"; do echo "$b $(sudo setpci -s "$b" ECAP_ACS+0x6.w)"; done | sudo tee "$SAVE" >/dev/null
fi
echo "saved: $(tr '\n' ' ' < "$SAVE")"
for b in "${BRIDGES[@]}"; do
  sudo setpci -s "$b" ECAP_ACS+0x6.w=0000
  echo "$b ACSCtl now $(sudo setpci -s "$b" ECAP_ACS+0x6.w)"
done
