#!/usr/bin/env bash
# Render this stack's secrets from secrets.sops.yaml into secrets/ (git-ignored, mode 600). Called by apply.sh.
set -euo pipefail
cd "$(dirname "$0")"
install -d -m 700 secrets
get() { sops decrypt --extract "[\"$1\"]" secrets.sops.yaml; }
pg=$(get postgres_password)
umask 077
printf 'POSTGRES_PASSWORD=%s\n' "$pg" > secrets/postgres.env
{
  printf 'LITELLM_MASTER_KEY=%s\n' "$(get master_key)"
  printf 'LITELLM_SALT_KEY=%s\n' "$(get salt_key)"     # encrypts stored credentials; must never change
  printf 'DATABASE_URL=postgresql://litellm:%s@postgres:5432/litellm\n' "$pg"
  printf 'UI_USERNAME=rick\nUI_PASSWORD=%s\n' "$(get ui_password)"
  printf 'DEEPSEEK_ENGINE_KEY=%s\n' "$(get deepseek_engine_key)"
} > secrets/litellm.env
