#!/bin/bash
# Start Flare (flare-ds41) on australia's 4 Max-Q, TP4, with the Local Inference Lab DeepSeek-V4.1-Flash-1214 core
# (env MODEL_DIR). Flags: the package README's TP4 "RAM Engram" recipe (verified by the publisher on stock flare v0.7.4),
# plus our name deepseek-v4.1-flash and bearer "local" (what LiteLLM already sends), on 127.0.0.1:30000 like ds41-r39,
# so engine-proxy (tailnet) and sglang-devvm keep working unchanged.
# No internet: the engine sits alone on the --internal network flare-internal (no route out); the port sidecar
# flare-ds41-port (alpine/socat, pinned) is on that network and the default bridge and forwards 127.0.0.1:30000 to it.
# Signing key: Local Inference Lab's (fingerprint below, from the package's publisher.json at @9248bf3; identity can't
# be checked online without egress). Rick 2026-12-21: "Yes, go ahead and switch australia to Flare".
# --bypass-performance-check (2026-12-21 12:53Z): flare refuses TP4 on australia's host settings: driver params
# EnablePCIERelaxedOrderingMode=0 / EnableResizableBar=0, RegistryDwords without ForceP2P=0x11, RMForceP2PType=1,
# RMPcieP2PType=1|2, GrdmaPciTopoCheckOverride=1, and IOMMU translating DMA (DMA-FQ, expected pt/off). Changing them needs a
# driver reload / boot change: a separate yes from Rick. Until then serve with the check bypassed.
# start: ./start.sh   stop: ./stop.sh (docker stop -t 60, never kill)   log: ~/.local/state/flare-engine/logs/latest.log
set -euo pipefail
H=$(cd "$(dirname "$(readlink -f "$0")")" && pwd); [ -f "$H/.env" ] && . "$H/.env"
: "${MODEL_DIR:?}"
S=${XDG_STATE_HOME:-$HOME/.local/state}/flare-engine; LOGS=$S/logs; mkdir -p "$LOGS" "$S/home"
IMG=homelab/flare:0.7.4-nvidia
SOCAT=alpine/socat@sha256:466c8a0383e16463fabdb7df01008292fb78d07da60224a46cb5d3142ce122ed
KEY=937c0143f6856d3ee8ad164f62e3d804bd825d7a8750d0accb9a5849f703a8c1
for c in ds41-r39 ds41-r21 dsv41-flash-exl3 flare-ds41; do
  docker ps --format "{{.Names}}" | grep -qx $c && { echo "$c still running: stop it first"; exit 1; }
done
used=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | sort -n | tail -1)
[ "$used" -gt 4000 ] && { echo "a GPU still has ${used} MiB in use"; exit 1; }
# RAM Engram pins 188.8 GiB of tables; prefix cache 64G on top; the VMs keep theirs.
sync; sudo -n /usr/sbin/sysctl -q vm.drop_caches=1 || true
avail=$(awk "/MemAvailable/ {print int(\$2/1048576)}" /proc/meminfo)
[ "$avail" -lt 300 ] && { echo "only ${avail} GiB host RAM available, need 300"; exit 1; }
docker network inspect flare-internal >/dev/null 2>&1 || docker network create --internal flare-internal >/dev/null
printf local > "$S/api-key"; chmod 600 "$S/api-key"
docker rm flare-ds41 flare-ds41-port >/dev/null 2>&1 || true
docker run -d --name flare-ds41 --network flare-internal \
  --gpus '"device=0,1,2,3"' --ulimit memlock=-1:-1 -e CUDA_DEVICE_MAX_CONNECTIONS=32 \
  -v "$S/home:/home/flare" -v "$MODEL_DIR:/model:ro" -v "$S/api-key:/run/flare-api-key:ro" \
  $IMG run /model/model.safetensors --tensor-parallel 4 --gpus 0,1,2,3 \
  --publisher-keys /model/publisher.json --dangerously-approve-key $KEY --dangerously-accept-publisher local-inference-lab \
  --max-concurrency 64 --mtp-draft-tokens 7 --mtp-adaptive-verification --mtp-max-verification-token-budget 256 \
  --mtp-adaptive-verification-alpha 1.0 --scheduler-policy balanced \
  --embedding-table-storage ram --prefix-cache-memory 64G --kv-cache-limit memory \
  --served-model-name deepseek-v4.1-flash --api-key-file /run/flare-api-key --host 0.0.0.0 --port 8000 \
  --bypass-performance-check >/dev/null
docker create --name flare-ds41-port -p 127.0.0.1:30000:8000 $SOCAT TCP-LISTEN:8000,fork,reuseaddr TCP:flare-ds41:8000 >/dev/null
docker network connect flare-internal flare-ds41-port && docker start flare-ds41-port >/dev/null
L=$LOGS/flare-ds41-$(date -u +%Y%m%dT%H%M%SZ).log; ln -sf "$L" "$LOGS/latest.log"
nohup docker logs -f flare-ds41 > "$L" 2>&1 &
echo "started flare-ds41 $(date -u +%FT%TZ) avail=${avail}GiB log $L"
