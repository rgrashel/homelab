#!/usr/bin/env bash
# Render this stack's secrets from secrets.sops.yaml into secrets/ (git-ignored, mode 600). Called by apply.sh.
#   tailscale_authkey   reusable tagged join key for local's https address env-router-local (#669)
#   oidc_client_id/_secret   dev's Google sign-in client, copied from AWS Secrets Manager (Rick 2026-11-11), so
#                            local signs in with Google at https://env-router-local.tail6fa71e.ts.net
set -euo pipefail
cd "$(dirname "$0")"
rm -rf secrets; install -d -m 700 secrets
umask 077
for k in tailscale_authkey oidc_client_id oidc_client_secret; do
  sops decrypt --extract "[\"$k\"]" secrets.sops.yaml > "secrets/$k" 2>/dev/null || rm -f "secrets/$k"
done
