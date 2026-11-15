#!/usr/bin/env bash
# Runs ON the host from install.sh: makes sure the hub's fans follow the GPUs. Fan profile "GPU": sensor 11 ("Multi GPUs",
# the hottest of config.json's nvidiaGpuIndex), fan duty by temperature as in POINTS (x = deg C, y = % duty), applied to
# every channel. Only creates or reapplies when something differs, so curves Rick edits in the web UI are kept unless
# FORCE=1. (2026-11-15: greenland's Max-Q GPUs idle ~55 C, run 80-89 C under load, slow down at ~92 C.)
set -euo pipefail
A=http://127.0.0.1:27003/api; P=GPU
POINTS='[{"x":0,"y":30},{"x":50,"y":30},{"x":65,"y":45},{"x":75,"y":65},{"x":82,"y":85},{"x":87,"y":100},{"x":100,"y":100}]'
hub=$(curl -fs $A/devices/ | python3 -c 'import json,sys; print(next(s for s,d in json.load(sys.stdin)["devices"].items() if d["Product"]=="iCUE LINK System Hub"))')
new=0
if ! curl -fs $A/temperatures/ | python3 -c "import json,sys; d=json.load(sys.stdin)['data']; sys.exit(0 if '$P' in d else 1)"; then
  curl -fs -X POST $A/temperatures/new -d "{\"profile\":\"$P\",\"sensor\":11,\"static\":false,\"zeroRpm\":false,\"linear\":false}" >/dev/null
  new=1; echo "fans: created profile $P"
fi
if [ $new = 1 ] || [ "${FORCE:-0}" = 1 ]; then
  r=$(curl -fs -X PUT $A/temperatures/updateGraph -d "{\"profile\":\"$P\",\"updateType\":1,\"points\":$POINTS}")
  echo "$r" | grep -q "\"status\":1" || { echo "fans: curve NOT set: $r"; exit 1; }; echo "fans: curve set"
fi
# Every fan channel on profile GPU (channel -1 = all).
if curl -fs $A/devices/ | python3 -c "
import json,sys; d=json.load(sys.stdin)['devices']['$hub']['GetDevice']['devices']
sys.exit(0 if all(f['profile']=='$P' for f in d.values() if f.get('HasSpeed')) else 1)"; then :; else
  curl -fs -X POST $A/speed -d "{\"deviceId\":\"$hub\",\"channelId\":-1,\"profile\":\"$P\"}" >/dev/null; echo "fans: all channels on $P"
fi
curl -fs $A/devices/ | python3 -c "
import json,sys; d=json.load(sys.stdin)['devices']['$hub']['GetDevice']['devices']
print('fans:', ', '.join(f\"ch{c} {f['profile']} {f['rpm']}rpm\" for c,f in sorted(d.items()) if f.get('HasSpeed')))"
