#!/usr/bin/env bash
# Runs ON the host from install.sh: the hub's fans follow the GPUs, in speed and in color (Rick 2026-11-15: GPU heat means
# the box is doing work). Thresholds from greenland's last 3 days (Prometheus): idle 38/45 C, working 70/78 C, peak 86/90 C,
# slowdown ~92 C.
# - Speed profile "GPU": sensor 11 ("Multi GPUs" = the hottest of config.json's nvidiaGpuIndex, all 4 cards since 2026-11-21);
#   duty by temperature, POINTS.
# - Lighting (until 2026-11-21; now power-lights.py, by power draw) "gpu-temperature": blue <= 50 C, purple 70 C, red >= 85 C. It reads
#   config.json's defaultNvidiaGPU: 0 since 2026-11-21 = bus 01, slot 3, the hottest of the 4 cards (was 1, which with 4
#   cards is the bottom, coolest card, so the lights stayed purple under load).
# Applied only when these settings change in the repo (hash in $O/.homelab-fans, or in $FANS_MARK when set: australia, where
# lab-lead has no root and drives the hub only through the local API), so edits made in the web UI are kept until then.
set -euo pipefail
cd "$(dirname "$0")"
# FANS_SENSOR: australia's OpenLinkHub 0.9.2 rejects sensor 11; it uses 1 (one GPU, the profile's gpuIndex).
# FANS_GPU_UUID: the card the profile's gpuIndex names (index looked up from the UUID: nvidia-smi numbers cards by PCI
# address, so moving a card renumbers them). 0.9.2 stores gpuIndex but its sensor 1 still reads config.json's
# defaultNvidiaGPU (measured 2026-12-14: profile gpuIndex 1, fans at the duty of card 0's temperature).
# FANS_SHIFT: degrees subtracted from the curve's temperatures, for a host whose sensor reads a cooler card than the hot one.
A=http://127.0.0.1:27003/api; P=GPU; O=/opt/OpenLinkHub; SENSOR=${FANS_SENSOR:-11}; GI=0
if [ -n "${FANS_GPU_UUID:-}" ]; then
  GI=$(nvidia-smi --query-gpu=index,uuid --format=csv,noheader | awk -F', ' -v u="$FANS_GPU_UUID" '$2==u{print $1}')
  [ -n "$GI" ] || { echo "fans: no GPU with UUID $FANS_GPU_UUID"; exit 1; }
fi
prof() { curl -fs $A/temperatures/ | python3 -c "import json,sys; d=json.load(sys.stdin)['data'].get('$P'); print('%s %s' % (d['sensor'], d.get('gpuIndex', 0)) if d else 'none')"; }
POINTS='[{"x":0,"y":30},{"x":50,"y":30},{"x":65,"y":45},{"x":75,"y":65},{"x":82,"y":85},{"x":85,"y":100},{"x":100,"y":100}]'
COLOR='"speed":4,"rgbMinTemp":50,"rgbMaxTemp":85,
 "startColor":{"red":0,"green":80,"blue":255,"brightness":1,"temperature":50},
 "middleColor":{"red":160,"green":0,"blue":255,"brightness":1,"temperature":70},
 "endColor":{"red":255,"green":0,"blue":0,"brightness":1,"temperature":85}'
SHIFT=${FANS_SHIFT:-0}
POINTS=$(python3 -c "import json,sys; print(json.dumps([dict(p, x=max(0, p['x']-$SHIFT) if 0 < p['x'] < 100 else p['x']) for p in json.loads(sys.argv[1])], separators=(',',':')))" "$POINTS")
want=$( { cat "$0"; echo "$POINTS ${FANS_GPU_UUID:-}"; } | sha256sum | cut -c1-16)
MARK=${FANS_MARK:-$O/.homelab-fans}; S=sudo; [ -n "${FANS_MARK:-}" ] && S=
have=$(prof 2>/dev/null || echo unknown)
[ "$($S cat "$MARK" 2>/dev/null)" = "$want" ] && { [ "$SENSOR" = 11 ] || [ "$have" = "$SENSOR $GI" ]; } && { echo "fans: settings already applied"; exit 0; }
ok() { echo "$1" | grep -q '"status":1' || { echo "fans: $2 FAILED: $1"; exit 1; }; }
# After a restart OpenLinkHub answers before it has found the hub again (2026-11-21: StopIteration): wait up to 30 s.
for i in $(seq 1 30); do
  hub=$(curl -fs $A/devices/ | python3 -c 'import json,sys; print(next(s for s,d in json.load(sys.stdin)["devices"].items() if d["Product"]=="iCUE LINK System Hub"))' 2>/dev/null) && break; sleep 1
done
[ -n "${hub:-}" ] || { echo "fans: the iCUE LINK hub did not appear within 30 s"; exit 1; }
chans=$(curl -fs $A/devices/ | python3 -c "import json,sys; d=json.load(sys.stdin)['devices']['$hub']['GetDevice']['devices']; print(','.join(c for c,f in d.items() if f.get('HasSpeed')))")
have=$(prof)
if [ "$have" != none ] && [ "$SENSOR" != 11 ] && [ "$have" != "$SENSOR $GI" ]; then
  # Wrong sensor or card: the profile is re-created (sensor and gpuIndex are set only at creation); the fans run the
  # built-in "Normal" curve for the moment in between.
  ok "$(curl -fs -X POST $A/speed -d "{\"deviceId\":\"$hub\",\"channelId\":-1,\"profile\":\"Normal\"}")" "fans on Normal"
  ok "$(curl -fs -X DELETE $A/temperatures/delete -d "{\"profile\":\"$P\"}")" "delete profile $P ($have)"; have=none
fi
if [ "$have" = none ]; then
  ok "$(curl -fs -X POST $A/temperatures/new -d "{\"profile\":\"$P\",\"sensor\":$SENSOR,\"static\":false,\"zeroRpm\":false,\"linear\":false,\"gpuIndex\":$GI}")" "create profile $P (sensor $SENSOR, GPU $GI)"
fi
ok "$(curl -fs -X PUT $A/temperatures/updateGraph -d "{\"profile\":\"$P\",\"updateType\":1,\"points\":$POINTS}")" "fan curve"
ok "$(curl -fs -X POST $A/speed -d "{\"deviceId\":\"$hub\",\"channelId\":-1,\"profile\":\"$P\"}")" "fans on $P"
ok "$(curl -fs -X PUT $A/color/change -d "{\"deviceId\":\"$hub\",\"profile\":\"gpu-temperature\",$COLOR}")" "gpu-temperature colors"
# Since 2026-11-21 the channels show "static", whose colour power-lights.py sets from the GPUs' power draw (the
# gpu-temperature profile above stays defined, so switching back is this one word).
ok "$(curl -fs -X POST $A/color -d "{\"deviceId\":\"$hub\",\"channelIds\":[$chans],\"profile\":\"static\"}")" "lighting on channels $chans"
echo "$want" | $S tee "$MARK" >/dev/null
curl -fs $A/devices/ | python3 -c "
import json,sys; d=json.load(sys.stdin)['devices']['$hub']['GetDevice']['devices']
print('fans:', ', '.join(f\"ch{c} {f['profile']}/{f['rgb']} {f['rpm']}rpm\" for c,f in sorted(d.items()) if f.get('HasSpeed')))"
