#!/usr/bin/env bash
# Runs ON the host (apply.sh): installs and enables the user unit dsv41-boot, which starts the DeepSeek engine at boot.
# Enable only: never starts the engine now (an engine may already be running; the start script would refuse anyway).
set -euo pipefail
cd "$(dirname "$0")"
case ${HOMELAB_HOST:?} in
  australia)   # 2026-12-12: australia serves Inkling 2 Mini (stack inkling-mini, restarts by itself); DeepSeek is on greenland.
    # To bring DeepSeek back at boot: restore "start=/home/rick/llm/ds41-start.sh" here and stop inkling-mini.
    systemctl --user disable dsv41-boot.service 2>/dev/null || true
    echo "engine-boot: australia runs inkling-mini; dsv41-boot disabled ($(systemctl --user is-enabled dsv41-boot.service 2>&1))"; exit 0 ;;
  greenland) start=/home/rick/llm/moet-r39/start.sh ;;   # vLLM-Moet ds41-r39 TP4 (abliterated) since 2026-12-08; was moet-r21 until 2026-12-12 (r21 = old engine, rollback only)
  *) echo "engine-boot: no engine on $HOMELAB_HOST"; exit 1 ;;
esac
[ -x "$start" ] || { echo "engine-boot: $start missing"; exit 1; }
mkdir -p ~/.config/systemd/user
echo "ENGINE_START=$start" > ~/.config/dsv41-boot.env
install -m 644 dsv41-boot.service ~/.config/systemd/user/dsv41-boot.service
systemctl --user daemon-reload
systemctl --user enable dsv41-boot.service
[ "$(loginctl show-user "$USER" -p Linger --value)" = yes ] || echo "engine-boot: WARNING linger is off, user units will not start at boot"
echo "engine-boot: enabled on $HOMELAB_HOST ($(systemctl --user is-enabled dsv41-boot.service)), start script $start"
