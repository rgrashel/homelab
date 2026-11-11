#!/usr/bin/env bash
# One-time (2026-11-11): move /srv/backup from the temporary LV (ubuntu-vg/backup-temp, temp-backup-volume.sh) onto the
# 4 TB Samsung 990 PRO. Steps: make the new volume (setup-backup-volume.sh's checks and layout) mounted at a staging
# path, stop Kopia, copy, swap the fstab entries, mount the new volume at /srv/backup, start Kopia.
# The temporary LV is NOT removed here (Rick's yes first): its fstab line is commented out and it stays as a copy.
#   sudo ~/homelab/hosts/tasmania/move-backup-to-ssd.sh /dev/disk/by-id/nvme-Samsung_SSD_990_PRO_4TB_<serial>
set -euo pipefail
dev=$(readlink -f "${1:?usage: move-backup-to-ssd.sh /dev/disk/by-id/nvme-Samsung_SSD_990_PRO_4TB_...}")
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
here=$(cd "$(dirname "$0")" && pwd)
stack=$here/../../stacks/backup
new=/mnt/backup-new
[ "$(findmnt -no SOURCE /srv/backup)" = /dev/mapper/ubuntu--vg-backup--temp ] || { echo "/srv/backup is not the temporary LV: nothing to move"; exit 1; }

# 1. The new volume, same checks and layout as setup-backup-volume.sh, mounted at a staging path for now.
if [ "$(findmnt -no SOURCE "$new" 2>/dev/null)" = /dev/mapper/backup--vg-backup ]; then
  echo "resuming: the new volume is already made and mounted at $new"     # a first run stopped after this step
else
  sys=$(lsblk -no PKNAME "$(findmnt -no SOURCE /boot)")
  [ "/dev/$sys" != "$dev" ] || { echo "$dev is the system disk"; exit 1; }
  [ "$(lsblk -no NAME "$dev" | wc -l)" = 1 ] || { echo "$dev has partitions: refusing"; lsblk "$dev"; exit 1; }
  [ -z "$(wipefs -n "$dev")" ] || { echo "$dev has signatures: refusing"; wipefs -n "$dev"; exit 1; }
  vgs backup-vg >/dev/null 2>&1 && { echo "backup-vg already exists"; exit 1; }
  echo "new disk $dev: $(lsblk -dno SIZE,MODEL,SERIAL "$dev")"
  pvcreate -q "$dev"
  vgcreate -q backup-vg "$dev"
  lvcreate -q -n backup -l 100%FREE backup-vg
  mkfs.ext4 -q -L backup -m 0 /dev/backup-vg/backup
  install -d "$new"
  mount -o noatime /dev/backup-vg/backup "$new"
fi

# 2. Stop Kopia (the only writer; nightly agents run at 03:30Z, offsite sync at 06:00Z) and copy.
docker compose -f "$stack/compose.yaml" stop kopia
trap 'docker compose -f "$stack/compose.yaml" start kopia' EXIT
echo "copying $(du -sh /srv/backup | cut -f1) ..."
rsync -aHAX --numeric-ids --delete /srv/backup/ "$new"/
# Verify: a second pass must find nothing left to copy, and file counts must match.
left=$(rsync -aHAXn --numeric-ids --out-format='%n' /srv/backup/ "$new"/ | { grep -v '/$' || true; } | wc -l)   # grep finds nothing on success
[ "$left" = 0 ] || { echo "verify failed: $left files differ; new volume left at $new, /srv/backup unchanged"; exit 1; }
[ "$(find /srv/backup | wc -l)" = "$(find "$new" | wc -l)" ] || { echo "verify failed: file counts differ"; exit 1; }

# 3. Swap: the new volume becomes /srv/backup; the temporary LV's fstab line is commented out (LV kept).
umount "$new"; rmdir "$new"
umount /srv/backup
sed -i 's|^\(UUID=[^ ]* /srv/backup .*temp-backup-volume.sh\)$|# \1   (moved to the 990 PRO 2026-11-11; LV kept until Rick says)|' /etc/fstab
uuid=$(blkid -s UUID -o value /dev/backup-vg/backup)
grep -q "$uuid" /etc/fstab || echo "UUID=$uuid /srv/backup ext4 defaults,noatime 0 2   # homelab: backup volume on the 990 PRO (move-backup-to-ssd.sh)" >> /etc/fstab
systemctl daemon-reload
mount /srv/backup
findmnt /srv/backup
df -h /srv/backup | tail -1
# 4. Kopia starts again via the EXIT trap.
