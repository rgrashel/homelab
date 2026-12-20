#!/usr/bin/env bash
# REMOVAL (2026-12-20): Rick stopped the integration-test rollout and asked to "get rid of those stacks" (#leads).
# Runs ON greenland as lab-lead (apply.sh) once, then the stack folder is deleted. Removes the three images, the key
# file, the run folder and the helpers. The LiteLLM key it-proto-greenland is deleted in LiteLLM separately.
set -euo pipefail
for t in step1 step2 step3; do docker image inspect homelab/it-proto:$t >/dev/null 2>&1 && docker rmi -f homelab/it-proto:$t >/dev/null; done
rm -rf --one-file-system -- "$HOME/.config/it-proto" "$HOME/it-proto"
for f in it-proto-run it-proto-build it-proto-devup it-proto-up it-proto-down; do rm -f -- "$HOME/.local/bin/$f"; done
echo "it-proto removed: images $(docker images -q 'homelab/it-proto' | wc -l), ~/it-proto $( [ -e "$HOME/it-proto" ] && echo present || echo gone)"
