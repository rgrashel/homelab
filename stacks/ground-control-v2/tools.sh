#!/usr/bin/env bash
# Runs as the ground-control user (homelab-ground-control-v2-tools.service): the agent CLIs and the Node that
# shirelto/shirelto builds need, all under ~/.npm-global and ~/.local (bwrap re-binds those read-only for agents).
set -euo pipefail
NODE=22.23.4                       # shirelto/shirelto pins this (quarkus.quinoa ... node-version), dev-lead 2026-12-14
G=$HOME/.npm-global
export PATH=$HOME/.local/bin:$G/bin:/usr/bin:/bin
mkdir -p "$G" "$HOME/.local/bin"

if [ "$("$G/bin/node" --version 2>/dev/null)" != "v$NODE" ]; then
  t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
  f=node-v$NODE-linux-x64.tar.xz
  curl -fsSL -o "$t/$f" "https://nodejs.org/dist/v$NODE/$f"
  curl -fsSL -o "$t/SHASUMS256.txt" "https://nodejs.org/dist/v$NODE/SHASUMS256.txt"
  (cd "$t" && grep " $f\$" SHASUMS256.txt | sha256sum -c --quiet)
  tar -xJf "$t/$f" -C "$G" --strip-components=1 "node-v$NODE-linux-x64/bin" "node-v$NODE-linux-x64/lib" "node-v$NODE-linux-x64/include"
fi

# Reinstall only on a new release: npm removes the old bin first, so a run starting meanwhile finds no codex (seen 2026-12-14).
want=$(npm view @openai/codex version 2>/dev/null || true)
have=$(codex --version 2>/dev/null | awk '{print $NF}' || true)
[ -n "$have" ] && { [ -z "$want" ] || [ "$have" = "$want" ]; } || npm install -g --prefix "$G" --no-fund --no-audit "@openai/codex@${want:-latest}" >/dev/null
[ -x "$HOME/.local/bin/claude" ] || curl -fsSL https://claude.ai/install.sh | bash >/dev/null

echo "tools: node $(node --version) npm $(npm --version) codex $(codex --version 2>&1 | tail -1) claude $(claude --version 2>&1 | head -1)"
