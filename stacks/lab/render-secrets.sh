#!/usr/bin/env bash
# Render this stack's secrets from secrets.sops.yaml into secrets/ (git-ignored, mode 600). Called by apply.sh.
set -euo pipefail
cd "$(dirname "$0")"
install -d -m 700 secrets
get() { sops decrypt --extract "[\"$1\"]" secrets.sops.yaml; }
umask 077
{ printf 'AWS_ACCESS_KEY_ID=%s\n' "$(get aws_access_key_id)"
  printf 'AWS_SECRET_ACCESS_KEY=%s\n' "$(get aws_secret_access_key)"
  printf 'LAB_ZONE_ID=%s\n' "$(get hosted_zone_id)"; } > secrets/caddy.env
