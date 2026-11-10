#!/usr/bin/env bash
# The Kopia server password for root@$HOMELAB_HOST (stored with the server's secrets) -> secrets/client.env (600).
set -euo pipefail
cd "$(dirname "$0")"
: "${HOMELAB_HOST:?}"
rm -rf secrets; install -d -m 700 secrets; umask 077
printf 'KOPIA_PASSWORD=%s\n' "$(sops decrypt --extract "[\"client_${HOMELAB_HOST//-/_}\"]" ../backup/secrets.sops.yaml)" > secrets/client.env
