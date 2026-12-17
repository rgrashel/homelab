#!/usr/bin/env bash
# secrets/litellm-mcp.key (mode 600): shirelto-lead's LiteLLM MCP key (stack lead-channel), for GitHub as ground-control-app.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf secrets; install -d -m 700 secrets; umask 077
sops decrypt --extract '["litellm_mcp_key_shirelto_lead"]' ../lead-channel/secrets.sops.yaml > secrets/litellm-mcp.key
