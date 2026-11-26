#!/usr/bin/env bash
# One-time (2026-11-26, Rick "Yes, go ahead."): move australia-dev's disk image onto /srv/vm-images (the P310) while the VM
# runs (virsh blockcopy, proven on a throwaway VM the same day: pivot works, libvirt updates the persistent definition, a
# restart boots from the new file), then grow it live. The guest then grows vda1 and / itself (growpart + resize2fs).
# The old image stays at /var/lib/libvirt/images/australia-dev.qcow2 as a fallback until Rick says it can go.
#   sudo ~/homelab/hosts/australia/move-australia-dev-disk.sh 1T
set -euo pipefail
size=${1:?usage: move-australia-dev-disk.sh <new size, e.g. 1T>}
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
old=/var/lib/libvirt/images/australia-dev.qcow2 new=/srv/vm-images/australia-dev.qcow2
findmnt /srv/vm-images >/dev/null || { echo "/srv/vm-images not mounted"; exit 1; }
cur=$(virsh domblklist australia-dev | awk '$1=="vda"{print $2}')
if [ "$cur" = "$old" ]; then
  [ ! -e "$new" ] || { echo "$new exists already: refusing"; exit 1; }
  virsh blockcopy australia-dev vda "$new" --wait --verbose --pivot --transient-job
fi
[ "$(virsh domblklist australia-dev | awk '$1=="vda"{print $2}')" = "$new" ] || { echo "vda is not on $new"; exit 1; }
virsh dumpxml --inactive australia-dev | grep -q "source file='$new'" || { echo "persistent definition still points elsewhere"; exit 1; }
virsh blockresize australia-dev vda "$size"
virsh domblkinfo australia-dev vda
