#!/usr/bin/env bash
# One-time, after the 4 TB SSD is installed: make it the backup volume, mounted at /srv/backup (ext4 on its own LVM
# volume group "backup-vg", so a later drive swap is a pvmove with no change to Kopia).
#   sudo ~/homelab/hosts/tasmania/setup-backup-volume.sh /dev/nvmeXn1
# Refuses: the system disk, any disk with partitions or a filesystem/LVM signature, an already-set-up volume.
set -euo pipefail
dev=${1:?usage: setup-backup-volume.sh /dev/nvmeXn1}
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
[ -b "$dev" ] || { echo "$dev is not a block device"; exit 1; }
sys=$(lsblk -no PKNAME "$(findmnt -no SOURCE /boot)")
[ "/dev/$sys" != "$dev" ] || { echo "$dev is the system disk"; exit 1; }
[ "$(lsblk -no NAME "$dev" | wc -l)" = 1 ] || { echo "$dev has partitions: refusing"; lsblk "$dev"; exit 1; }
[ -z "$(wipefs -n "$dev")" ] || { echo "$dev has signatures: refusing"; wipefs -n "$dev"; exit 1; }
vgs backup-vg >/dev/null 2>&1 && { echo "backup-vg already exists"; exit 1; }
echo "$dev: $(lsblk -dno SIZE,MODEL,SERIAL "$dev")"
pvcreate -q "$dev"
vgcreate -q backup-vg "$dev"
lvcreate -q -n backup -l 100%FREE backup-vg
mkfs.ext4 -q -L backup -m 0 /dev/backup-vg/backup
install -d /srv/backup
uuid=$(blkid -s UUID -o value /dev/backup-vg/backup)
grep -q "$uuid" /etc/fstab || echo "UUID=$uuid /srv/backup ext4 defaults,noatime 0 2   # homelab: setup-backup-volume.sh" >> /etc/fstab
systemctl daemon-reload
mount /srv/backup
install -d -m 700 /srv/backup/kopia /srv/backup/stage
df -h /srv/backup | tail -1
