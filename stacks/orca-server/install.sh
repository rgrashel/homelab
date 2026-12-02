#!/usr/bin/env bash
# Runs ON each host in HOSTS as rick (apply.sh): Orca's headless server ("orca-ide serve"), always up, for Orca clients on the tailnet
# (Rick 2026-12-01: "install orca in serve mode on rick-dev"; 2026-12-02: also on tasmania, "it deserves that level of promotion").
#   On tasmania its agents run as rick with the lab's control-node access (sops key, ssh to every host): that is the point.
# Source: stablyai/orca docs/site/content/docs/remote-servers.mdx,
# "Install only the server on Linux": the server-only build (orcad + Node + the orca-ide CLI; no GTK/X11, no apt packages),
# pinned with its checksum kept here. It has no browser panes, dictation or paired web client (those need the desktop app).
#   Listens on the host's tailnet address only, port 6768 (the docs' example port). Not behind Tailscale Serve: Orca
#   clients connect to the runtime directly and each pairing is its own revocable token.
#   Agents it starts run as rick with ~/.local/bin first on PATH (claude and codex live there).
#   Pair a client (prints a secret access link; run it on that host):  orca-ide pair --address <its tailnet IPv4>
#   Update: change VER and SHA below and apply again; paired clients cannot update this server.
set -euo pipefail
VER=1.4.285
SHA=30dc50246643550d3a9c1790df678f22116a651d341eb75da44569c8e73a8326   # orca-server-linux-x64.tar.gz, release v$VER
ADDR=$(tailscale ip -4 | head -1)   # this host's tailnet IPv4 (rick-dev 100.74.234.72, tasmania 100.111.97.35)
[ -n "$ADDR" ] || { echo "orca-server: no tailnet IPv4"; exit 1; }
PORT=6768
dir="$HOME/.local/opt/orca-server-$VER"
if [ ! -x "$dir/bin/orca-ide" ]; then
  tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
  curl -fsSL -o "$tmp/orca.tgz" "https://github.com/stablyai/orca/releases/download/v$VER/orca-server-linux-x64.tar.gz"
  echo "$SHA  $tmp/orca.tgz" | sha256sum --check --quiet
  install -d "$dir"; tar -xzf "$tmp/orca.tgz" -C "$dir" --strip-components=1
  echo "orca-server: installed v$VER"
fi
install -d "$HOME/.local/bin" "$HOME/.config/systemd/user"
ln -sfn "$dir" "$HOME/.local/opt/orca-server"
ln -sfn "$HOME/.local/opt/orca-server/bin/orca-ide" "$HOME/.local/bin/orca-ide"
cat > "$HOME/.config/systemd/user/orca-server.service" <<U
# Managed by homelab stacks/orca-server.
[Unit]
Description=Orca server (orca-ide serve) on $ADDR:$PORT, tailnet only

[Service]
WorkingDirectory=$HOME
Environment=PATH=$HOME/.local/bin:$HOME/.npm-global/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=$HOME/.local/opt/orca-server/bin/orca-ide serve --supervise --bind $ADDR --port $PORT --pairing-address $ADDR --refuse-public
Restart=always
RestartSec=10

[Install]
WantedBy=default.target
U
systemctl --user daemon-reload
systemctl --user enable orca-server.service >/dev/null 2>&1
systemctl --user restart orca-server.service
for i in $(seq 30); do ss -tln | grep -q "$ADDR:$PORT " && break; timeout 1 tail -f /dev/null || true; done
echo "orca-server: v$("$HOME/.local/bin/orca-ide" --version 2>/dev/null | head -1) $(systemctl --user is-active orca-server.service), listening: $(ss -tln | grep -c "$ADDR:$PORT ")"
