#!/usr/bin/env bash
# Run as ground-control (no sudo): ssh ground-control@australia-dev bash -s < repath-starters.sh
# The tree starters shirelto/<repo>/bin/start-run.sh were last written by a launch under rick, so they
# still export rick's run root and settings anchor; the watchers' redirect repair rewrites only STARTER=.
# No launch can start until these two lines point at ground-control's run root (ground-control-lead,
# #leads 2026-12-13 18:36Z). The loop-side fix (repair all three lines) is ground-control-lead's brief.
set -euo pipefail
[ "$(id -un)" = ground-control ] || { echo "run as ground-control" >&2; exit 1; }
OLD=/home/rick/gc-run/scratchpad
NEW=$HOME/gc-run/scratchpad
for f in "$NEW"/shirelto/*/bin/start-run.sh; do
  if grep -qE "^export (GC_RUN_ROOT|GC_START_ANCHOR)=$OLD" "$f"; then
    sed -i -E "s#^export (GC_RUN_ROOT|GC_START_ANCHOR)=$OLD#export \1=$NEW#" "$f"
    echo "repathed: $f"
  else
    echo "already fine: $f"
  fi
  grep -nE '^(export GC_RUN_ROOT|export GC_START_ANCHOR|STARTER)=' "$f"
  bash -n "$f"
done
