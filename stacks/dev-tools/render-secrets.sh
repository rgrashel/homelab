#!/usr/bin/env bash
# Render this stack's secrets into secrets/ (git-ignored, mode 600). Called by apply.sh on tasmania.
#   database_readonly_password   local MySQL login shirelto-readonly; its one source is stacks/local-docker's sops file
set -euo pipefail
cd "$(dirname "$0")"
rm -rf secrets; install -d -m 700 secrets
umask 077
for k in database_readonly_password; do
  sops decrypt --extract "[\"$k\"]" ../local-docker/secrets.sops.yaml > "secrets/$k" 2>/dev/null || rm -f "secrets/$k"
done
