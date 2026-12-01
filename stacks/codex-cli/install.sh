#!/usr/bin/env bash
# Runs ON the host (apply.sh): OpenAI's Codex CLI for Rick's own development on tasmania and his dev VM rick-dev (Rick 2026-11-20, Slack DM:
# "I want to do some development on shirelto on tasmania. But I want to use codex."). Signs in with Rick's ChatGPT
# account (he logs in himself: `codex login --device-auth`), so it gets the models his plan has.
# Source: OpenAI's official release package from github.com/openai/codex (codex-package-<target>.tar.gz: the CLI plus
# its exec server, rg and its own sandbox helper), pinned by version and sha256 (the release asset digest). The bare
# `codex-<target>` binary is not enough (0.171.0, tested 2026-11-20): it refuses to start ("this CLI has no complete local package").
# Laid out exactly as OpenAI's standalone installer (chatgpt.com/codex/install.sh) does: the package in
# ~/.codex/packages/standalone/releases/<ver>-<target>, `current` -> it, ~/.local/bin/codex -> current/bin/codex.
# NOT the snap "codex": that one is published by a third party (jcat), not OpenAI.
# The package's bundled bwrap is Codex's own sandbox helper for Rick's sessions on this host; nothing is installed system
# wide and the CI runners are untouched (Rick's "Bwrap should not be added", 2026-11-18, was about the runners).
# Bump: set VERSION and SHA256 from `gh api repos/openai/codex/releases/tags/rust-v<ver>` (asset
# codex-package-x86_64-unknown-linux-musl.tar.gz, field digest), commit, apply.
set -euo pipefail
VERSION=0.171.0
TARGET=x86_64-unknown-linux-musl
SHA256=8391d67757496bfd14893eca6cbf0c96994bf2627566ff1f018f70600c9ef6b3
root="$HOME/.codex/packages/standalone"
rel="$root/releases/$VERSION-$TARGET"
bin="$HOME/.local/bin/codex"
if [ ! -x "$rel/bin/codex" ] || [ "$("$rel/bin/codex" --version 2>/dev/null | awk '{print $2}')" != "$VERSION" ]; then
  d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
  curl -fsSL -o "$d/pkg.tar.gz" "https://github.com/openai/codex/releases/download/rust-v$VERSION/codex-package-$TARGET.tar.gz"
  echo "$SHA256  $d/pkg.tar.gz" | sha256sum -c --quiet
  mkdir -p "$d/pkg" && tar -xzf "$d/pkg.tar.gz" -C "$d/pkg"
  ln -sf bin/codex "$d/pkg/codex"
  mkdir -p "$root/releases" && rm -rf "$rel" && mv "$d/pkg" "$rel"
  echo "codex-cli: installed package $VERSION"
fi
[ "$(readlink "$root/current" 2>/dev/null)" = "$rel" ] || { ln -sfn "$rel" "$root/current.tmp" && mv -T "$root/current.tmp" "$root/current"; }
mkdir -p "$HOME/.local/bin"
[ "$(readlink "$bin" 2>/dev/null)" = "$root/current/bin/codex" ] || { rm -f "$bin"; ln -s "$root/current/bin/codex" "$bin"; }
# rick-dev only: the LiteLLM key for Codex's `litellm` provider (Rick's own ~/.codex/config.toml, [model_providers.litellm],
# auth = cat ~/.config/litellm/litellm.key). Until 2026-12-01 it lived in dsh's folder (~/.config/dsh-lab): repoint once.
if [ -f secrets/litellm.key ]; then
  install -d -m 700 "$HOME/.config/litellm"
  install -m 600 secrets/litellm.key "$HOME/.config/litellm/litellm.key"
  if [ -f "$HOME/.codex/config.toml" ]; then sed -i "s|$HOME/.config/dsh-lab/litellm.key|$HOME/.config/litellm/litellm.key|" "$HOME/.codex/config.toml"; fi
fi
echo "codex-cli: $("$bin" --version) -> $(readlink -f "$bin")"
