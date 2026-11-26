#!/usr/bin/env bash
# Render this stack's LiteLLM key into secrets/ (mode 600). Called by apply.sh.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf secrets; install -d -m 700 secrets; umask 077
sops decrypt --extract '["litellm_key"]' secrets.sops.yaml > secrets/litellm.key
