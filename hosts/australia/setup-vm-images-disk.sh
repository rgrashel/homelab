#!/usr/bin/env bash
# One-time (2026-11-26, Rick: "Could we expand australia-dev's drive into that somehow?" -> "Yes, go ahead."): make
# australia's unused second NVMe (Crucial P310 4 TB) the VM-images drive, mounted at /srv/vm-images. australia-dev's disk
# file then moves there (live, virsh blockcopy) and grows (move-australia-dev-disk.sh).
# Layout: LVM (vmdata-vg/vmimages, 100%), ext4 label vmimages, fstab by UUID with nofail.
# The drive held old ZFS data from australia's first install, hidden from whole-disk probes (found by lvcreate 2026-11-26);
# Rick: "Yes, wipe it." So --wipe discards the whole SSD (blkdiscard) before the layout; without it, any data refuses.
#   sudo ~/homelab/hosts/australia/setup-vm-images-disk.sh /dev/disk/by-id/nvme-CT4000P310SSD8_2545544F1746 --wipe
set -euo pipefail
dev=$(readlink -f "${1:?usage: setup-vm-images-disk.sh /dev/disk/by-id/nvme-CT4000P310SSD8_<serial> [--wipe]}")
wipe=${2:-}
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
mnt=/srv/vm-images
if findmnt -no SOURCE "$mnt" >/dev/null 2>&1; then echo "$mnt is already mounted: $(findmnt -no SOURCE,SIZE "$mnt")"; exit 0; fi
sys=$(lsblk -no PKNAME "$(findmnt -no SOURCE /)")   # australia has no separate /boot
[ "/dev/$sys" != "$dev" ] || { echo "$dev is the system disk"; exit 1; }
[ "$(lsblk -no NAME "$dev" | wc -l)" = 1 ] || { echo "$dev has partitions: refusing"; lsblk "$dev"; exit 1; }
[ -z "$(wipefs -n "$dev")" ] || { echo "$dev has signatures: refusing"; wipefs -n "$dev"; exit 1; }
vgs vmdata-vg >/dev/null 2>&1 && { echo "vmdata-vg already exists"; exit 1; }
echo "new disk $dev: $(lsblk -dno SIZE,MODEL,SERIAL "$dev")"
if [ "$wipe" = --wipe ]; then blkdiscard -f "$dev"; echo "discarded every block of $dev"; fi
pvcreate -q "$dev"
vgcreate -q vmdata-vg "$dev"
lvcreate -q --yes --wipesignatures y -n vmimages -l 100%FREE vmdata-vg
mkfs.ext4 -q -L vmimages -m 0 /dev/vmdata-vg/vmimages
uuid=$(blkid -s UUID -o value /dev/vmdata-vg/vmimages)
install -d -m 711 "$mnt"
grep -q "$uuid" /etc/fstab || echo "UUID=$uuid $mnt ext4 noatime,nofail 0 2   # vm images on the P310 (homelab hosts/australia/setup-vm-images-disk.sh)" >> /etc/fstab
systemctl daemon-reload
mount "$mnt"
chown root:root "$mnt"
echo "mounted: $(findmnt -no SOURCE,SIZE,AVAIL "$mnt")"
