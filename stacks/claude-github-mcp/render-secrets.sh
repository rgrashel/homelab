#!/usr/bin/env bash
# Render this stack's secrets from secrets.sops.yaml into secrets/ (git-ignored, mode 600). Called by apply.sh.
# litellm_mcp_key: LiteLLM key alias "rick-dev-github-mcp", made 2026-11-23: NO models, only the GitHub MCP server
# (read-only, as ground-control-app).
set -euo pipefail
cd "$(dirname "$0")"
install -d -m 700 secrets
(umask 077; sops decrypt --extract '["litellm_mcp_key"]' secrets.sops.yaml > secrets/litellm-mcp.key)
