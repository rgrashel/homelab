#!/usr/bin/env bash
# Runs ON greenland as rick, by hand (not from install.sh): exports Inkling 2 Small for Flare with ignition (TP4, all 4 GPUs).
# Needs the GPUs free: DeepSeek ds41-r39 must be stopped first (Rick's yes 2026-12-12 ~03:3xZ).
# Checkpoint: local-inference-lab/Inkling-2-Small-NVFP4-CSF @614db89 (copied from the transfer drive, sha256 verified), scales expanded,
# mounted read-only at the path the inkling2 recipe expects (/data/models/Inkling-2-Small-NVFP4).
# Recipe defaults (the qualified 4x RTX PRO 6000 setup): concurrency 8, chunk 4096, FP8 KV, 7 DSpark drafts,
# native expert scales. The inkling2 recipe reads only plain weight_scale tensors (KeyError ...experts.0.up_proj.weight_scale
# on the CSF checkpoint, 03:5xZ, with or without --expert-scale-compression csf), so CKPT is the CSF checkpoint with its
# scales expanded by expand-csf-scales.py (hard links + 48 model-scales shards, 36.69 GB). The cache entry (~327 GiB) lands in /data/flare/cores; the log is ~/flare-export.log.
# seccomp=unconfined: Docker's default profile blocks io_uring, which the b12x checkpoint loader needs ("io_uring bounce
# initialization failed: Operation not permitted", 2026-12-12 03:50Z).
# nofile 65536: the final TP core write needs ~1060 open files and the container default is 1024 ("TP core export needs
# approximately 1060 open file descriptors ... soft limit of 1024", try 6, 2026-12-12 05:12Z).
# /data/flare/config is the container's ~/.config/flare: ignition writes development-signing-key.pem and
# development-publisher.json there on first export and flare run must find the same profile, so it has to outlive the
# container (try 7's core, 05:31Z, could not be served: "core signer is not a configured publisher").
set -euo pipefail
# TAG=flare-prep:hfi-1204b6d-hfr-d14ddc9-fi-123e5bd-rsp2 selects the image with the row-shard prefill patch (install.sh);
# a core must be served by the image that exported it.
TAG=${TAG:-flare-prep:hfi-1204b6d-hfr-d14ddc9-fi-123e5bd}
CKPT=/data/models/Inkling-2-Small-NVFP4-614db89-expanded
[ -f "$CKPT/model.safetensors.index.json" ] || { echo "missing $CKPT"; exit 1; }
busy=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | awk '$1>2000' | wc -l)
[ "$busy" = 0 ] || { echo "GPUs in use ($busy cards > 2 GB): stop the engine first"; exit 1; }
sudo install -d -o rick -g rick /data/flare /data/flare/cores /data/flare/kernels /data/flare/hf
sudo install -d -m 700 -o root -g root /data/flare/config
exec docker run --rm --name flare-export --gpus all --ipc=host --ulimit memlock=-1 --ulimit stack=67108864 --ulimit nofile=65536:65536 \
  --security-opt seccomp=unconfined \
  -v "$CKPT":/data/models/Inkling-2-Small-NVFP4:ro \
  -v /data/flare/cores:/root/.cache/flare/cores -v /data/flare/kernels:/root/.cache/flare/kernels \
  -v /data/flare/hf:/root/.cache/huggingface -v /data/flare/config:/root/.config/flare \
  "$TAG" ignition export inkling-2-small-nvfp4 --gpus 0,1,2,3 --verbose "$@"
