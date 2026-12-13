#!/usr/bin/env bash
# Runs ON australia-dev as the loop's user ground-control (APPLY_USER=ground-control ./apply.sh loop-tools australia-dev):
# the tools the Ground Control loop runs that are not system packages, at the versions it runs today as rick
# (ground-control-lead's list, #leads 2026-12-13 post 1797174282.330219; ground-control#2835 moves the loop off rick).
#   node 24.21.0 + npm 11.19.0   ~/.nvm/versions/node/v24.21.0 (same path as rick's nvm copy; official tarball, sha256 pinned)
#   codex 0.160.1                npm global under that node (the reviewer)
#   actionlint 1.7.12            ~/.local/bin (pipeline checks; same pin as the CI runner image)
# The rest comes from other stacks applied as the same user: dev-tools (claude-code, shellcheck, caches.env),
# loop-dsh (dsh 0.2.2-rc.5). java, mvn, terraform, git, bwrap, python3, jq, curl are system-wide already.
set -euo pipefail
cd "$(dirname "$0")"
NODE=24.21.0 NODE_SHA256=fd8e59d5a511510f6a298afb548f18c7d2b1be404d8b4a27d94fbe49f56cb2d6   # node-v24.21.0-linux-x64.tar.xz
NPM=11.19.0 CODEX=0.160.1
ACTIONLINT=1.7.12 ACTIONLINT_SHA256=8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8
nd=$HOME/.nvm/versions/node/v$NODE
if [ "$("$nd/bin/node" --version 2>/dev/null)" != "v$NODE" ]; then
  d=$(mktemp -d)
  curl -fsSL -o "$d/node.txz" "https://nodejs.org/dist/v$NODE/node-v$NODE-linux-x64.tar.xz"
  echo "$NODE_SHA256  $d/node.txz" | sha256sum -c --quiet
  install -d "$HOME/.nvm/versions/node"; rm -rf "$nd.new"; mkdir "$nd.new"
  tar -xJf "$d/node.txz" -C "$nd.new" --strip-components=1; rm -rf "$d"
  [ ! -e "$nd" ] || { echo "loop-tools: $nd exists but is not node v$NODE; not replacing it"; exit 1; }
  mv "$nd.new" "$nd"; echo "loop-tools: node v$NODE installed"
fi
export PATH=$nd/bin:$PATH
[ "$(npm --version)" = "$NPM" ] || { npm install --global --no-fund --no-audit "npm@$NPM" >/dev/null; echo "loop-tools: npm $NPM installed"; }
have=$(codex --version 2>/dev/null | awk '{print $NF}' || true)
[ "$have" = "$CODEX" ] || { npm install --global --no-fund --no-audit "@openai/codex@$CODEX" >/dev/null; echo "loop-tools: codex ${have:-none} -> $CODEX"; }
if [ "$("$HOME/.local/bin/actionlint" -version 2>/dev/null | head -1)" != "$ACTIONLINT" ]; then
  d=$(mktemp -d)
  curl -fsSL -o "$d/al.tgz" "https://github.com/rhysd/actionlint/releases/download/v$ACTIONLINT/actionlint_${ACTIONLINT}_linux_amd64.tar.gz"
  echo "$ACTIONLINT_SHA256  $d/al.tgz" | sha256sum -c --quiet
  tar -xzf "$d/al.tgz" -C "$d" actionlint; install -d "$HOME/.local/bin"; install -m 755 "$d/actionlint" "$HOME/.local/bin/actionlint"; rm -rf "$d"
  echo "loop-tools: actionlint $ACTIONLINT installed"
fi
echo "loop-tools: node $(node --version) npm $(npm --version) codex $(codex --version 2>/dev/null | awk '{print $NF}') actionlint $("$HOME/.local/bin/actionlint" -version | head -1)"
