#!/usr/bin/env bash
# Downloads one Hugging Face model at a pinned revision into ${DL_ROOT:-/srv/backup/model-dl}/<job>/model, resumable, PAR (default 8) in parallel,
# a connection slower than 5 MB/s for 60 s is dropped and resumed on a new one (up to 20 tries per file);
# Local jobs verify LFS files here. For --usb the receiving server verifies after import.
# <job> names jobs/<job>.env (REPO, REV). Status lines go to the journal; the last line says OK or FAILED.
set -euo pipefail
job=$1; here=$(dirname "$(realpath "$0")")
jobs=$here/jobs
case ${2:-} in
  --usb) jobs=$here/jobs/usb ;;
  '') ;;
  *) echo "model-dl: unknown destination"; exit 2 ;;
esac
[[ $job =~ ^[a-z0-9.-]+$ && $job != .* && -f $jobs/$job.env ]] || { echo "model-dl: unknown job $job"; exit 2; }
# shellcheck source=/dev/null
. "$jobs/$job.env"
[[ $REPO =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ && $REV =~ ^[0-9a-f]{40}$ ]] || { echo "model-dl: bad REPO/REV"; exit 2; }
if [[ ${2:-} == --usb ]]; then
  out=/mnt/modelxfer/$job
  # The transfer unit has already mounted the drive and created the job directory.
  device=$(realpath -e /dev/disk/by-label/modelxfer)
  findmnt -rn -M /mnt/modelxfer -S "$device" >/dev/null || { echo "model-dl: FAILED expected modelxfer mount"; exit 1; }
  [[ ! -L $out && ! -L $out/model && -z ${SEED:-} ]] || { echo "model-dl: unsafe USB destination or seed"; exit 1; }
  cd "$out"
  mkdir -p model
else
  out=${DL_ROOT:-/srv/backup/model-dl}/$job; mkdir -p "$out/model"; cd "$out"
fi
echo "model-dl: $REPO @$REV -> $out start $(date -u +%FT%TZ)"
curl -q -sfL --retry 5 --max-time 120 "https://huggingface.co/api/models/$REPO/revision/$REV?blobs=true" -o meta.json
python3 -I - "$REPO" "$REV" "${2:-}" <<'PY'
import json, os, shutil, sys
repo, rev, mode = sys.argv[1:]
m = json.load(open("meta.json"))
assert m["sha"] == rev, (m["sha"], rev)
if not m["siblings"]:
    sys.exit("model-dl: empty file list")
need = 0
with open("files.tsv", "w") as f, open("sha256.txt", "w") as s:
    for x in m["siblings"]:
        p = x["rfilename"]
        assert ".." not in p.split("/") and not p.startswith("/"), p
        if mode == "--usb":
            dest = "model/" + p
            if not os.path.isfile(dest):
                have = os.path.getsize(dest + ".part") if os.path.isfile(dest + ".part") else 0
                need += max(0, x["size"] - have)
        f.write(f"https://huggingface.co/{repo}/resolve/{rev}/{p}\tmodel/{p}\n")
        if x.get("lfs"):
            s.write(f'{x["lfs"]["sha256"]}  model/{p}\n')
if mode == "--usb" and shutil.disk_usage(".").free < need + 2_000_000_000:
    sys.exit("model-dl: insufficient USB space, nothing deleted")
print(f'model-dl: {len(m["siblings"])} files, {sum(1 for x in m["siblings"] if x.get("lfs"))} LFS, '
      f'{sum(x.get("size") or 0 for x in m["siblings"]) / 1e9:.1f} GB')
PY
if [[ ${2:-} == --usb ]]; then
  # A completed curl is the only step before rename. Keep partial files on USB for resume.
  while IFS=$'\t' read -r url file; do printf '%s\0%s\0' "$url" "$file"; done < files.tsv |
    xargs -0 -r -n2 -P"${PAR:-8}" bash -c '
      set -eu
      [[ ! -f $1 ]] || exit 0
      mkdir -p "$(dirname "$1")"
      for attempt in {1..20}; do
        if curl -q -sfL --connect-timeout 30 --speed-limit 1000000 --speed-time 90 -C - -o "$1.part" "$0"; then
          mv -T "$1.part" "$1"
          echo "model-dl: received $1"
          exit 0
        fi
        echo "model-dl: retry $attempt $1"
        sleep 10
      done
      echo "model-dl: FAILED $1"; exit 1
    ' || { echo "model-dl: FAILED USB download"; exit 1; }
  sync -f .
  echo "model-dl: USB download finished $(date -u +%FT%TZ), checksums deferred to server import"
  exit 0
fi
# SEED (optional, job env): a finished model-dl job dir on this host. Files whose Hub sha256 equals one in SEED's sha256.txt
# are copied from it instead of downloaded (local cp, never a link: the seed may be a live engine's pack). The final
# sha256 check below covers the copies too.
if [ -n "${SEED:-}" ] && [ -f "$SEED/sha256.txt" ]; then
  n=0; while read -r h o; do
    s=$(awk -v h="$h" '$1 == h {print $2; exit}' "$SEED/sha256.txt")
    [ -n "$s" ] && [ -f "$SEED/$s" ] && [ ! -f "$o" -o "$(stat -c %s "$o" 2>/dev/null)" != "$(stat -c %s "$SEED/$s")" ] || continue
    mkdir -p "$(dirname "$o")"; cp "$SEED/$s" "$o.seed" && mv "$o.seed" "$o"; n=$((n + 1))
  done < sha256.txt
  echo "model-dl: seeded $n LFS files from $SEED $(date -u +%FT%TZ)"
fi
fail=$(while IFS=$'\t' read -r u o; do printf '%s\0%s\0' "$u" "$o"; done < files.tsv |
  xargs -0 -n2 -P"${PAR:-8}" bash -c 'mkdir -p "$(dirname "$1")"; for t in $(seq 20); do curl -sfL --retry 5 -C - --speed-limit 5000000 --speed-time 60 -o "$1" "$0" && exit 0; sleep 10; done; echo "FAILED $1"' || true)
[ -z "$fail" ] || { echo "$fail"; echo "model-dl: FAILED downloads $(date -u +%FT%TZ)"; exit 1; }
echo "model-dl: downloaded $(du -sh model | cut -f1) $(date -u +%FT%TZ), verifying"
bad=$(sha256sum -c sha256.txt 2>&1 | grep -v ': OK$' || true)
[ -z "$bad" ] || { echo "$bad"; echo "model-dl: FAILED checksum $(date -u +%FT%TZ)"; exit 1; }
echo "model-dl: OK $(grep -c . sha256.txt) LFS files verified $(date -u +%FT%TZ)"
