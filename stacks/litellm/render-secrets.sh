#!/usr/bin/env bash
# Render this stack's secrets from secrets.sops.yaml into secrets/ (git-ignored, mode 600). Called by apply.sh.
set -euo pipefail
cd "$(dirname "$0")"
install -d -m 700 secrets
get() { sops decrypt --extract "[\"$1\"]" secrets.sops.yaml; }
pg=$(get postgres_password)
umask 077
printf 'POSTGRES_PASSWORD=%s\n' "$pg" > secrets/postgres.env
{
  printf 'LITELLM_MASTER_KEY=%s\n' "$(get master_key)"
  printf 'LITELLM_SALT_KEY=%s\n' "$(get salt_key)"     # encrypts stored credentials; must never change
  printf 'DATABASE_URL=postgresql://litellm:%s@postgres:5432/litellm\n' "$pg"
  printf 'UI_USERNAME=rick\nUI_PASSWORD=%s\n' "$(get ui_password)"
  printf 'DEEPSEEK_ENGINE_KEY=%s\n' "$(get deepseek_engine_key)"
  printf 'LEAD_TOOLS_TOKEN=%s\n' "$(sops decrypt --extract '["lead_tools_token"]' ../ground-control-v2/secrets.sops.yaml)"   # stack ground-control-v2 (v2 cutover 2026-12-14; was stack lead-tools = v1)
  # OpenAI's public API with shirelto's own API key (Rick 2026-12-03), for the openai-api/* route; optional until Rick adds it.
  if k=$(get openai_api_key 2>/dev/null); then printf 'OPENAI_API_KEY=%s\n' "$k"; fi
  if k=$(get openrouter_api_key 2>/dev/null); then printf 'OPENROUTER_API_KEY=%s\n' "$k"; fi   # Rick 2026-12-22, set by Rick (set-secret.sh)
} > secrets/litellm.env
# GitHub MCP pilot (Rick 2026-11-11): the ground-control GitHub App's private key, for the GitHub MCP server that
# LiteLLM runs (mcp_servers.github in config.yaml). Only on this host, mounted read-only into the container.
if sops decrypt --extract '["github_app_private_key"]' secrets.sops.yaml > secrets/github-app.pem 2>/dev/null; then :; else rm -f secrets/github-app.pem; fi
# The GitHub MCP server program itself: official release, pinned version and checksum, not in git (bin/ is ignored).
GHMCP_VERSION=2.1.0
GHMCP_SHA256=a442f9db287cea01008bcb55fe6bc0292270301046c3edbd1a8b22d6e4157b2b   # github-mcp-server_Linux_x86_64.tar.gz
if [ "$(cat bin/.github-mcp-server-version 2>/dev/null)" != "$GHMCP_VERSION" ]; then
  umask 022; install -d bin; t=$(mktemp -d)
  curl -fsSL -o "$t/g.tgz" "https://github.com/github/github-mcp-server/releases/download/v$GHMCP_VERSION/github-mcp-server_Linux_x86_64.tar.gz"
  echo "$GHMCP_SHA256  $t/g.tgz" | sha256sum -c - >/dev/null
  tar -xzf "$t/g.tgz" -C "$t" github-mcp-server && install -m 755 "$t/github-mcp-server" bin/github-mcp-server
  echo "$GHMCP_VERSION" > bin/.github-mcp-server-version; rm -rf "$t"
fi
