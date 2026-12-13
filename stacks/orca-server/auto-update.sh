#!/usr/bin/env bash
# Daily off-hours updater for tasmania's headless orca-server (09:00 UTC).
# Checks GitHub releases for stablyai/orca, verifies the official SHA256 before committing,
# keeps previous ~/.local/opt/orca-server-<ver> directories on disk for fast rollback,
# commits the pin bump to ~/homelab, and applies via ~/homelab/apply.sh.
set -euo pipefail

REPO="${HOMELAB_DIR:-$HOME/homelab}"
STACK_DIR="$REPO/stacks/orca-server"
INSTALL_SH="$STACK_DIR/install.sh"
HOST="${HOMELAB_HOST:-$(hostname -s)}"

[ -d "$REPO/.git" ] && [ -f "$INSTALL_SH" ] || { echo "orca-server-auto-update: homelab repo missing at $REPO"; exit 1; }
cd "$REPO"

# Refuse to stomp uncommitted edits in stacks/orca-server, apply.sh, or hosts.
if [ -n "$(git status --porcelain -- stacks/orca-server apply.sh hosts)" ]; then
  echo "orca-server-auto-update: skipping — uncommitted changes in homelab"
  exit 0
fi

# Keep local main cleanly synced with origin when fast-forwardable.
branch="$(git rev-parse --abbrev-ref HEAD)"
if [ "$branch" != "main" ]; then
  echo "orca-server-auto-update: skipping — homelab is on branch '$branch', not main"
  exit 0
fi
git fetch --quiet origin main
git pull --ff-only --quiet origin main

pinned_ver="$(sed -n 's/^VER=//p' "$INSTALL_SH" | head -n 1)"
running_ver="$("$HOME/.local/bin/orca-ide" --version 2>/dev/null | head -n 1 || true)"

# Query latest GitHub release tag and asset digest.
release_json="$(curl -fsSL -H 'Accept: application/vnd.github+json' https://api.github.com/repos/stablyai/orca/releases/latest)"
read -r latest_ver api_sha < <(python3 -c '
import json, re, sys
d = json.load(sys.stdin)
tag = (d.get("tag_name") or "").lstrip("v")
if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", tag):
    sys.exit("invalid tag_name: " + repr(d.get("tag_name")))
digest = ""
for a in d.get("assets") or []:
    if a.get("name") == "orca-server-linux-x64.tar.gz":
        raw = a.get("digest") or ""
        if raw.startswith("sha256:"):
            digest = raw.split(":", 1)[1]
print(tag, digest)
' <<< "$release_json")

if [ "$latest_ver" = "$pinned_ver" ] && [ "$running_ver" = "$latest_ver" ]; then
  echo "orca-server-auto-update: already at v$latest_ver"
  exit 0
fi

# Never auto-downgrade below the pinned version.
newest="$(printf '%s\n%s\n' "$pinned_ver" "$latest_ver" | sort -V | tail -n 1)"
if [ "$newest" != "$latest_ver" ]; then
  echo "orca-server-auto-update: pinned v$pinned_ver is newer than latest tag v$latest_ver; skipping"
  exit 0
fi

# Fetch official sha256sums file and extract the linux-x64 server checksum.
sums="$(curl -fsSL "https://github.com/stablyai/orca/releases/download/v$latest_ver/orca-server-sha256sums.txt")"
sha="$(awk '$2 == "orca-server-linux-x64.tar.gz" { print $1 }' <<< "$sums")"
if [[ ! "$sha" =~ ^[0-9a-f]{64}$ ]]; then
  echo "orca-server-auto-update: invalid or missing SHA256 for v$latest_ver"
  exit 1
fi
if [ -n "${api_sha:-}" ] && [ "$sha" != "$api_sha" ]; then
  echo "orca-server-auto-update: SHA256 mismatch between sha256sums.txt ($sha) and GitHub API digest ($api_sha)"
  exit 1
fi

# Stage and verify the new release on disk BEFORE committing or touching the live symlink.
# Previous ~/.local/opt/orca-server-<ver> directories are intentionally preserved for fast rollback.
install -d "$HOME/.local/opt"
dir="$HOME/.local/opt/orca-server-$latest_ver"
if [ ! -x "$dir/bin/orca-ide" ]; then
  tmp="$(mktemp -d "$HOME/.local/opt/.orca-stage.XXXXXX")"
  trap 'rm -rf "$tmp"' EXIT
  curl -fsSL -o "$tmp/orca.tgz" "https://github.com/stablyai/orca/releases/download/v$latest_ver/orca-server-linux-x64.tar.gz"
  echo "$sha  $tmp/orca.tgz" | sha256sum --check --quiet
  install -d "$tmp/unpack"
  tar -xzf "$tmp/orca.tgz" -C "$tmp/unpack" --strip-components=1
  [ -x "$tmp/unpack/bin/orca-ide" ] || { echo "orca-server-auto-update: unpacked tarball missing bin/orca-ide"; exit 1; }
  "$tmp/unpack/bin/orca-ide" --version >/dev/null
  mv "$tmp/unpack" "$dir"
  rm -rf "$tmp"
  trap - EXIT
fi

# Commit the bump only if install.sh actually changes.
if [ "$latest_ver" != "$pinned_ver" ]; then
  python3 - "$INSTALL_SH" "$latest_ver" "$sha" <<'PY'
import re, sys
path, ver, sha = sys.argv[1:4]
text = open(path, encoding="utf-8").read()
new_text, n1 = re.subn(r'^VER=.*$', f'VER={ver}', text, count=1, flags=re.M)
new_text, n2 = re.subn(r'^SHA=.*$', f'SHA={sha}   # orca-server-linux-x64.tar.gz, release v$VER', new_text, count=1, flags=re.M)
if n1 != 1 or n2 != 1:
    sys.exit(f"failed to update VER/SHA in {path} (n1={n1}, n2={n2})")
open(path, "w", encoding="utf-8").write(new_text)
PY
  git add stacks/orca-server/install.sh
  git commit -m "orca-server: auto-bump to v$latest_ver"
  git push origin main
fi

# Apply on this host only (leaves rick-dev untouched; preserves previous orca-server-<ver> dirs).
"$REPO/apply.sh" orca-server "$HOST"
echo "orca-server-auto-update: updated $HOST from v${running_ver:-unknown} to v$latest_ver (previous version kept in $HOME/.local/opt/)"
