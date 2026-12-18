#!/usr/bin/env bash
# Downloads one Hugging Face model at a pinned revision into ${DL_ROOT:-/srv/backup/model-dl}/<job>/model, resumable, PAR (default 8) in parallel,
# a connection slower than 5 MB/s for 60 s is dropped and resumed on a new one (up to 20 tries per file);
# then checks every LFS file against the sha256 the Hub lists. Run by homelab-model-dl@<job>.service as lab-lead;
# <job> names jobs/<job>.env (REPO, REV). Status lines go to the journal; the last line says OK or FAILED.
set -euo pipefail
job=$1; here=$(dirname "$(realpath "$0")")
[[ $job =~ ^[a-z0-9.-]+$ && -f $here/jobs/$job.env ]] || { echo "model-dl: unknown job $job"; exit 2; }
# shellcheck source=/dev/null
. "$here/jobs/$job.env"
[[ $REPO =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ && $REV =~ ^[0-9a-f]{40}$ ]] || { echo "model-dl: bad REPO/REV"; exit 2; }
out=${DL_ROOT:-/srv/backup/model-dl}/$job; mkdir -p "$out/model"; cd "$out"
echo "model-dl: $REPO @$REV -> $out start $(date -u +%FT%TZ)"
curl -sfL --retry 5 --max-time 120 "https://huggingface.co/api/models/$REPO/revision/$REV?blobs=true" -o meta.json
python3 -I - "$REPO" "$REV" <<'PY'
import json, sys
repo, rev = sys.argv[1], sys.argv[2]
m = json.load(open("meta.json"))
assert m["sha"] == rev, (m["sha"], rev)
with open("files.tsv", "w") as f, open("sha256.txt", "w") as s:
    for x in m["siblings"]:
        p = x["rfilename"]
        assert ".." not in p.split("/") and not p.startswith("/"), p
        f.write(f"https://huggingface.co/{repo}/resolve/{rev}/{p}\tmodel/{p}\n")
        if x.get("lfs"):
            s.write(f'{x["lfs"]["sha256"]}  model/{p}\n')
print(f'model-dl: {len(m["siblings"])} files, {sum(1 for x in m["siblings"] if x.get("lfs"))} LFS, '
      f'{sum(x.get("size") or 0 for x in m["siblings"]) / 1e9:.1f} GB')
PY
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
