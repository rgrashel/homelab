#!/usr/bin/env bash
# TEMPORARY (2026-11-10, until the 4 TB SSD is installed): a 300 GB volume in ubuntu-vg's unused space, mounted at
# /srv/backup, so backups can start today. Afterwards: copy /srv/backup to the new drive (setup-backup-volume.sh),
# then remove this volume (lvremove ubuntu-vg/backup-temp) and its fstab line, which returns the space.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
lvs ubuntu-vg/backup-temp >/dev/null 2>&1 && { echo "already exists"; exit 0; }
lvcreate -q -n backup-temp -L 300G ubuntu-vg
mkfs.ext4 -q -L backup-temp -m 0 /dev/ubuntu-vg/backup-temp
install -d /srv/backup
uuid=$(blkid -s UUID -o value /dev/ubuntu-vg/backup-temp)
echo "UUID=$uuid /srv/backup ext4 defaults,noatime,nofail 0 2   # homelab TEMPORARY: temp-backup-volume.sh" >> /etc/fstab
systemctl daemon-reload
mount /srv/backup
install -d -m 700 /srv/backup/kopia /srv/backup/stage
df -h /srv/backup | tail -1
