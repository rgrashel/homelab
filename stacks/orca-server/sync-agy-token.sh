#!/usr/bin/env bash
# Sync Antigravity CLI's unified OAuth token file to the legacy filename Orca v1.4.308+ reads.
# Exception/workaround (2026-12-13): Orca's per-session --app-data-dir copies only
# ~/.gemini/antigravity-cli/antigravity-oauth-token (regular 0600 file, O_NOFOLLOW — symlinks rejected)
# and ignores agy 1.5.30's antigravity-oauth-token-unified. Remove once Orca natively reads -unified.
set -euo pipefail

dir="$HOME/.gemini/antigravity-cli"
src="$dir/antigravity-oauth-token-unified"
dst="$dir/antigravity-oauth-token"

# Guard for hosts without agy (e.g., rick-dev) or before initial login.
[ -f "$src" ] || exit 0

# Skip if destination is already a regular 0600 file with identical content.
if [ -f "$dst" ] && [ ! -L "$dst" ] && [ "$(stat -c '%a' "$dst")" = "600" ] && cmp -s "$src" "$dst"; then
  exit 0
fi

# Atomic write via same-dir temp file so orcad never observes a partial file.
tmp="$(mktemp "$dir/.antigravity-oauth-token.tmp.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
chmod 600 "$tmp"
cat "$src" > "$tmp"
mv -f "$tmp" "$dst"
trap - EXIT
