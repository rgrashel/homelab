#!/usr/bin/env bash
# Runs ON rick-dev as rick (apply.sh): the shirelto GitHub MCP for Claude Code on Rick's dev VM (Rick 2026-11-23: "I am
# using a newly created claude code session to do a code review of shirelto. I need it to easily access our MCP for
# Github"). It is LiteLLM's GitHub MCP server: READ-ONLY (repos, issues, pull requests, Actions in the shirelto org), as
# ground-control-app. Added at user scope, so every Claude Code session of Rick's on this VM gets the `github` tools.
# The key stays out of ~/.claude.json: Claude Code's headersHelper runs headers.sh, which reads it from its own file.
# Claude Code runs a headersHelper only in a folder whose trust dialog was accepted (any folder Rick opened claude in).
set -euo pipefail
cd "$(dirname "$0")"
C="$HOME/.config/claude-github-mcp"
CLAUDE="$HOME/.local/bin/claude"
[ -x "$CLAUDE" ] || { echo "claude-github-mcp: Claude Code not installed at $CLAUDE"; exit 1; }
install -d -m 700 "$C"
install -m 600 secrets/litellm-mcp.key "$C/litellm.key"
cat > "$C/headers.sh" <<'H'
#!/bin/sh
# Managed by homelab stacks/claude-github-mcp: prints the LiteLLM key header for Claude Code's GitHub MCP.
exec jq -cn --rawfile k "$HOME/.config/claude-github-mcp/litellm.key" '{"x-litellm-api-key": ($k | rtrimstr("\n"))}'
H
chmod 700 "$C/headers.sh"
cfg=$(jq -cn --arg h "$C/headers.sh" '{type:"http", url:"https://litellm.tail6fa71e.ts.net/github/mcp", headersHelper:$h}')
"$CLAUDE" mcp remove --scope user github >/dev/null 2>&1 || true
"$CLAUDE" mcp add-json --scope user github "$cfg" >/dev/null
echo "claude-github-mcp: user-scope MCP server 'github' -> $(jq -r .url <<<"$cfg") (headers from $C/headers.sh)"
