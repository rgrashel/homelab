#!/usr/bin/env bash
# Copies one model folder from the transfer drive (mounted read-only at /mnt/modelxfer by the unit) to $MODEL_ROOT/$DEST.
# The unit unmounts the drive when this exits; homelab-model-verify@<job> then checks the local copy. No network copies.
set -euo pipefail
job=$1; here=$(dirname "$(realpath "$0")")
[[ $job =~ ^[a-z0-9.-]+$ && -f $here/jobs/$job.env ]] || { echo "model-import: unknown job $job"; exit 2; }
# shellcheck source=/dev/null
. "$here/jobs/$job.env"
# Per-host settings (apply.sh copies env/<host>.env to .env), e.g. MODEL_ROOT on australia.
[ ! -f "$here/.env" ] || . "$here/.env"
src=/mnt/modelxfer/$SRC; dst=$MODEL_ROOT/$DEST
mountpoint -q /mnt/modelxfer || { echo "model-import: FAILED drive not mounted"; exit 1; }
[[ -d $src/model && -f $src/sha256.txt ]] || { echo "model-import: FAILED $src has no model/ or sha256.txt"; exit 1; }
need=$(du -sb "$src" | cut -f1); have=$(du -sb "$dst" | cut -f1)
(( $(df -B1 --output=avail "$MODEL_ROOT" | tail -1) + have > need + 20000000000 )) || { echo "model-import: FAILED not enough room on $MODEL_ROOT"; exit 1; }
echo "model-import: copy $((need/1000000000)) GB $src -> $dst start $(date -u +%FT%TZ)"
rsync -a --info=stats1 "$src/" "$dst/"
sync
echo "model-import: copied $(date -u +%FT%TZ); drive unmounts now, checksums next"
