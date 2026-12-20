#!/usr/bin/env bash
# The rick-dev LiteLLM key (stack codex-cli's litellm_key) for Rick's own Codex on tasmania. Called by apply.sh.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf secrets
[ "${HOMELAB_HOST:-}" = tasmania ] || exit 0
install -d -m 700 secrets
(umask 077; sops decrypt --extract '["litellm_key"]' ../codex-cli/secrets.sops.yaml > secrets/litellm.key)
