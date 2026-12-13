#!/usr/bin/env bash
# Runs ON greenland (apply.sh), as the lab-lead user: installs and enables the boot unit for the DeepSeek engine.
# Enable only: never starts or restarts the engine (start.sh refuses while an engine runs anyway). Start, stop and
# cutover are manual steps, announced in #leads first (LiteLLM's deepseek pool is greenland only):
#   stop:  docker stop -t 60 ds41-r39        start: ~/.homelab/stacks/ds41-engine/start.sh
# Cutover from rick's /home/rick/llm/moet-r39 (step 5): stop the engine; disable rick's dsv41-boot on greenland
# (stacks/engine-boot); apply this stack as lab-lead; start.sh as lab-lead; check a real prompt through LiteLLM.
set -euo pipefail
cd "$(dirname "$0")"
[ "${HOMELAB_HOST:?}" = greenland ] || { echo "ds41-engine: greenland only"; exit 1; }
[ "$(id -un)" = lab-lead ] || { echo "ds41-engine: apply as lab-lead (sudo -u lab-lead ... ./apply.sh ds41-engine greenland)"; exit 1; }
mkdir -p ~/.config/systemd/user ~/.local/state/ds41-engine/logs
install -m 644 ds41-engine-boot.service ~/.config/systemd/user/ds41-engine-boot.service
systemctl --user daemon-reload
systemctl --user enable ds41-engine-boot.service
[ "$(loginctl show-user "$USER" -p Linger --value)" = yes ] || echo "ds41-engine: WARNING linger is off, user units will not start at boot"
echo "ds41-engine: boot unit $(systemctl --user is-enabled ds41-engine-boot.service); engine $(docker inspect -f '{{.State.Status}}' ds41-r39 2>/dev/null || echo absent)"
