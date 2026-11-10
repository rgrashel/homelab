#!/usr/bin/env bash
# Render the bot tokens for the leads that run on $HOMELAB_HOST (env/<host>.env: LEADS=...) into secrets/<lead>.env
# (mode 600). Only that host's leads: a machine never receives another machine's tokens. Called by apply.sh.
set -euo pipefail
cd "$(dirname "$0")"
: "${HOMELAB_HOST:?}"
LEADS=$(. "env/$HOMELAB_HOST.env"; echo "$LEADS")
rm -rf secrets; install -d -m 700 secrets
umask 077
for l in $LEADS; do printf 'MM_TOKEN=%s\n' "$(sops decrypt --extract "[\"token_${l//-/_}\"]" secrets.sops.yaml)" > "secrets/$l.env"; done
