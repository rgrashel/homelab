#!/usr/bin/env bash
# Runs ON australia (apply.sh) as lab-lead: builds the image homelab/flare:0.7.4-nvidia from the verified release tarball.
# Never starts or stops an engine now: start.sh / stop.sh do that (announce in #leads, take australia out of LiteLLM first).
# Boot: installs flare-engine-boot but leaves it DISABLED (Flare parked 2026-12-21); FLARE_BOOT=1 enables it and disables ds41-engine-boot.
set -euo pipefail
cd "$(dirname "$0")"
[ "${HOMELAB_HOST:?}" = australia ] || { echo "flare-engine: australia only"; exit 1; }
[ "$(id -un)" = lab-lead ] || { echo "flare-engine: apply as lab-lead"; exit 1; }
TGZ=/srv/vm-images/model-dl/flare-nvidia-v0.7.4/flare-linux-amd64.tgz
SHA=b43ec68a8725e850eac0d61d04bd5d400d027bf78679e0f7c3796b0aa25f9887   # = the GitHub release asset digest (2026-12-21)
IMG=homelab/flare:0.7.4-nvidia
echo "$SHA  $TGZ" | sha256sum -c --quiet
ctx=$(mktemp -d); trap 'rm -r -- "$ctx"' EXIT
tar -xzf "$TGZ" -C "$ctx" flare/flare && mv "$ctx/flare/flare" "$ctx/flare.bin" && rmdir "$ctx/flare" && mv "$ctx/flare.bin" "$ctx/flare"
cp Dockerfile "$ctx/"
docker build -q -t "$IMG" "$ctx"
mkdir -p ~/.local/state/flare-engine/home ~/.local/state/flare-engine/logs
mkdir -p ~/.config/systemd/user
install -m 644 flare-engine-boot.service ~/.config/systemd/user/flare-engine-boot.service
systemctl --user daemon-reload
# 2026-12-21 Rick: "let's just bring the uncensored model back to the known good configuration": Flare is PARKED,
# vLLM r39 + 1214 abliterated (stack ds41-engine) owns boot again. Set FLARE_BOOT=1 to give boot back to Flare.
if [ "${FLARE_BOOT:-0}" = 1 ]; then
  systemctl --user enable -q flare-engine-boot.service
  if systemctl --user is-enabled -q ds41-engine-boot.service 2>/dev/null; then
    systemctl --user disable -q ds41-engine-boot.service; echo "flare-engine: disabled ds41-engine-boot (vLLM r39)"
  fi
else
  systemctl --user disable -q flare-engine-boot.service 2>/dev/null || true
fi
[ "$(loginctl show-user "$USER" -p Linger --value)" = yes ] || echo "flare-engine: WARNING linger is off, user units will not start at boot"
echo "flare-engine: boot unit $(systemctl --user is-enabled flare-engine-boot.service)"
echo "flare-engine: built $IMG $(docker image inspect -f '{{.Id}}' $IMG | cut -c1-19); engine $(docker inspect -f '{{.State.Status}}' flare-ds41 2>/dev/null || echo absent)"
