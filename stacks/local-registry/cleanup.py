#!/usr/bin/env python3
"""Nightly cleanup of the local registry (stack local-registry): per repository delete an image (by digest) only when it
is both older than KEEP_DAYS and not among the KEEP newest; garbage collection then frees the space (cleanup.sh).

Age is the PUSH time: the mtime of the tag's current/link file in the registry's storage (mounted read-only at /data).
Not the image config's "created": shirelto's images are reproducible builds with created = 1970-01-01 on every image,
so sorting by it kept an arbitrary 10 (2026-11-17, lab-lead: it had kept 11-12's images and deleted newer ones).
Deploy to dev is to read the image only from here (shirelto-lead 2026-11-17), so tags must stay for days."""
import json, os, time, urllib.request

REG = os.environ.get("REGISTRY", "http://100.86.175.2:5005")
DATA = os.environ.get("DATA", "/data/docker/registry/v2/repositories")
KEEP = int(os.environ.get("KEEP") or "10")
KEEP_DAYS = float(os.environ.get("KEEP_DAYS") or "14")
# Repositories never pruned. shirelto-runner-base: the agent runner's pom pins its digest for as long as the base's
# Dockerfile is unchanged, possibly well past KEEP_DAYS (shirelto-lead 2026-11-30, #1483 follow-up).
EXEMPT = {"shirelto-runner-base"}
ACCEPT = ", ".join([
    "application/vnd.oci.image.index.v1+json", "application/vnd.oci.image.manifest.v1+json",
    "application/vnd.docker.distribution.manifest.list.v2+json", "application/vnd.docker.distribution.manifest.v2+json"])
DRY = os.environ.get("DRY_RUN") == "1"

def req(path, method="GET"):
    r = urllib.request.Request(REG + path, method=method, headers={"Accept": ACCEPT})
    with urllib.request.urlopen(r, timeout=30) as resp:
        return resp.headers, (resp.read() if method != "HEAD" else b"")

def pushed(repo, tag):
    """Push time of a tag; +inf if storage can't tell, so that image is kept."""
    try:
        return os.stat(f"{DATA}/{repo}/_manifests/tags/{tag}/current/link").st_mtime
    except OSError:
        return float("inf")

def utc(t):
    return "unknown" if t == float("inf") else time.strftime("%Y-%m-%dT%H:%MZ", time.gmtime(t))

cutoff = time.time() - KEEP_DAYS * 86400
_, body = req("/v2/_catalog?n=1000")
for repo in json.loads(body).get("repositories", []):
    if repo in EXEMPT:
        print(f"{repo}: exempt, not pruned")
        continue
    _, body = req(f"/v2/{repo}/tags/list")
    images = {}                                            # digest -> [newest push time of its tags, [tags]]
    for tag in json.loads(body).get("tags") or []:
        headers, _ = req(f"/v2/{repo}/manifests/{tag}", method="HEAD")
        entry = images.setdefault(headers["Docker-Content-Digest"], [0.0, []])
        entry[0] = max(entry[0], pushed(repo, tag))
        entry[1].append(tag)
    ordered = sorted(images.items(), key=lambda kv: kv[1][0], reverse=True)
    deleted = 0
    for digest, (when, tags) in ordered[KEEP:]:
        if when >= cutoff:
            continue
        if not DRY:
            req(f"/v2/{repo}/manifests/{digest}", method="DELETE")
        deleted += 1
        print(f"{'would delete' if DRY else 'deleted'} {repo} {','.join(tags)} (pushed {utc(when)})")
    print(f"{repo}: kept {len(ordered) - deleted} of {len(ordered)} (newest {KEEP} + all pushed in the last {KEEP_DAYS:g} days)")
