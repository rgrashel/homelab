#!/usr/bin/env bash
# Render this stack's secrets from secrets.sops.yaml into secrets/ (git-ignored, mode 600). Called by apply.sh.
# litellm_key: LiteLLM key alias "rick-dev" (models: deepseek-v4.1-flash only), made 2026-11-20 for this VM's dsh.
set -euo pipefail
cd "$(dirname "$0")"
install -d -m 700 secrets
(umask 077; sops decrypt --extract '["litellm_key"]' secrets.sops.yaml > secrets/litellm.key)
