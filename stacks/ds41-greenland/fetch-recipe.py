#!/usr/bin/env python3
# Downloads recipe/ of diffbot's DeepSeek-V4.1-Flash-1214 EXL3 pack at one pinned revision into DEST (a new directory), and
# checks every file against the Hub's own hash: sha256 for LFS files, the git blob sha1 for the rest. Only the recipe
# (~180 MB of scripts, patches and prebuilt kernels), never model weights (those stay on /data and move by thumb drive).
# Usage: fetch-recipe.py <revision sha> <dest dir>   (dest must not exist; it is filled via <dest>.partial, then renamed)
import hashlib, json, os, re, sys, urllib.request

REPO = "diffbot/DeepSeek-V4.1-Flash-1214-EXL3-3bpw-2x-RTX-PRO-6000"
rev, dest = sys.argv[1], sys.argv[2]
if not re.fullmatch(r"[0-9a-f]{40}", rev):
    sys.exit("revision must be a full 40-character commit sha")
if os.path.exists(dest):
    sys.exit(f"{dest} exists already")
tmp = dest + ".partial"


def get(url):
    return urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "homelab-fetch-recipe"}), timeout=120)


files, url = [], f"https://huggingface.co/api/models/{REPO}/tree/{rev}/recipe?recursive=true"
while url:
    r = get(url)
    files += [e for e in json.load(r) if e["type"] == "file"]
    m = re.search(r'<([^>]+)>;\s*rel="next"', r.headers.get("Link") or "")
    url = m.group(1) if m else None
if not files:
    sys.exit("no recipe files listed at that revision")

total = 0
for e in files:
    path = e["path"]
    assert path.startswith("recipe/") and ".." not in path.split("/"), path
    out = os.path.join(tmp, path[len("recipe/"):])
    os.makedirs(os.path.dirname(out), exist_ok=True)
    data = get(f"https://huggingface.co/{REPO}/resolve/{rev}/{path}").read()
    if len(data) != e["size"]:
        sys.exit(f"{path}: size {len(data)} != {e['size']}")
    lfs = e.get("lfs")
    if lfs:
        ok = hashlib.sha256(data).hexdigest() == lfs["oid"]
    else:
        ok = hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest() == e["oid"]
    if not ok:
        sys.exit(f"{path}: hash mismatch")
    with open(out, "wb") as f:
        f.write(data)
    if path.endswith(".sh"):
        os.chmod(out, 0o755)
    total += len(data)
with open(os.path.join(tmp, ".recipe-revision"), "w") as f:
    f.write(f"{REPO}@{rev}\n")
os.rename(tmp, dest)
print(f"fetched {len(files)} recipe files, {total} bytes, all hashes match, into {dest}")
