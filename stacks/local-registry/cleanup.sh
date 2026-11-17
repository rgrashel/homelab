#!/bin/sh
# Run by homelab-local-registry-cleanup.service: delete old images, then garbage-collect their layers.
set -e
dir=$(dirname "$(readlink -f "$0")")
docker run --rm --network host -v "$dir/cleanup.py:/cleanup.py:ro" -v local-registry_data:/data:ro -e KEEP -e KEEP_DAYS -e DRY_RUN python@sha256:1e1f6334529d1fb26a2ef619d7cffb30a7c7d7cc1cc7338ebee283a58d1aeaca python3 /cleanup.py
docker exec local-registry registry garbage-collect --delete-untagged /etc/distribution/config.yml | tail -1
