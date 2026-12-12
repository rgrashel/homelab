#!/usr/bin/env bash
# Runs ON greenland as rick, by hand (not from install.sh): serves the exported Inkling 2 Small Flare core on all 4 GPUs.
# Core: ignition export of 2026-12-12 05:31Z (inkling2-small-export.sh, try 7), gb202-tp4-202612120531 in /data/flare/cores.
# Loopback only (127.0.0.1:30001, OpenAI API), no mDNS, no LiteLLM route (Rick's call). Needs the GPUs free (DeepSeek
# ds41-r39 stopped). Same container limits as the export (io_uring, open files, pinned memory). Stop: docker stop flare-inkling2.
# Not restarted on boot: this is a test; engine-boot still owns what greenland starts. No --rm, so a crash keeps its log:
# docker logs flare-inkling2, then docker rm flare-inkling2 before starting again.
set -euo pipefail
# TAG=flare-prep:hfi-1204b6d-hfr-d14ddc9-fi-123e5bd-rsp2 selects the image with the row-shard prefill patch (install.sh);
# a core must be served by the image that exported it.
TAG=${TAG:-flare-prep:hfi-1204b6d-hfr-d14ddc9-fi-123e5bd}
# CORE is the newest export (ls /data/flare/cores/models/Inkling-2-Small-NVFP4); it must be signed by the development key in
# /data/flare/config (mounted below, writable: first use records trust.toml there), so exports made before that mount
# existed cannot be served.
CORE=/root/.cache/flare/cores/models/Inkling-2-Small-NVFP4/${CORE_ENTRY:?set CORE_ENTRY, e.g. gb202-tp4-YYYYMMDDHHMM}
[ -d "/data/flare/cores/models/Inkling-2-Small-NVFP4/$(basename "$CORE")" ] || { echo "missing core $CORE"; exit 1; }
busy=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | awk '$1>2000' | wc -l)
[ "$busy" = 0 ] || { echo "GPUs in use ($busy cards > 2 GB): stop the engine first"; exit 1; }
# First use of the local development key: flare refuses an unattended start until the key is trusted once ("unattended
# first use requires --dangerously-approve-key FINGERPRINT --dangerously-accept-publisher NAMESPACE", trust.rs). Our own
# key, so: APPROVE_KEY=<fingerprint from the first refusal> once; trust.toml in /data/flare/config remembers it after that.
trust=(); [ -z "${APPROVE_KEY:-}" ] || trust=(--dangerously-approve-key "$APPROVE_KEY" --dangerously-accept-publisher local-development)
exec docker run -d --name flare-inkling2 --gpus all --ipc=host --network host \
  --ulimit memlock=-1 --ulimit stack=67108864 --ulimit nofile=65536:65536 --security-opt seccomp=unconfined \
  -v /data/flare/cores:/root/.cache/flare/cores -v /data/flare/kernels:/root/.cache/flare/kernels \
  -v /data/flare/hf:/root/.cache/huggingface -v /data/flare/config:/root/.config/flare \
  "$TAG" flare run "$CORE" --gpus 0,1,2,3 --host 127.0.0.1 --port 30001 --no-advertise "${trust[@]}" "$@"
