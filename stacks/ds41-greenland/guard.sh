#!/bin/bash
# While the engine (unit ds41-greenland) runs, reads the DIMM temperatures every 5 s and stops it if any stick reaches LIMIT
# (85 C): the pack pins >100 GiB of experts + Engram tables in host RAM (2026-10-21 crash at 109 C, before the RAM coolers).
# Source: node-exporter's textfile bmc.prom (root's BMC collector writes it about once a minute), so no ipmitool/root here.
# A file older than 5 min is logged as a warning (the guard is blind then); it does not stop the engine.
set -u
LIMIT=${LIMIT:-85}; F=/var/lib/node_exporter/textfile/bmc.prom; LOG=${LOGS:?}/guard.log
echo "$(date -u +%FT%TZ) start limit=${LIMIT}C source=$F" >> "$LOG"
declare -A peak; reason="server stopped"; warned=0
sleep 10
while systemctl --user is-active -q ds41-greenland; do
  age=$(( $(date +%s) - $(stat -c %Y "$F" 2>/dev/null || echo 0) ))
  if [ "$age" -gt 300 ]; then [ $warned = 1 ] || echo "$(date -u +%T)Z WARNING $F is ${age}s old: guard blind" >> "$LOG"; warned=1; else warned=0; fi
  while read -r s v; do
    [ -z "$v" ] && continue
    [ "${peak[$s]:-0}" -lt "$v" ] && peak[$s]=$v
    if [ "$v" -ge "$LIMIT" ]; then
      reason="STOPPED: $s reached $v C at $(date -u +%T)Z"
      systemctl --user stop ds41-greenland; docker rm -f dsv41-flash-exl3 >/dev/null 2>&1
      echo "GUARD $reason" >> "$LOGS/serve.log"; break 2
    fi
  done < <(sed -nE 's/^bmc_temperature_celsius\{sensor="(DIMM[A-Z0-9]+)_Temp"\} ([0-9]+).*/\1 \2/p' "$F" 2>/dev/null)
  sleep 5
done
{ echo "$(date -u +%FT%TZ) end $reason"; for s in $(printf '%s\n' "${!peak[@]}" | sort); do echo "peak $s ${peak[$s]} C"; done; } >> "$LOG"
