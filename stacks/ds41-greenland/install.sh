#!/usr/bin/env bash
# Runs ON greenland (apply.sh), as lab-lead. Stack ds41-greenland: diffbot's DeepSeek-V4.1-Flash-1214 EXL3 3bpw pack @f39eeeb
# on greenland's 2 RTX PRO 6000 Workstation cards (Rick 2026-12-15: "This should go on greenland" ... "When it finishes,
# install it and bring it up"). Never starts or restarts the engine (start.sh / stop.sh do).
#  1. Recipe: lab-lead's copy at $RECIPE (engine.env; the engine writes kernel caches into it): diffbot's recipe/ at RECIPE_REV
#     fetched by fetch-recipe.py (2026-12-18, Rick: "Definitely want this recipe"), or the pack's own recipe/ if RECIPE_REV is empty,
#     plus serve/serve-greenland.sh = the pack's serve.sh with ONE change, the same one australia used (stack ds41-australia):
#     bridge networking with the API on 127.0.0.1:$PORT only (engine-proxy puts it on the tailnet) and HF_HUB_OFFLINE=1.
#  2. Kernels (kernels/build.sh, ~6 min, in the image; skipped when the recipe ships them prebuilt) and the CPU host-expert runtime (cpuexp/build.sh), built on this host.
#  3. Boot unit ds41-greenland-boot enabled; stack ds41-engine's ds41-engine-boot (4 cards, Moet r39) disabled here.
# Image: dsv41-flash-1017-exl3-3bpw-sm120 (id 069d2508, 2026-11-09), already on greenland. The pack's docker/build.sh and every
# baked patch are byte-identical to the 2205 recipe that image was built from (checked 2026-12-15), so no rebuild.
set -euo pipefail
cd "$(dirname "$0")"
[ "${HOMELAB_HOST:?}" = greenland ] || { echo "ds41-greenland: greenland only"; exit 1; }
[ "$(id -un)" = lab-lead ] || { echo "ds41-greenland: apply as lab-lead"; exit 1; }
. ./engine.env
[ -f "$PACK/recipe/serve/serve.sh" ] || { echo "ds41-greenland: pack not downloaded yet ($PACK)"; exit 1; }
R=$RECIPE
if [ ! -f "$R/serve/serve.sh" ]; then
  mkdir -p "$(dirname "$R")"
  if [ -n "${RECIPE_REV:-}" ]; then python3 -I ./fetch-recipe.py "$RECIPE_REV" "$R" || exit 1
  else cp -a "$PACK/recipe" "$R"; echo "ds41-greenland: recipe copied to $R"; fi
fi
S=$R/serve/serve-greenland.sh
sed -e 's|--network host --ipc host --shm-size 32g|-p 127.0.0.1:$PORT:$PORT --ipc host --shm-size 32g -e HF_HUB_OFFLINE=1|' \
    -e '1a # serve-greenland.sh: made by homelab stack ds41-greenland install.sh from the pack'"'"'s serve.sh; ONE change: bridge networking with\n# the API on 127.0.0.1:$PORT only (instead of --network host) and HF_HUB_OFFLINE=1.' "$R/serve/serve.sh" > "$S.new"
[ "$(diff "$R/serve/serve.sh" "$S.new" | grep -c '^>')" = 3 ] || { echo "ds41-greenland: serve.sh did not change as expected"; rm -f "$S.new"; exit 1; }
mv "$S.new" "$S"
docker image inspect dsv41-flash-1017-exl3-3bpw-sm120 >/dev/null || { echo "ds41-greenland: image missing"; exit 1; }
LOG=$HOME/.local/state/ds41-greenland/logs; mkdir -p "$LOG"
# The 12-17 recipes ship their GPU kernels prebuilt (recipe/kernels/README.md): build only for the older f39eeeb recipe.
missing=0; [ -f "$R/kernels/build/n114decode_ahead18/n114decode_ahead18.so" ] || for k in xmoe xmoe_bulk xmoe_do xmoe_do_i8 fp8ar_ext rowtopk sparse_mla_epilogue mxfp8_pingpong; do [ -d "$R/kernels/build/$k" ] || missing=1; done
if [ $missing = 1 ]; then
  echo "ds41-greenland: building kernels (log $LOG/kernels-build.log)"
  (cd "$R" && bash kernels/build.sh) > "$LOG/kernels-build.log" 2>&1 || { tail -20 "$LOG/kernels-build.log"; exit 1; }
fi
if [ ! -f "$R/cpuexp/build/libcpuexp_rt.so" ]; then
  echo "ds41-greenland: building the CPU runtime (log $LOG/cpuexp-build.log)"
  (cd "$R" && bash cpuexp/build.sh) > "$LOG/cpuexp-build.log" 2>&1 || { tail -20 "$LOG/cpuexp-build.log"; exit 1; }
fi
mkdir -p ~/.config/systemd/user
install -m 644 ds41-greenland-boot.service ~/.config/systemd/user/ds41-greenland-boot.service
systemctl --user daemon-reload
systemctl --user disable ds41-engine-boot.service 2>/dev/null || true
systemctl --user enable ds41-greenland-boot.service
[ "$(loginctl show-user "$USER" -p Linger --value)" = yes ] || echo "ds41-greenland: WARNING linger is off, user units will not start at boot"
echo "ds41-greenland: kernels $(ls "$R/kernels/build" | tr '\n' ' '); boot unit $(systemctl --user is-enabled ds41-greenland-boot.service); engine $(docker inspect -f '{{.State.Status}}' dsv41-flash-exl3 2>/dev/null || echo absent)"
