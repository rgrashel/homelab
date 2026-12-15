#!/usr/bin/env bash
# Runs ON australia (apply.sh), as lab-lead: makes lab-lead's recipe copy if missing and installs + enables the boot unit.
# Enable only: never starts or restarts the engine (start.sh refuses while an engine runs). Start/stop: start.sh / stop.sh.
set -euo pipefail
cd "$(dirname "$0")"
[ "${HOMELAB_HOST:?}" = australia ] || { echo "ds41-australia: australia only"; exit 1; }
[ "$(id -un)" = lab-lead ] || { echo "ds41-australia: apply as lab-lead"; exit 1; }
# Recipe: Rick's /home/rick/llm/dsv41-recipe-2205 handed over 2026-12-14 as /srv/vm-images/models/ds41-handoff (147 MB; its
# root-owned kernel caches did not copy and are rebuilt on the first start). Copied once; the engine writes caches into it.
R=$HOME/llm/dsv41-recipe-2205
if [ ! -d "$R/recipe/kernels/build" ]; then
  # (cp reports the few root-owned cache files it cannot read; they are rebuilt, so only the kernel builds are checked)
  mkdir -p "$HOME/llm"; cp -a /srv/vm-images/models/ds41-handoff/dsv41-recipe-2205 "$HOME/llm/" 2>/dev/null || true
  [ -d "$R/recipe/kernels/build" ] || { echo "ds41-australia: recipe copy failed"; exit 1; }
  echo "ds41-australia: recipe copied to $R"
fi
mkdir -p ~/.config/systemd/user ~/.local/state/ds41-australia/logs
install -m 644 ds41-australia-boot.service ~/.config/systemd/user/ds41-australia-boot.service
systemctl --user daemon-reload
# Not while stack ds41-engine (stock on the 4 Max-Q, 2026-12-15) owns australia's GPUs at boot.
if systemctl --user is-enabled -q ds41-engine-boot.service 2>/dev/null; then echo "ds41-australia: ds41-engine-boot is enabled, boot unit left off"
else systemctl --user enable ds41-australia-boot.service; fi
[ "$(loginctl show-user "$USER" -p Linger --value)" = yes ] || echo "ds41-australia: WARNING linger is off, user units will not start at boot"
echo "ds41-australia: boot unit $(systemctl --user is-enabled ds41-australia-boot.service); engine $(docker inspect -f '{{.State.Status}}' dsv41-flash-exl3 2>/dev/null || echo absent)"
