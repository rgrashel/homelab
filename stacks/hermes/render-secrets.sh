#!/usr/bin/env bash
# Render this stack's secrets from secrets.sops.yaml into secrets/ (git-ignored, mode 600). Called by apply.sh.
set -euo pipefail
cd "$(dirname "$0")"
install -d -m 700 secrets
g() { sops decrypt --extract "[\"$1\"]" secrets.sops.yaml; }
umask 077
{ printf 'LITELLM_API_KEY=%s\n' "$(g litellm_key)"
  printf 'HERMES_DASHBOARD_BASIC_AUTH_USERNAME=%s\n' "$(g dashboard_username)"
  printf 'HERMES_DASHBOARD_BASIC_AUTH_PASSWORD=%s\n' "$(g dashboard_password)"
  printf 'HERMES_DASHBOARD_BASIC_AUTH_SECRET=%s\n' "$(g dashboard_secret)"; } > secrets/hermes.env
