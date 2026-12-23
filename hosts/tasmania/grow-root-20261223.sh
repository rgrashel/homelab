#!/usr/bin/env bash
# One-time allocation of Tasmania's remaining system SSD space, requested
# by Rick on 2026-12-23. Test by default. Pass --apply to grow the live root.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $EUID == 0 && $(hostname) == tasmania ]]
[[ $# == 0 || ( $# == 1 && $1 == --apply ) ]]
lv=/dev/ubuntu-vg/ubuntu-lv
target=118453   # absolute number of 4 MiB extents on the system PV
[[ $(findmnt -no SOURCE,FSTYPE /) == '/dev/mapper/ubuntu--vg-ubuntu--lv ext4' ]]
[[ $(findmnt -no SOURCE /srv/backup) == /dev/mapper/backup--vg-backup ]]
[[ $(readlink -f "$lv") == "$(readlink -f "$(findmnt -no SOURCE /)")" ]]
[[ $(pvs --noheadings -o pv_name --select vg_name=ubuntu-vg | xargs) == /dev/nvme1n1p3 ]]
[[ $(vgs --noheadings --units b --nosuffix -o lv_count,vg_extent_size,vg_extent_count,vg_free_count ubuntu-vg | xargs) == '1 4194304 118453 92853' ]]
[[ $(blockdev --getsize64 "$lv") == 107374182400 ]]
[[ $(tune2fs -l "$lv" | awk '/^Filesystem state:/ {print $3}') == clean ]]
lvextend --test --extents "$target" "$lv"
if [[ $# == 0 ]]; then exit 0; fi
out=$(mktemp -d /srv/backup/stage/tasmania-lvm-XXXXXXXX)
vgcfgbackup --file "$out/ubuntu-vg.before" ubuntu-vg
test -s "$out/ubuntu-vg.before"
echo "Saved LVM metadata in $out"
lvextend --extents "$target" --resizefs --fsmode nochange "$lv"
[[ $(blockdev --getsize64 "$lv") == $((target*4194304)) ]]
[[ $(vgs --noheadings -o vg_free_count ubuntu-vg | xargs) == 0 ]]
fsbytes=$(tune2fs -l "$lv" | awk '/^Block count:/ {n=$3} /^Block size:/ {b=$3} END {printf "%.0f", n*b}')
[[ $fsbytes == $((target*4194304)) ]]
df -hT / /srv/backup
