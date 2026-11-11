#!/usr/bin/env python3
"""Nightly cleanup of the local registry (stack local-registry): per repository keep the KEEP newest images (by the
image config's "created" time), delete the rest by digest. Garbage collection then frees the space (cleanup.sh)."""
import json, os, sys, urllib.request

REG = os.environ.get("REGISTRY", "http://100.86.175.2:5005")
KEEP = int(os.environ.get("KEEP", "10"))
ACCEPT = ", ".join([
    "application/vnd.oci.image.index.v1+json", "application/vnd.oci.image.manifest.v1+json",
    "application/vnd.docker.distribution.manifest.list.v2+json", "application/vnd.docker.distribution.manifest.v2+json"])

def req(path, method="GET", accept=ACCEPT):
    r = urllib.request.Request(REG + path, method=method, headers={"Accept": accept})
    with urllib.request.urlopen(r, timeout=30) as resp:
        return resp.headers, (resp.read() if method != "HEAD" else b"")

def created(repo, manifest):
    m = json.loads(manifest)
    if "manifests" in m:                                   # an index: use its first platform manifest
        _, manifest = req(f"/v2/{repo}/manifests/{m['manifests'][0]['digest']}")
        m = json.loads(manifest)
    _, cfg = req(f"/v2/{repo}/blobs/{m['config']['digest']}")
    return json.loads(cfg).get("created", "")

_, body = req("/v2/_catalog?n=1000")
for repo in json.loads(body).get("repositories", []):
    _, body = req(f"/v2/{repo}/tags/list")
    images = {}                                            # digest -> (created, [tags])
    for tag in json.loads(body).get("tags") or []:
        headers, manifest = req(f"/v2/{repo}/manifests/{tag}")
        digest = headers["Docker-Content-Digest"]
        images.setdefault(digest, [created(repo, manifest), []])[1].append(tag)
    ordered = sorted(images.items(), key=lambda kv: kv[1][0], reverse=True)
    for digest, (when, tags) in ordered[KEEP:]:
        req(f"/v2/{repo}/manifests/{digest}", method="DELETE")
        print(f"deleted {repo} {','.join(tags)} ({when})")
    print(f"{repo}: kept {min(len(ordered), KEEP)} of {len(ordered)}")
