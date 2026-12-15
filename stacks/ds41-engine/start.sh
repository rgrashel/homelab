#!/bin/bash
# Homelab stack ds41-engine (security initiative step 5, 2026-12-13): moved unchanged in behaviour from greenland's
# hand-made /home/rick/llm/moet-r39 (start.sh, run-dsv41.sh, ram-guard.sh and the two tokenizer overlays, sha256-checked
# against the live files) so the engine runs as the lab-lead user from its checkout. Changes from the original: paths
# (this folder; logs in ~/.local/state/ds41-engine/logs, outside the folder apply.sh replaces), and the page-cache drop
# uses the single sudo rule `sysctl -q vm.drop_caches=1` (stacks/lab-user) instead of `sudo sh -c`.
# start.sh (greenland, 2026-12-08, Rick: "update to the latest"): DeepSeek-V4.1-Flash-1017 STOCK (@08c8657) on vLLM-Moet -r39
# (ghcr.io/kacper-daftcode/vllm-moet:dsv41-r39, same vLLM base df3bd094 as r21), TP4 on the 4 Max-Q cards, through the
# repo launcher run-dsv41.sh at the r39 commit 3952cd1 with SERVED=1 (DSpark k7, block verification = lossless, NVFP4 KV,
# MXFP4 indexer KV, 512K ctx, 8 seqs). Our additions, same as r21: 127.0.0.1:30000, name deepseek-v4.1-flash, bearer
# "local", thinking on at effort max, temperature 1.0 / top_p 1.0, the two image-placeholder overlays (files identical
# in r21 and r39), RAM guard, preflight. Not set: VLLM_MOET_HOST_2M_PTE=vmm (needs driver RmEnableLargePageSizeSysmemDefault=1,
# not set on greenland). FIRST=1 = first start (GPU_MEM_UTIL 0.92, FlashInfer autotune ~22 min into CACHE_DIR).
# start: ./start.sh (as lab-lead)   stop: docker stop -t 60 ds41-r39 (never docker kill)   log: ~/.local/state/ds41-engine/logs/
set -u
H=$(cd "$(dirname "$(readlink -f "$0")")" && pwd); NAME=ds41-r39
LOGS=${XDG_STATE_HOME:-$HOME/.local/state}/ds41-engine/logs; mkdir -p "$LOGS"
SP=/usr/local/lib/python3.12/dist-packages/vllm/tokenizers
# Per-host model and cache (apply.sh copies env/<host>.env to .env): greenland = mrfakename abliterated 1017 @3243710
# (2026-12-08 Rick), australia = stock 1214 @1589eba (2026-12-15 Rick: "Can you put the stock deepseek on it?", after
# greenland's 4 Max-Q moved to australia). 1214's encoding renders byte-identical prompts to the 1017 overlay (32 cases,
# 2026-12-14), so the same overlays serve it.
[ -f "$H/.env" ] && . "$H/.env"
export MODEL_DIR=${MODEL_DIR:-/data/models/DeepSeek-V4.1-Flash-1017-abliterated-3243710}
CACHE_DIR=${CACHE_DIR:-/data/cache/r39}; mkdir -p "$CACHE_DIR"
export IMAGE=ghcr.io/kacper-daftcode/vllm-moet:dsv41-r39 NAME PORT=30000 BIND=127.0.0.1: SERVED_NAME=deepseek-v4.1-flash
export CACHE_DIR SERVED=1 INDEXER_TP_SHARD_MIN_ROWS=2048 P2P_AR_TWOSHOT_W2=0
export KV_OFFLOAD_GIB=${KV_OFFLOAD_GIB:-0}
if [ "${FIRST:-0}" = 1 ]; then export GPU_MEM_UTIL=0.92; else export GPU_MEM_UTIL=0.94; fi
export EXTRA_DOCKER_ARGS="-e VLLM_API_KEY=local -e HF_HUB_OFFLINE=1 -e OMP_NUM_THREADS=1 -v $H/overlays/deepseek_v41-r21.py:$SP/deepseek_v41.py:ro -v $H/overlays/encoding-1017-vllm.py:$SP/deepseek_v41_encoding.py:ro"
export EXTRA_ARGS="--override-generation-config {\"temperature\":1.0,\"top_p\":1.0} --default-chat-template-kwargs {\"thinking\":true,\"reasoning_effort\":\"max\"} --enable-prefix-caching --enable-force-include-usage --enable-request-id-headers"
docker image inspect $IMAGE >/dev/null 2>&1 || { echo "image missing"; exit 1; }
for c in ds41-r21 dsv41-flash-exl3; do docker ps --format "{{.Names}}" | grep -qx $c && { echo "$c still running: stop it first"; exit 1; }; done
used=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | sort -n | tail -1)
[ "$used" -gt 4000 ] && { echo "a GPU still has ${used} MiB in use"; exit 1; }
sync; sudo -n /usr/sbin/sysctl -q vm.drop_caches=1
avail=$(awk "/MemAvailable/ {print int(\$2/1048576)}" /proc/meminfo)
[ "$avail" -lt 225 ] && { echo "only ${avail} GiB host RAM available, need 225"; exit 1; }
cd $H && ./run-dsv41.sh || exit 1
L=$LOGS/$NAME-$(date -u +%Y%m%dT%H%M%SZ).log; ln -sf $L $LOGS/latest.log
nohup docker logs -f $NAME > $L 2>&1 &
echo "started $NAME $(date -u +%FT%TZ) avail=${avail}GiB first=${FIRST:-0} log $L"
systemctl --user reset-failed ds41-r39-ramguard 2>/dev/null
systemctl --user is-active -q ds41-r39-ramguard || systemd-run --user --unit ds41-r39-ramguard -q -E LOGS="$LOGS" bash $H/ram-guard.sh
