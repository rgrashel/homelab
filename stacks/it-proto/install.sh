#!/usr/bin/env bash
# Runs ON greenland as lab-lead (apply.sh): builds the it-proto image and installs the key and the it-proto-run helper.
set -euo pipefail
cd "$(dirname "$0")"
install -d -m 700 "$HOME/.config/it-proto" "$HOME/it-proto/runs"
install -m 600 secrets/litellm.key "$HOME/.config/it-proto/litellm.key"; rm -rf secrets
docker build -q -t homelab/it-proto:step1 image >/dev/null
docker build -q -t homelab/it-proto:step2 image-build >/dev/null
docker build -q -t homelab/it-proto:step3 image-devup >/dev/null
install -d "$HOME/.local/bin"
install -m 755 it-proto-run "$HOME/.local/bin/it-proto-run"
install -m 755 it-proto-build "$HOME/.local/bin/it-proto-build"
install -m 755 it-proto-devup "$HOME/.local/bin/it-proto-devup"
install -m 755 it-proto-up "$HOME/.local/bin/it-proto-up"
install -m 755 it-proto-down "$HOME/.local/bin/it-proto-down"
echo "it-proto: image homelab/it-proto:step1 $(docker image inspect -f '{{.Size}}' homelab/it-proto:step1 | awk '{printf "%.0f MB", $1/1e6}')"
echo "it-proto: image homelab/it-proto:step2 $(docker image inspect -f '{{.Size}}' homelab/it-proto:step2 | awk '{printf "%.0f MB", $1/1e6}')"
echo "it-proto: image homelab/it-proto:step3 $(docker image inspect -f '{{.Size}}' homelab/it-proto:step3 | awk '{printf "%.0f MB", $1/1e6}')"
