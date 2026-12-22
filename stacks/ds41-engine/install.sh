#!/usr/bin/env bash
# Runs ON greenland (apply.sh), as the lab-lead user: installs and enables the boot unit for the DeepSeek engine.
# Enable only: never starts or restarts the engine (start.sh refuses while an engine runs anyway). Start, stop and
# cutover are manual steps, announced in #leads first (LiteLLM's deepseek pool is greenland only):
#   stop:  docker stop -t 60 ds41-r39        start: ~/.homelab/stacks/ds41-engine/start.sh
# Cutover from rick's /home/rick/llm/moet-r39 (step 5): stop the engine; disable rick's dsv41-boot on greenland
# (stacks/engine-boot); apply this stack as lab-lead; start.sh as lab-lead; check a real prompt through LiteLLM.
set -euo pipefail
cd "$(dirname "$0")"
case "${HOMELAB_HOST:?}" in greenland|australia) ;; *) echo "ds41-engine: greenland or australia only"; exit 1;; esac
[ "$(id -un)" = lab-lead ] || { echo "ds41-engine: apply as lab-lead (sudo -u lab-lead ... ./apply.sh ds41-engine greenland)"; exit 1; }
mkdir -p ~/.config/systemd/user ~/.local/state/ds41-engine/logs
install -m 644 ds41-engine-boot.service ~/.config/systemd/user/ds41-engine-boot.service
systemctl --user daemon-reload
# australia (2026-12-21): Flare (stack flare-engine) owns boot there; do not re-enable vLLM while flare-engine-boot is on.
if [ "$HOMELAB_HOST" = australia ] && systemctl --user is-enabled -q flare-engine-boot.service 2>/dev/null; then
  systemctl --user disable -q ds41-engine-boot.service 2>/dev/null || true
  echo "ds41-engine: flare-engine-boot is enabled on australia, leaving ds41-engine-boot disabled"
else
  systemctl --user enable ds41-engine-boot.service
fi
# australia (2026-12-15): this engine replaces stack ds41-australia's 2-card EXL3 engine at boot; only one may start.
if [ "$HOMELAB_HOST" = australia ] && systemctl --user is-enabled -q ds41-australia-boot.service 2>/dev/null; then
  systemctl --user disable ds41-australia-boot.service; echo "ds41-engine: disabled ds41-australia-boot (EXL3 engine)"
fi
[ "$(loginctl show-user "$USER" -p Linger --value)" = yes ] || echo "ds41-engine: WARNING linger is off, user units will not start at boot"
echo "ds41-engine: boot unit $(systemctl --user is-enabled ds41-engine-boot.service); engine $(docker inspect -f '{{.State.Status}}' ds41-r39 2>/dev/null || echo absent)"
