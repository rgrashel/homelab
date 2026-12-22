#!/bin/bash
# GLM-5.3-Flash on greenland's 2 RTX PRO 6000 Workstation cards (500 W caps, stack gpu-power), LIL's glm53-tp2 preset exactly as
# the configurator prints it for build karmic-kraken-beta-20261020 (Rick's link 2026-12-22), with these changes only:
#  - bridge networking, API on 127.0.0.1:$PORT (not --network host, which would put it on every interface);
#  - HF_HUB_OFFLINE=1 and the HF cache from install.sh mounted read-only (no HF_TOKEN: the model is not gated);
#  - no --restart on-failure (a crash loop would hide the error; restart by hand).
# Runtime cache: the preset's named volume lil-glm53-tp2-runtime. Log: ~/.local/state/glm53-greenland/logs/serve.log
set -u
H=$(cd "$(dirname "$0")" && pwd)
. "$H/engine.env"
LOGS=${XDG_STATE_HOME:-$HOME/.local/state}/glm53-greenland/logs; mkdir -p "$LOGS"
for c in ds41-r39 dsv41-flash-exl3 "$NAME"; do
  docker ps --format '{{.Names}}' | grep -qx "$c" && { echo "$c is running: stop it first"; exit 1; }
done
used=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | sort -n | tail -1)
[ "$used" -gt 4000 ] && { echo "a GPU still has ${used} MiB in use"; exit 1; }
[ -d "$HFHOME/hub" ] || { echo "HF cache not built: ./apply.sh glm53-greenland greenland"; exit 1; }
docker rm "$NAME" >/dev/null 2>&1
echo "START $(date -u +%FT%TZ) image=${IMAGE##*@} port=$PORT" >> "$LOGS/serve.log"
docker run -d --name "$NAME" --init --gpus '"device=0,1"' -p 127.0.0.1:$PORT:8000 --ipc host --shm-size 32g \
  --ulimit memlock=-1 --ulimit stack=67108864:67108864 \
  -v "$HFHOME":/root/.cache/huggingface:ro -v lil-glm53-tp2-runtime:/cache --stop-timeout 30 -e HF_HUB_OFFLINE=1 \
  --entrypoint /usr/local/bin/lil-serve "$IMAGE" \
  --profile glm53-flash --hardware rtx-pro-6000-pcie --preset glm53-tp2 -- \
  --cache-mode lmcache --no-cache-l2-enabled --cache-object-tokens 4096 >/dev/null || exit 1
systemd-run --user --unit=glm53-greenland-log --collect bash -c "docker logs -f $NAME >> $LOGS/serve.log 2>&1" >/dev/null
echo "started $NAME; log $LOGS/serve.log; API http://127.0.0.1:$PORT (model GLM-5.3-Flash)"
