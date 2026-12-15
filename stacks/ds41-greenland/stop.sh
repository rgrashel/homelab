#!/bin/bash
# Stops greenland's DeepSeek engine (unit ds41-greenland -> serve script's trap removes the container) and its guard.
LOGS=${XDG_STATE_HOME:-$HOME/.local/state}/ds41-greenland/logs
systemctl --user stop ds41-greenland 2>/dev/null; docker rm -f dsv41-flash-exl3 >/dev/null 2>&1
systemctl --user stop ds41-greenland-guard 2>/dev/null
echo "STOP $(date -u +%FT%TZ)" >> "$LOGS/serve.log"; echo stopped
