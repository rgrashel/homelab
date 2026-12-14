#!/usr/bin/env bash
# Checks every LFS file of an imported model against the Hub's sha256 (sha256.txt written by model-dl). Last line: OK or FAILED.
set -euo pipefail
job=$1; here=$(dirname "$(realpath "$0")")
[[ $job =~ ^[a-z0-9.-]+$ && -f $here/jobs/$job.env ]] || { echo "model-verify: unknown job $job"; exit 2; }
# shellcheck source=/dev/null
. "$here/jobs/$job.env"
# Per-host settings (apply.sh copies env/<host>.env to .env), e.g. MODEL_ROOT on australia.
[ ! -f "$here/.env" ] || . "$here/.env"
cd "$MODEL_ROOT/$DEST"
echo "model-verify: $MODEL_ROOT/$DEST start $(date -u +%FT%TZ)"
bad=$(sha256sum -c sha256.txt 2>&1 | grep -v ': OK$' || true)
[ -z "$bad" ] || { echo "$bad"; echo "model-verify: FAILED $(date -u +%FT%TZ)"; exit 1; }
echo "model-verify: OK $(grep -c . sha256.txt) LFS files verified $(date -u +%FT%TZ)"
