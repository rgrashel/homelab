#!/bin/bash
# Stops GLM-5.3-Flash on greenland (container lil-glm53-tp2) and its log follower.
H=$(cd "$(dirname "$0")" && pwd); . "$H/engine.env"
LOGS=${XDG_STATE_HOME:-$HOME/.local/state}/glm53-greenland/logs
docker stop -t 30 "$NAME" >/dev/null 2>&1; docker rm "$NAME" >/dev/null 2>&1
systemctl --user stop glm53-greenland-log 2>/dev/null
echo "STOP $(date -u +%FT%TZ)" >> "$LOGS/serve.log"; echo stopped
