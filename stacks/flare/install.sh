#!/usr/bin/env bash
# Runs ON greenland as rick (apply.sh): builds the Flare + ignition image (Dockerfile here). CPU only; no GPU, no model.
# Skips the build when the tag exists, so a re-apply does nothing. Build log: ~/flare-build.log.
set -euo pipefail
cd "$(dirname "$0")"
# -rsp2 = with patches/inkling2-row-shard-pcie.patch. The unpatched tag (same name without -rsp2) stays on greenland
# for the serving core gb202-tp4-202612120552 until the patched one is measured.
TAG=flare-prep:hfi-1204b6d-hfr-d14ddc9-fi-123e5bd-rsp2
if docker image inspect "$TAG" >/dev/null 2>&1; then echo "$TAG present"; exit 0; fi
echo "building $TAG ($(date -u +%FT%TZ))"
DOCKER_BUILDKIT=1 docker build --progress=plain -t "$TAG" . 2>&1 | tee ~/flare-build.log | grep -E "^#[0-9]+ (DONE|ERROR)|error" || true
docker image inspect "$TAG" >/dev/null 2>&1 || { echo "build failed: see ~/flare-build.log"; exit 1; }
echo "built $TAG ($(date -u +%FT%TZ)): $(docker run --rm "$TAG" flare --version 2>&1 | head -1)"
