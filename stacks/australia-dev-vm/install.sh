#!/usr/bin/env bash
# Runs ON australia (apply.sh): the australia-dev VM's size (the loop, the australia-dev leads, their runner services).
# The VM itself was made by hand in 2026-09 (~/devvm, cloud image import); only its size is managed here.
# Rick 2026-11-27 (#leads): 16 -> 24 vCPU ("Let's do it.") after 7 days of australia at 9.7 of 64 cores busy on average
# (p95 43) while australia-dev waited for CPU ~half the time at load 23-27.
# Writes the persistent definition only. A vCPU or memory change takes effect at the VM's next start; apply never
# restarts it (that takes the loop and leads down): the restart is a separate, announced step.
set -euo pipefail
NAME=australia-dev; VCPUS=24; MEM_GIB=48
v="sudo virsh -c qemu:///system"
cfg_max=$($v vcpucount $NAME --maximum --config); cfg_cur=$($v vcpucount $NAME --current --config)
if [ "$cfg_max" != "$VCPUS" ] || [ "$cfg_cur" != "$VCPUS" ]; then
  [ "$cfg_max" -lt "$VCPUS" ] && $v setvcpus $NAME $VCPUS --config --maximum
  $v setvcpus $NAME $VCPUS --config
  [ "$cfg_max" -gt "$VCPUS" ] && $v setvcpus $NAME $VCPUS --config --maximum
fi
mem_kib=$((MEM_GIB * 1024 * 1024))
if [ "$($v dumpxml $NAME --inactive | sed -n "s|.*<memory unit='KiB'>\([0-9]*\)</memory>.*|\1|p")" != "$mem_kib" ]; then
  $v setmaxmem $NAME ${mem_kib}K --config; $v setmem $NAME ${mem_kib}K --config
fi
live=$($v vcpucount $NAME --current --live 2>/dev/null || echo off)
echo "australia-dev: config $VCPUS vCPU / ${MEM_GIB} GiB; running now with $live vCPU$([ "$live" != "$VCPUS" ] && echo ' (RESTART PENDING: takes effect at the next VM start)')"
