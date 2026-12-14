#!/usr/bin/env bash
# Copies a verified download (/srv/backup/model-dl/<job>) to the transfer drive (label modelxfer, mounted at /mnt/modelxfer
# by the unit) and checks every LFS file there against the Hub's sha256, read back from the drive (page cache dropped).
# Never deletes anything on the drive: if it lacks room it lists what is there and stops. Last line: OK or FAILED.
set -euo pipefail
job=$1
[[ $job =~ ^[a-z0-9.-]+$ ]] || { echo "model-xfer: bad job $job"; exit 2; }
src=/srv/backup/model-dl/$job; dst=/mnt/modelxfer/$job
mountpoint -q /mnt/modelxfer || { echo "model-xfer: FAILED drive not mounted"; exit 1; }
! systemctl is-active -q "homelab-model-dl@$job.service" || { echo "model-xfer: FAILED download still running"; exit 1; }
last=$(sudo -n journalctl -u "homelab-model-dl@$job.service" -o cat --no-pager | grep '^model-dl: \(OK\|FAILED\)' | tail -1 || true)
[[ $last == "model-dl: OK "* ]] || { echo "model-xfer: FAILED download not verified (last: ${last:-none})"; exit 1; }
echo "model-xfer: drive holds:"; du -sh /mnt/modelxfer/* 2>/dev/null | sed 's/^/  /' || true
need=$(du -sb "$src/model" | cut -f1); have=$(du -sb "$dst" 2>/dev/null | cut -f1 || echo 0)
avail=$(( $(df -B1 --output=avail /mnt/modelxfer | tail -1) + ${have:-0} ))
(( avail > need + 2000000000 )) || { echo "model-xfer: FAILED not enough room: need $((need/1000000000)) GB, have $((avail/1000000000)) GB; nothing deleted"; exit 1; }
echo "model-xfer: copy $((need/1000000000)) GB start $(date -u +%FT%TZ)"
mkdir -p "$dst"
rsync -a --info=stats1 "$src/model" "$src/sha256.txt" "$src/meta.json" "$dst/"
sync
echo "model-xfer: copied $(date -u +%FT%TZ), verifying from the drive"
sudo -n /usr/sbin/sysctl -q vm.drop_caches=1
cd "$dst"
bad=$(sha256sum -c sha256.txt 2>&1 | grep -v ': OK$' || true)
[ -z "$bad" ] || { echo "$bad"; echo "model-xfer: FAILED checksum on drive $(date -u +%FT%TZ)"; exit 1; }
echo "model-xfer: OK $(grep -c . sha256.txt) LFS files verified on drive $(date -u +%FT%TZ)"
