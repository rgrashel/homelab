#!/usr/bin/env bash
# Runs ON greenland (apply.sh), as lab-lead. Stack glm53-greenland: GLM-5.3-Flash with LIL's glm53-tp2 preset (Rick 2026-12-22).
# Never starts or stops the engine (start.sh / stop.sh do) and enables no boot unit (ds41-greenland-boot stays as it is).
#  1. Checks the image is present and model-dl's download is complete (every LFS file in sha256.txt, which model-dl verified).
#  2. Builds a Hugging Face cache at $HFHOME: blobs/<sha256> = hardlinks of the downloaded files, snapshots/$REV/ links to them,
#     refs/qad2-kda-w8a16-csf = $REV. The image's launcher (cached_csf_twin) then serves the pinned 96f27f8c from this snapshot
#     offline, since its content digest equals the pin's; install.sh computes that digest the launcher's way and refuses a mismatch,
#     then files the same links under snapshots/$PIN_REV as well (other offline lookups ask for the pinned name directly).
set -euo pipefail
cd "$(dirname "$0")"
[ "${HOMELAB_HOST:?}" = greenland ] || { echo "glm53-greenland: greenland only"; exit 1; }
[ "$(id -un)" = lab-lead ] || { echo "glm53-greenland: apply as lab-lead"; exit 1; }
. ./engine.env
docker image inspect "$IMAGE" >/dev/null 2>&1 || { echo "glm53-greenland: image missing ($IMAGE)"; exit 1; }
[ -s "$DL/sha256.txt" ] && [ -f "$DL/meta.json" ] || { echo "glm53-greenland: download not done ($DL)"; exit 1; }
python3 -I - "$DL" "$HFHOME" "$REPO" "$REV" "$PIN_DIGEST" "$PIN_REV" <<'PY'
import hashlib, json, os, sys
from pathlib import Path
dl, hf, repo, rev, pin, pin_rev = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3], sys.argv[4], sys.argv[5], sys.argv[6]
src = dl / "model"
meta = {s["rfilename"]: s for s in json.load(open(dl / "meta.json"))["siblings"]}
verified = dict(reversed(l.split("  ", 1)) for l in (dl / "sha256.txt").read_text().splitlines() if l)
verified = {k.strip().removeprefix("model/"): v for k, v in verified.items()}
for name, s in meta.items():
    f = src / name
    if not f.is_file() or f.stat().st_size != s.get("size", f.stat().st_size if f.is_file() else -1):
        sys.exit(f"glm53-greenland: {name} missing or wrong size")
    if s.get("lfs") and verified.get(name) != s["lfs"]["sha256"]:
        sys.exit(f"glm53-greenland: {name} not verified by model-dl")
base = hf / "hub" / f"models--{repo.replace('/', '--')}"
blobs, snap = base / "blobs", base / "snapshots" / rev
for d in (blobs, snap, base / "refs"):
    d.mkdir(parents=True, exist_ok=True)
for name, s in meta.items():
    f, link = src / name, snap / name
    link.parent.mkdir(parents=True, exist_ok=True)
    if s.get("lfs"):
        b = blobs / s["lfs"]["sha256"]
        if not b.exists():
            os.link(f, b)
        if not link.is_symlink():
            link.unlink(missing_ok=True)
            link.symlink_to(os.path.relpath(b, link.parent))
    elif not link.exists():
        os.link(f, link)
(base / "refs" / "qad2-kda-w8a16-csf").write_text(rev)
# The launcher's csf_hf_content_digest (image /opt/lil/runtime/launcher.py), on the snapshot just built.
h = hashlib.sha256(b"lil-fp4-csf-hf-v1\0")
for n in ("config.json", "model.safetensors.index.json"):
    h.update((snap / n).read_bytes() + b"\0")
for n in sorted(set(json.loads((snap / "model.safetensors.index.json").read_text())["weight_map"].values())):
    t = Path(os.path.realpath(snap / n))
    h.update(f"{n}\0{t.name if t.parent.name == 'blobs' else t.stat().st_size}\0".encode())
if h.hexdigest() != pin:
    sys.exit(f"glm53-greenland: snapshot digest {h.hexdigest()} != pinned 96f27f8c digest {pin}")
# Same snapshot under the pinned revision's name: identical links to the same blobs (proven identical by the digest above).
alias = base / "snapshots" / pin_rev
for p in sorted(snap.rglob("*")):
    if p.is_dir():
        continue
    a = alias / p.relative_to(snap)
    a.parent.mkdir(parents=True, exist_ok=True)
    if a.is_symlink() or a.exists():
        continue
    if p.is_symlink():
        a.symlink_to(os.path.relpath(os.path.realpath(p), a.parent))
    else:
        os.link(p, a)
print(f"glm53-greenland: HF cache {snap} built, content digest = pinned 96f27f8c ({pin[:12]}); also filed as snapshots/{pin_rev[:8]}")
PY
mkdir -p "$HOME/.local/state/glm53-greenland/logs"
echo "glm53-greenland: installed; engine $(docker inspect -f '{{.State.Status}}' "$NAME" 2>/dev/null || echo absent)"
