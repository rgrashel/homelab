#!/bin/bash
# australia's DeepSeek engine, run by lab-lead (homelab stack ds41-australia, 2026-12-14; Rick: "Let's fix this. How can I
# get this so that you can load it."). Same engine as Rick's /home/rick/llm/ds41-start.sh (2026-12-08 version): DeepSeek
# V4.1 Flash 1017, sousekd abliterated EXL3 3bpw @92911bc (built on the diffbot 2205b252 pack), vLLM TP2 on both RTX PRO
# 6000 cards, CPU host experts, DSpark, effort max by default, image dsv41-flash-1017-exl3-3bpw-sm120. The recipe (with its
# kernels/cpuexp builds, which are not in git) is lab-lead's copy at ~/llm/dsv41-recipe-2205, made by install.sh from Rick's
# handoff copy. Differences from Rick's script: paths under lab-lead, the page-cache drop through the one sudo rule
# (sysctl vm.drop_caches=1), and the RAM guard reads the BMC's DIMM temperatures from node-exporter's textfile (no ipmitool).
# Serves http://127.0.0.1:30000 (model deepseek-v4.1-flash, bearer "local"); +alias sglang on agents_stack as before.
# Ready ~7 min after start.  stop: ./stop.sh   log: ~/.local/state/ds41-australia/logs/serve.log
set -u
H=$(cd "$(dirname "$0")" && pwd)
R=$HOME/llm/dsv41-recipe-2205/recipe
LOGS=${XDG_STATE_HOME:-$HOME/.local/state}/ds41-australia/logs; mkdir -p "$LOGS"
export PACK=/srv/vm-images/models/DeepSeek-V4.1-Flash-1017-EXL3-3bpw-abliterated-92911bc
export MODELS_DIR=/srv/vm-images/models      # plain files; mounted read-only at the same path
export PLAN=${PLAN:-plan-1017-agent30-c512.json} PORT=${PORT:-30000} CPU_EXPERTS=${CPU_EXPERTS:-1}
# CPU runtime pools for the 9975WX (4 L3 groups of 8 cores; 7 per group per rank): 249.7 GB/s measured 2026-10-22
export EXL3_CPU_EXPERTS_CPUS=${EXL3_CPU_EXPERTS_CPUS:-"0-6,8-14;16-22,24-30"}
# Default reasoning when a client sends none: thinking on, effort max (Rick 2026-11-23, same as greenland)
export EXTRA_ARGS=${EXTRA_ARGS:-'--default-chat-template-kwargs {"thinking":true,"reasoning_effort":"max"}'}
export API_KEY=local
for c in inkling-mini glm53 sglang dsv41-flash-exl3; do
  docker ps --format '{{.Names}}' | grep -qx "$c" && { echo "$c is running: stop it first"; exit 1; }
done
used=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | sort -n | tail -1)
[ "$used" -gt 4000 ] && { echo "a GPU still has ${used} MiB in use"; exit 1; }
docker image inspect dsv41-flash-1017-exl3-3bpw-sm120 >/dev/null 2>&1 || { echo "image dsv41-flash-1017-exl3-3bpw-sm120 missing"; exit 1; }
for k in xmoe xmoe_do xmoe_do_i8 fp8ar_ext rowtopk; do [ -d $R/kernels/build/$k ] || { echo "kernel $k missing in $R (run install.sh)"; exit 1; }; done
sync; sudo -n /usr/sbin/sysctl -q vm.drop_caches=1
avail=$(awk '/MemAvailable/ {print int($2/1048576)}' /proc/meminfo)
[ "$avail" -lt 270 ] && { echo "only ${avail} GiB host RAM available, need 270"; exit 1; }
echo "START $(date -u +%FT%TZ) plan=$PLAN port=$PORT avail=${avail}GiB p2p_disable=${NCCL_P2P_DISABLE:-0}" >> "$LOGS/serve.log"
systemctl --user reset-failed ds41-australia ds41-australia-guard 2>/dev/null
systemd-run --user --unit=ds41-australia --collect -p WorkingDirectory=$R \
  -E PACK -E MODELS_DIR -E PLAN -E PORT -E API_KEY -E CPU_EXPERTS -E EXL3_CPU_EXPERTS_CPUS -E EXTRA_ARGS ${CONTAINER_MEM:+-E CONTAINER_MEM} ${NCCL_P2P_DISABLE:+-E NCCL_P2P_DISABLE} \
  bash -c "bash serve/serve-australia.sh >> $LOGS/serve.log 2>&1" || exit 1
systemd-run --user --unit=ds41-australia-guard --collect -E LOGS="$LOGS" bash "$H/guard.sh" >/dev/null
systemd-run --user --unit=ds41-australia-alias --collect bash -c 'for i in $(seq 1 60); do docker container inspect dsv41-flash-exl3 >/dev/null 2>&1 && { docker network connect --alias sglang agents_stack dsv41-flash-exl3 2>/dev/null; exit 0; }; sleep 2; done' >/dev/null
echo "started units ds41-australia and ds41-australia-guard; log $LOGS/serve.log"
