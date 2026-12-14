#!/usr/bin/env bash
# Runs ON the host (apply.sh): installs and enables the user unit dsv41-boot, which starts the DeepSeek engine at boot.
# Enable only: never starts the engine now (an engine may already be running; the start script would refuse anyway).
set -euo pipefail
cd "$(dirname "$0")"
case ${HOMELAB_HOST:?} in
  australia)   # 2026-12-14: australia's engine runs as lab-lead from stack ds41-australia (its own boot unit). Rick's dsv41-boot
    # here stays disabled (since 2026-12-12); never enable both.
    echo "engine-boot: australia uses stack ds41-australia"; exit 1 ;;
  greenland)   # 2026-12-13: greenland's engine runs as lab-lead from stack ds41-engine (its own boot unit). Rick disabled his dsv41-boot here.
    echo "engine-boot: greenland uses stack ds41-engine"; exit 1 ;;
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
