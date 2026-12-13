#!/bin/bash
# ram-guard.sh: while container ds41-r39 runs, sample MemAvailable every second; log the minimum; stop the container
# if it drops below LIMIT GiB (prototype safety on a 246 GiB host with ~189 GiB of pinned Engram tables).
LIMIT_KB=$(( ${LIMIT:-4} * 1048576 )); LOG=${LOGS:-${XDG_STATE_HOME:-$HOME/.local/state}/ds41-engine/logs}/ram-guard.log; mkdir -p "$(dirname "$LOG")"; min=999999999
echo "$(date -u +%FT%TZ) start limit=${LIMIT:-4}GiB" >> $LOG
sleep 5
while docker ps --format "{{.Names}}" | grep -qx ds41-r39; do
  a=$(awk "/MemAvailable/{print \$2}" /proc/meminfo)
  if [ "$a" -lt "$min" ]; then min=$a; echo "$(date -u +%T)Z new min avail $((a/1048576)) GiB swap used $(( $(awk "/SwapTotal/{t=\$2}/SwapFree/{f=\$2}END{print t-f}" /proc/meminfo)/1024 )) MiB" >> $LOG; fi
  if [ "$a" -lt "$LIMIT_KB" ]; then echo "$(date -u +%T)Z STOPPING ds41-r39: avail $((a/1048576)) GiB < limit" >> $LOG; docker stop -t 10 ds41-r39; break; fi
  sleep 1
done
echo "$(date -u +%FT%TZ) end; min avail $((min/1048576)) GiB" >> $LOG
