#!/usr/bin/env bash
# Runs ON the host (apply.sh): Google's Antigravity CLI (`agy`) on Rick's dev VM rick-dev (Rick 2026-11-23, Slack DM:
# "Can you install antigravity on rick-dev?"). rick-dev has no desktop, so this is the terminal surface; the Antigravity
# desktop app on Rick's laptop can also open rick-dev over SSH and sets up its own remote server there (antigravity.google/docs/ssh).
# Rick signs in himself on first run of `agy`.
# Also on australia-dev (Rick installed it there himself 2026-11-24 14:41Z to try Gemini 4 Neon next to the lead sessions;
# recorded here so the host is in the repo — the version check below leaves his self-updated agy alone).
# Also on tasmania (Rick 2026-12-13, terminal: "Can you install antigravity cli on tasmania?"), for his own use there.
# No env/tasmania.env: no AppArmor profile (tasmania has no userns restriction) and no Remote Control daemon.
# Source: Google's release manifest (the one antigravity.google/cli/install.sh reads:
# https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/linux_amd64.json), pinned here by
# URL and sha512. The tarball holds one binary, `antigravity`, installed as ~/.local/bin/agy (already on PATH via
# ~/.profile). Google's installer then runs `agy install`, which edits shell profiles; not needed here, so skipped.
# EXCEPTION to pinning: agy updates itself in the background into ~/.local/bin/agy (Google's design; opting out via
# AGY_CLI_DISABLE_AUTO_UPDATE is reported unreliable). So the pin is a floor: this installs VERSION only when agy is
# missing or older, and never downgrades a self-updated agy.
# Bump: read the manifest above, set VERSION, URL, SHA512, commit, apply.
set -euo pipefail
# agy is Rick's own tool signed in with his Google login: install it only into rick's home (2026-12-13, security step 4:
# lab-lead's copy on tasmania was deleted on Rick's yes; an apply by lab-lead must not put it back).
[ "$(id -un)" = rick ] || { echo "antigravity-cli: Rick's own tool, apply as rick (running as $(id -un))"; exit 1; }
bin="$HOME/.local/bin/agy"
AGY_REMOVE=0; [ -f .env ] && . ./.env
if [ "$AGY_REMOVE" = 1 ]; then   # removal (env/<host>.env): undo everything below, then list agy's data for a by-path delete
  if [ -x "$bin" ]; then
    rc=$(AGY_CLI_DISABLE_AUTO_UPDATE=true timeout 30 "$bin" remote-control status 2>&1 | grep -oE 'Daemon status: [a-z]+' | cut -d' ' -f3 || true)
    [ "$rc" = active ] && AGY_CLI_DISABLE_AUTO_UPDATE=true timeout 60 "$bin" remote-control stop && echo "antigravity-cli: Remote Control daemon stopped"
  fi
  systemctl --user disable --now antigravity-cli-daemon.service 2>/dev/null || true
  if [ -f /etc/apparmor.d/agy ]; then sudo apparmor_parser -R /etc/apparmor.d/agy; sudo rm -f /etc/apparmor.d/agy; echo "antigravity-cli: AppArmor profile agy removed"; fi
  rm -f "$bin" && echo "antigravity-cli: $bin removed"
  echo "antigravity-cli: still running: $(pgrep -u "$(id -u)" -af '(^|/)(agy|antigravity)( |$)' || echo none)"
  echo "antigravity-cli: agy data left to delete by path:"
  for p in ~/.gemini ~/.antigravity* ~/.config/antigravity* ~/.cache/antigravity* ~/.local/share/antigravity* ~/.config/systemd/user/antigravity*; do
    [ -e "$p" ] && du -sh "$p"
  done
  exit 0
fi
VERSION=1.5.14
URL=https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.14-5302690847260672/linux-x64/cli_linux_x64.tar.gz
SHA512=83311d3f354567612dc16c1ae2ea9b503d6f6833aa4e138d39aa229da3f3bb99b0e4d7cca0bce4796b0060d6a51d8113eb7449ed5dc0e7900bf217107ea5bff9
have=$([ -x "$bin" ] && AGY_CLI_DISABLE_AUTO_UPDATE=true timeout 20 "$bin" --version 2>/dev/null || true)
if [ -z "$have" ] || [ "$(printf '%s\n%s\n' "$have" "$VERSION" | sort -V | head -1)" != "$VERSION" ]; then
  d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
  curl -fsSL -o "$d/cli.tar.gz" "$URL"
  echo "$SHA512  $d/cli.tar.gz" | sha512sum -c --quiet
  tar -xzf "$d/cli.tar.gz" -C "$d" antigravity
  mkdir -p "$HOME/.local/bin"
  install -m 755 "$d/antigravity" "$bin.tmp" && mv -f "$bin.tmp" "$bin"
  echo "antigravity-cli: installed $VERSION"
fi
echo "antigravity-cli: agy $(AGY_CLI_DISABLE_AUTO_UPDATE=true timeout 20 "$bin" --version) at $bin"
# AppArmor: only where this host's env/<host>.env (copied to .env by apply.sh) says AGY_USERNS=1; see apparmor/agy.
AGY_USERNS=0; [ -f .env ] && . ./.env
prof=/etc/apparmor.d/agy
if [ "$AGY_USERNS" = 1 ]; then
  if ! sudo cmp -s apparmor/agy "$prof"; then
    sudo install -m 644 apparmor/agy "$prof" && sudo apparmor_parser -r "$prof" && echo "antigravity-cli: AppArmor profile agy loaded (userns allowed for $bin)"
  fi
elif [ -f "$prof" ]; then
  sudo apparmor_parser -R "$prof" && sudo rm -f "$prof" && echo "antigravity-cli: AppArmor profile agy removed"
fi
# Remote Control daemon: only where this host's env file says AGY_REMOTE_CONTROL=1. agy installs and manages its own
# user unit (antigravity-cli-daemon.service, started at boot); EXCEPTION to repo-managed units: it is agy's, so this only
# starts or stops it. Undo: AGY_REMOTE_CONTROL=0, apply (runs `agy remote-control stop`, which unregisters it).
AGY_REMOTE_CONTROL=0; [ -f .env ] && . ./.env
rc_state=$(AGY_CLI_DISABLE_AUTO_UPDATE=true timeout 30 "$bin" remote-control status 2>&1 | grep -oE 'Daemon status: [a-z]+' | cut -d' ' -f3 || true)
if [ "$AGY_REMOTE_CONTROL" = 1 ] && [ "$rc_state" != active ]; then
  AGY_CLI_DISABLE_AUTO_UPDATE=true timeout 120 "$bin" remote-control start --name "$(hostname)" && echo "antigravity-cli: Remote Control daemon started"
elif [ "$AGY_REMOTE_CONTROL" != 1 ] && [ "$rc_state" = active ]; then
  AGY_CLI_DISABLE_AUTO_UPDATE=true timeout 60 "$bin" remote-control stop && echo "antigravity-cli: Remote Control daemon stopped"
fi
