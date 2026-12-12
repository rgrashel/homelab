#!/usr/bin/env bash
# Runs ON the host (apply.sh): boot the kernel named in KERNEL by default, instead of the newest one.
# Why (measured 2026-12-12 ~06:30Z): unattended-upgrade installed kernel 7.0.0-48 on 2026-12-09 and made it the default
# boot entry on greenland and australia, but no NVIDIA 615 module exists for it (apt: no package
# linux-modules-nvidia-615-open-7.0.0-48-generic); linux-modules-nvidia-615-open-generic 7.0.0-48.48 instead pulls the
# 620 driver branch, upgrades the 615 libraries under the running driver and removes the 7.0.0-44 module. A restart would
# have come up without GPUs. Rick's yes 2026-12-12 ("Pin it"). Moving to 620 / a newer kernel is a separate planned job.
# How: GRUB_DEFAULT="<submenu id>><entry id>" (GRUB manual, "Simple configuration", GRUB_DEFAULT with '>'), ids read
# from this host's /boot/grub/grub.cfg; the kernel's packages are marked manual so autoremove keeps them.
# Refuses if the kernel or its NVIDIA module is missing. No reboot here.
# HOLD (Rick's yes 2026-12-12 ~06:35Z, "put it on hold"): the installed NVIDIA 615.71.09 driver packages are held
# (apt-mark hold), so unattended-upgrade cannot swap the driver libraries under the loaded module (the 615.78 / 620
# upgrade above). Everything else keeps updating. A driver or kernel update is a planned change here: edit KERNEL and HOLD,
# commit, apply (packages no longer listed are unheld), install the new driver, reload the driver or restart, test.
# Undo: git rm -r stacks/kernel-pin, then on the host: sudo rm /etc/default/grub.d/homelab-kernel-pin.cfg && sudo update-grub
#   && sudo apt-mark unhold $(apt-mark showhold | grep nvidia)
set -euo pipefail
cd "$(dirname "$0")"
K=$(cat KERNEL)
[ -e "/boot/vmlinuz-$K" ] || { echo "kernel-pin: /boot/vmlinuz-$K missing; refusing"; exit 1; }
modinfo -k "$K" -F filename nvidia >/dev/null 2>&1 || { echo "kernel-pin: no nvidia module for $K; refusing"; exit 1; }
cfg=$(sudo cat /boot/grub/grub.cfg)
sub=$(grep -oE "submenu 'Advanced options for Ubuntu' .*\\\$menuentry_id_option '[^']+'" <<<"$cfg" | grep -oE "'gnulinux-advanced-[^']+'" | tr -d "'")
ent=$(grep -oE "'gnulinux-$K-advanced-[^']+'" <<<"$cfg" | head -1 | tr -d "'")
[ -n "$sub" ] && [ -n "$ent" ] || { echo "kernel-pin: menu ids for $K not found in grub.cfg; refusing"; exit 1; }
t=$(mktemp)
printf '# Managed by the homelab repo (stack kernel-pin); do not edit by hand.\nGRUB_DEFAULT="%s>%s"\n' "$sub" "$ent" > "$t"
sudo install -m 644 "$t" /etc/default/grub.d/homelab-kernel-pin.cfg
rm -f "$t"
sudo update-grub 2>&1 | tail -1
pk=$(dpkg-query -W -f '${Package}\n' "linux-image-$K" "linux-modules-$K" "linux-modules-nvidia-*-$K" 2>/dev/null)
sudo apt-mark manual $pk >/dev/null
echo "kernel-pin: $(sudo grep -m1 -E '^ *set default="gnulinux' /boot/grub/grub.cfg | sed 's/^ *//'); manual: $(echo $pk)"
want=$(grep -v '^#' HOLD | sort)
for p in $(apt-mark showhold | grep -E 'nvidia' | sort); do grep -qx "$p" <<<"$want" || sudo apt-mark unhold "$p" >/dev/null; done
sudo apt-mark hold $want >/dev/null
echo "kernel-pin: held $(apt-mark showhold | grep -c nvidia) NVIDIA packages at $(dpkg-query -W -f '${Version}' nvidia-driver-615-open)"
