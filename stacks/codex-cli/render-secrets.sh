#!/usr/bin/env bash
# Render this stack's secrets from secrets.sops.yaml into secrets/ (git-ignored, mode 600). Called by apply.sh.
# litellm_key: LiteLLM key alias "rick-dev" (models: deepseek-v4.1-flash, gpt-*, codex-* since 2026-12-03), made 2026-11-20 for rick-dev's dsh and
# moved here 2026-12-01 when dsh was removed: Codex's `litellm` provider uses it on rick-dev, and since 2026-12-02 on
# tasmania too (Rick: Codex on tasmania defaulting to DeepSeek V4.1 Flash 1017). Those two hosts only.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf secrets
case "${HOMELAB_HOST:-}" in rick-dev|tasmania) ;; *) exit 0 ;; esac
install -d -m 700 secrets
(umask 077; sops decrypt --extract '["litellm_key"]' secrets.sops.yaml > secrets/litellm.key)
