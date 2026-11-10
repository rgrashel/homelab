#!/usr/bin/env bash
# Render this stack's secrets from secrets.sops.yaml into secrets/ (git-ignored, mode 600). Called by apply.sh.
set -euo pipefail
cd "$(dirname "$0")"
install -d -m 700 secrets
(umask 077; printf 'LITELLM_KEY=%s\n' "$(sops decrypt --extract '["litellm_key"]' secrets.sops.yaml)" > secrets/dsh.env)
