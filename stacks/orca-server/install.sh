#!/usr/bin/env bash
# Runs ON each host in HOSTS (apply.sh): Orca's headless server ("orca-ide serve"), always up, for Orca clients on the tailnet
# (Rick 2026-12-01: "install orca in serve mode on rick-dev"). It ran on tasmania too from 2026-12-02 until Rick 2026-12-13:
# "I think remove Orca from tasmania. I'm keeping the one on rick-dev" (tasmania copy and its auto-updater removed).
# Back on tasmania 2026-12-16 (Rick: "set up Orca server and we can try it"), as lab-lead on :6769 (env/tasmania.env),
# terminal only, no Orca bots: the lab-lead Claude Code session runs directly in an Orca terminal (stack lead-channel, UI_lab_lead=orca; no tmux, Rick 2026-12-16).
# Source: stablyai/orca docs/site/content/docs/remote-servers.mdx,
# "Install only the server on Linux": the server-only build (orcad + Node + the orca-ide CLI; no GTK/X11, no apt packages),
# pinned with its checksum kept here. It has no browser panes, dictation or paired web client (those need the desktop app).
#   Listens on the host's tailnet address only, port 6768 (the docs' example port). Not behind Tailscale Serve: Orca
#   clients connect to the runtime directly and each pairing is its own revocable token.
#   Agents it starts run as the user that applied it (rick, or a lead on its own port), with ~/.local/bin first on PATH.
#   Pair a client (prints a secret access link; run it on that host):  orca-ide pair --address <its tailnet IPv4>
#   Update: change VER and SHA below and apply again.
#   Rollback: previous ~/.local/opt/orca-server-<ver> directories are intentionally kept on disk.
set -euo pipefail
cd "$(dirname "$0")"
[ -f .env ] && . ./.env
H="${HOMELAB_HOST:-$(hostname -s)}"
VER=1.4.308
SHA=c26a4e9a168b1d57b18cf6de91e39fe30b6225bca68c266c59e4e8e6e48e55ad   # orca-server-linux-x64.tar.gz, release v$VER
ADDR=$(tailscale ip -4 | head -1)   # this host's tailnet IPv4 (rick-dev 100.74.234.72)
[ -n "$ADDR" ] || { echo "orca-server: no tailnet IPv4"; exit 1; }
# Per-user port (PORT_<user> in env/<host>.env): on rick-dev each lead has its own Orca server as its own Linux user
# (Rick 2026-12-16: "can we get those two leads into Orca?"); rick keeps 6768. Apply as the lead: APPLY_USER=<lead>.
pv=PORT_$(id -un | tr - _); PORT=${!pv:-${PORT:-6768}}
dir="$HOME/.local/opt/orca-server-$VER"
if [ ! -x "$dir/bin/orca-ide" ]; then
  tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
  curl -fsSL -o "$tmp/orca.tgz" "https://github.com/stablyai/orca/releases/download/v$VER/orca-server-linux-x64.tar.gz"
  echo "$SHA  $tmp/orca.tgz" | sha256sum --check --quiet
  install -d "$dir"; tar -xzf "$tmp/orca.tgz" -C "$dir" --strip-components=1
  echo "orca-server: installed v$VER"
fi
install -d "$HOME/.local/bin" "$HOME/.config/systemd/user"
install -m 755 sync-agy-token.sh "$HOME/.local/bin/orca-agy-token-sync"
"$HOME/.local/bin/orca-agy-token-sync"
ln -sfn "$dir" "$HOME/.local/opt/orca-server"
ln -sfn "$HOME/.local/opt/orca-server/bin/orca-ide" "$HOME/.local/bin/orca-ide"
# Node from nvm (dev-tools installs Claude Code there): newest version's bin on the server's PATH, so a new Claude
# terminal opened in Orca finds claude and node (shirelto-lead 2026-12-16: "claude: command not found"). Apply again
# after a node upgrade.
NVMBIN=$(ls -d "$HOME"/.nvm/versions/node/*/bin 2>/dev/null | sort -V | tail -1)
cat > "$HOME/.config/systemd/user/orca-server.service" <<U
# Managed by homelab stacks/orca-server.
[Unit]
Description=Orca server (orca-ide serve) on $ADDR:$PORT, tailnet only

[Service]
WorkingDirectory=$HOME
Environment=PATH=$HOME/.local/bin:${NVMBIN:+$NVMBIN:}$HOME/.npm-global/bin:/usr/local/bin:/usr/bin:/bin
Environment=AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1
ExecStartPre=$HOME/.local/bin/orca-agy-token-sync
ExecStart=$HOME/.local/opt/orca-server/bin/orca-ide serve --supervise --bind $ADDR --port $PORT --pairing-address $ADDR --refuse-public
Restart=always
RestartSec=10

[Install]
WantedBy=default.target
U
cat > "$HOME/.config/systemd/user/orca-agy-token-sync.service" <<U
# Managed by homelab stacks/orca-server.
[Unit]
Description=Sync Antigravity unified OAuth token to Orca legacy filename

[Service]
Type=oneshot
ExecStart=$HOME/.local/bin/orca-agy-token-sync
U
cat > "$HOME/.config/systemd/user/orca-agy-token-sync.path" <<U
# Managed by homelab stacks/orca-server.
[Unit]
Description=Watch Antigravity unified OAuth token for changes

[Path]
PathChanged=%h/.gemini/antigravity-cli/antigravity-oauth-token-unified
Unit=orca-agy-token-sync.service

[Install]
WantedBy=default.target
U
systemctl --user daemon-reload
systemctl --user enable --now orca-agy-token-sync.path >/dev/null 2>&1
systemctl --user enable orca-server.service >/dev/null 2>&1
if [ "${ORCA_DEFER_RESTART:-0}" = "1" ]; then
  systemd-run --user --on-active=10s --unit="orca-server-restart-$(date +%s)" systemctl --user restart orca-server.service >/dev/null
  echo "orca-server: staged v$("$HOME/.local/bin/orca-ide" --version 2>/dev/null | head -1); deferred restart scheduled in 10s"
else
  systemctl --user restart orca-server.service
  for i in $(seq 30); do ss -tln | grep -q "$ADDR:$PORT " && break; timeout 1 tail -f /dev/null || true; done
  echo "orca-server: v$("$HOME/.local/bin/orca-ide" --version 2>/dev/null | head -1) $(systemctl --user is-active orca-server.service), listening: $(ss -tln | grep -c "$ADDR:$PORT ")"
fi
