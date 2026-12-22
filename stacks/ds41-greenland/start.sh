#!/bin/bash
# greenland's DeepSeek engine, run by lab-lead (homelab stack ds41-greenland, 2026-12-15): diffbot's DeepSeek-V4.1-Flash-1214
# EXL3 3bpw pack @f39eeeb (recipe: engine.env RECIPE, since 2026-12-18 the 12-17 host-RAM KV tier revision 661b775), vLLM TP2 on the 2 RTX PRO 6000 Workstation cards (400 W, stack gpu-power), the pack's recipe as
# shipped (serve/serve-greenland.sh, see install.sh) with: CPU host experts on (9985WX, AVX-512 VNNI/VBMI2; serve.sh falls
# back to GPU-only if cpuexp/check_host.sh fails), effort max by default as before on greenland, bearer "local".
# Serves 127.0.0.1:30000 (model deepseek-v4.1-flash); engine-proxy puts it on 100.105.211.44:30000 for LiteLLM
# (deepseek-v4.1-flash-greenland, deepseek-v4.1-flash-messages). Plus the DIMM-temperature guard (guard.sh).
# stop: ./stop.sh   log: ~/.local/state/ds41-greenland/logs/serve.log
set -u
H=$(cd "$(dirname "$0")" && pwd)
. "$H/engine.env"
R=$RECIPE
LOGS=${XDG_STATE_HOME:-$HOME/.local/state}/ds41-greenland/logs; mkdir -p "$LOGS"
export PACK MODELS_DIR MAX_MODEL_LEN
export PORT=${PORT:-30000} CPU_EXPERTS=${CPU_EXPERTS:-1} CACHE_DIR=${CACHE_DIR:-$HOME/llm/cache-1214}
export EXTRA_ARGS=${EXTRA_ARGS:-'--default-chat-template-kwargs {"thinking":true,"reasoning_effort":"max"}'}
export API_KEY=local
mkdir -p "$CACHE_DIR"
for c in ds41-r39 dsv41-flash-exl3; do
  docker ps --format '{{.Names}}' | grep -qx "$c" && { echo "$c is running: stop it first"; exit 1; }
done
used=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | sort -n | tail -1)
[ "$used" -gt 4000 ] && { echo "a GPU still has ${used} MiB in use"; exit 1; }
[ -f "$R/serve/serve-greenland.sh" ] || { echo "recipe not installed: ./apply.sh ds41-greenland greenland"; exit 1; }
sync; sudo -n /usr/sbin/sysctl -q vm.drop_caches=1 2>/dev/null || true
avail=$(awk '/MemAvailable/ {print int($2/1048576)}' /proc/meminfo)
[ "$avail" -lt 300 ] && { echo "only ${avail} GiB host RAM available, need 300 (the recipe's container cap)"; exit 1; }
echo "START $(date -u +%FT%TZ) port=$PORT avail=${avail}GiB cpu_experts=$CPU_EXPERTS" >> "$LOGS/serve.log"
systemctl --user reset-failed ds41-greenland ds41-greenland-guard 2>/dev/null
systemd-run --user --unit=ds41-greenland --collect -p WorkingDirectory=$R \
  -E PACK -E MODELS_DIR -E MAX_MODEL_LEN -E PORT -E API_KEY -E CPU_EXPERTS -E CACHE_DIR -E EXTRA_ARGS \
  bash -c "bash serve/serve-greenland.sh >> $LOGS/serve.log 2>&1" || exit 1
systemd-run --user --unit=ds41-greenland-guard --collect -E LOGS="$LOGS" bash "$H/guard.sh" >/dev/null
echo "started units ds41-greenland and ds41-greenland-guard; log $LOGS/serve.log"
