#!/usr/bin/env bash
# Runs ON the host (apply.sh): OpenAI's Codex CLI for Rick's own development on tasmania (Rick 2026-11-20, Slack DM:
# "I want to do some development on shirelto on tasmania. But I want to use codex."). Signs in with Rick's ChatGPT
# account (he logs in himself: `codex login --device-auth`), so it gets the models his plan has.
# Source: the official release binary from github.com/openai/codex (statically linked musl build), pinned by version and
# sha256 (the release asset digest). NOT the snap "codex": that one is published by a third party (jcat), not OpenAI.
# No bwrap is installed (Rick: "Bwrap should not be added.").
# Bump: set VERSION and SHA256 from `gh api repos/openai/codex/releases/tags/rust-v<ver>` (asset
# codex-x86_64-unknown-linux-musl.tar.gz, field digest), commit, apply.
set -euo pipefail
VERSION=0.171.0
SHA256=01baa2e47809f8597be5b2f8abd4e4dfe3fb5bcb6e504c2fbaaad97056c15e8d
dest="$HOME/.local/bin/codex"
have=$("$dest" --version 2>/dev/null | awk '{print $2}' || true)
if [ "$have" != "$VERSION" ]; then
  d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
  curl -fsSL -o "$d/codex.tar.gz" "https://github.com/openai/codex/releases/download/rust-v$VERSION/codex-x86_64-unknown-linux-musl.tar.gz"
  echo "$SHA256  $d/codex.tar.gz" | sha256sum -c --quiet
  tar -xzf "$d/codex.tar.gz" -C "$d" codex-x86_64-unknown-linux-musl
  install -d "$HOME/.local/bin"
  install -m 755 "$d/codex-x86_64-unknown-linux-musl" "$dest"
  echo "codex-cli: ${have:-none} -> $VERSION"
fi
echo "codex-cli: $("$dest" --version)"
