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
# dsh pinned to rick-dev's version (stack dsh-cli); PTC executor ships inside it. GC2 calls $G/bin/dsh directly with
# its own LITELLM_KEY and DSH_HOME, so no wrapper and no ~/.dsh here (dev-lead, #leads 2026-12-16, brief #90).
DSH=0.2.2-rc.1
[ "$(node -p 'require(process.argv[1]).version' "$G/lib/node_modules/@deepseek-ai/dsh/package.json" 2>/dev/null || true)" = "$DSH" ] \
  || npm install -g --prefix "$G" --no-fund --no-audit "@deepseek-ai/dsh@$DSH" >/dev/null
[ -x "$HOME/.local/bin/claude" ] || curl -fsSL https://claude.ai/install.sh | bash >/dev/null

# Package-cache addresses (2026-12-17, shirelto#1902 stop: builds refused with npm_config_registry unset). GC2 reads
# ~/.config/homelab/caches.env (HomelabCachesEnv, 5 allowlisted keys) and passes them into the bwrap sandbox. Same values
# as stack dev-tools writes on australia-dev; australia's caches (stack package-proxy), tailnet only. Read at daemon start.
install -d -m 755 "$HOME/.config/homelab"
cat > "$HOME/.config/homelab/caches.env.tmp" <<'ENV'
# Written by homelab stack ground-control-v2 (tools.sh). Australia's package caches (stack package-proxy), tailnet only.
npm_config_registry=http://100.86.175.2:4873/
MVNW_REPOURL=http://100.86.175.2:5007/central
IMAGE_CACHE_DOCKERHUB=australia.tail6fa71e.ts.net:5006
IMAGE_CACHE_MCR=australia.tail6fa71e.ts.net:5008
RIE_CACHE=australia.tail6fa71e.ts.net:5010
ENV
mv -f "$HOME/.config/homelab/caches.env.tmp" "$HOME/.config/homelab/caches.env"; chmod 644 "$HOME/.config/homelab/caches.env"

echo "tools: node $(node --version) npm $(npm --version) codex $(codex --version 2>&1 | tail -1) claude $(claude --version 2>&1 | head -1) dsh $(node -p 'require(process.argv[1]).version' "$G/lib/node_modules/@deepseek-ai/dsh/package.json")"
