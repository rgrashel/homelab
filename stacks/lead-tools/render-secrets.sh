#!/usr/bin/env bash
# Render the lead-tools token (sops) into secrets/ (git-ignored, mode 600). Called by apply.sh. The same token is
# rendered into the LiteLLM stack, which sends it as Authorization: Bearer to the server.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf secrets; install -d -m 700 secrets; umask 077
sops decrypt --extract '["lead_tools_token"]' secrets.sops.yaml > secrets/token
