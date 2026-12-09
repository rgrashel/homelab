#!/usr/bin/env bash
# Runs ON rick-dev as rick (apply.sh): DeepSeek Harness (dsh) as an ordinary program in Rick's dev VM, so it works on the
# VM's own files (Rick 2026-11-20: tasmania's dsh is a container and can't reach his files). Removed 2026-12-01 (90a5fd9),
# restored 2026-12-09 (Rick: "Sure, restore it on rick-dev"). Models through LiteLLM with this VM's own key (alias
# rick-dev, deepseek-v4.1-flash only), which stack codex-cli installs at ~/.config/litellm/litellm.key since 2026-12-01:
# apply codex-cli first. This stack keeps no secrets of its own.
#   dsh headless "task"   one task in the current folder, prints the answer
#   dsh-web               dsh's web UI on this VM's tailnet address, port 3083, for the current folder
#   dsh-web.service       always up: https://rick-dev.tail6fa71e.ts.net:3443/ (folder ~/projects, no token to paste)
set -euo pipefail
cd "$(dirname "$0")"
DSH=0.2.2-rc.1
NPM_BIN="$HOME/.npm-global/bin"
have=$("$NPM_BIN/dsh" --version 2>/dev/null || true)
if [ "$have" != "$DSH" ]; then
  npm install --global --prefix "$HOME/.npm-global" --no-fund --no-audit "@deepseek-ai/dsh@$DSH" >/dev/null
  echo "dsh-cli: dsh ${have:-none} -> $DSH"
fi
KEY="$HOME/.config/litellm/litellm.key"
[ -s "$KEY" ] || { echo "dsh-cli: $KEY missing; apply stack codex-cli to rick-dev first"; exit 1; }
install -d -m 700 "$HOME/.dsh"
rm -rf "$HOME/.dsh/plugins/searxng"; install -d "$HOME/.dsh/plugins"; cp -r files/plugins/searxng "$HOME/.dsh/plugins/searxng"
sed "s|@HOME@|$HOME|" files/cordis.patch.yml > "$HOME/.dsh/cordis.patch.yml"
install -d "$HOME/.local/bin"
# `dsh` wrapper: sets the key and telemetry off, then runs the real dsh (~/.local/bin comes first on PATH).
cat > "$HOME/.local/bin/dsh" <<W
#!/bin/sh
# Managed by homelab stacks/dsh-cli.
LITELLM_KEY=\$(cat "\$HOME/.config/litellm/litellm.key") DSH_TELEMETRY_DISABLED=1 exec "$NPM_BIN/dsh" "\$@"
W
cat > "$HOME/.local/bin/dsh-web" <<'W'
#!/bin/sh
# Managed by homelab stacks/dsh-cli: dsh's web UI for the CURRENT folder, on this VM's tailnet address, port 3083 (plain
# HTTP: open the printed IP link; browsers force HTTPS on *.ts.net names). Open the link it prints (it carries the login token). Ctrl+C stops it.
ip=$(tailscale ip -4 | head -1); port=${DSH_PORT:-3083}
exec dsh web --host "$ip" --port "$port" --no-open --trusted-host "$ip:$port" \
  --trusted-host "rick-dev:$port" --trusted-host "rick-dev.tail6fa71e.ts.net:$port" "$@"
W
chmod 755 "$HOME/.local/bin/dsh" "$HOME/.local/bin/dsh-web"
# Always-up web UI (Rick 2026-11-29: "I'd like it to be a service that's always up"; "On tasmania, I didn't need a
# token"), the same shape as tasmania's stacks/dsh: dsh web on 127.0.0.1:3082 in ~/projects, and in front of it on
# 127.0.0.1:3081 the token redirector (files/redirector.js, a verbatim copy of stacks/dsh/image/redirector.js:
# apply.sh ships only this stack's folder). The redirector sends a browser without dsh's cookie to /?token=<current>,
# read from dsh's log. Tailscale Serve (set below; until 2026-12-01 by stack rick-dev-serve, now retired) gives it HTTPS at https://rick-dev.tail6fa71e.ts.net:3443/,
# which just opens (browsers force HTTPS on *.ts.net, so a plain-HTTP port there never loads). Like tasmania's, that means any tailnet
# device gets in (every node is Rick's). User services, linger on; Restart=always also covers boot, when the tailnet
# address can come up late.
install -d "$HOME/.config/systemd/user" "$HOME/projects" "$HOME/.local/share/dsh-web" "$HOME/.local/state"
install -m 644 files/redirector.js "$HOME/.local/share/dsh-web/redirector.js"
cat > "$HOME/.config/systemd/user/dsh-web.service" <<U
# Managed by homelab stacks/dsh-cli.
[Unit]
Description=dsh web UI (127.0.0.1:3082, folder ~/projects; reached via Serve :3443 -> dsh-web-redirect 127.0.0.1:3081)

[Service]
WorkingDirectory=$HOME/projects
Environment=PATH=$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=$HOME/.local/bin/dsh web --host 127.0.0.1 --port 3082 --no-open --trusted-host rick-dev.tail6fa71e.ts.net:3443 --trusted-host rick-dev.tail6fa71e.ts.net
StandardOutput=truncate:$HOME/.local/state/dsh-web.log
StandardError=inherit
Restart=always
RestartSec=10

[Install]
WantedBy=default.target
U
cat > "$HOME/.config/systemd/user/dsh-web-redirect.service" <<U
# Managed by homelab stacks/dsh-cli.
[Unit]
Description=dsh web token redirector (127.0.0.1:3081 -> 127.0.0.1:3082)

[Service]
Environment=PATH=/usr/local/bin:/usr/bin:/bin DSH_PORT=3082 DSH_REDIRECT_PORT=3081 DSH_REDIRECT_BIND=127.0.0.1 DSH_LOG=$HOME/.local/state/dsh-web.log
ExecStart=/usr/local/bin/node $HOME/.local/share/dsh-web/redirector.js
Restart=always
RestartSec=10

[Install]
WantedBy=default.target
U
cat > "$HOME/.local/bin/dsh-web-url" <<'W'
#!/bin/sh
# Managed by homelab stacks/dsh-cli: the always-up dsh web UI's address (the redirector adds the login token).
echo https://rick-dev.tail6fa71e.ts.net:3443/
W
chmod 755 "$HOME/.local/bin/dsh-web-url"
systemctl --user daemon-reload
systemctl --user enable dsh-web.service dsh-web-redirect.service >/dev/null 2>&1
systemctl --user restart dsh-web.service dsh-web-redirect.service
# Tailscale Serve :3443 -> the redirector. Only this one route; refuses to replace a route it did not set, and checks
# Funnel is off for it (tailnet only).
cur=$(sudo tailscale serve status --json)
have=$(echo "$cur" | jq -r '.Web["rick-dev.tail6fa71e.ts.net:3443"].Handlers["/"].Proxy // empty')
if [ -n "$have" ] && [ "$have" != http://127.0.0.1:3081 ]; then echo "dsh-cli: Serve :3443 already serves $have; not replacing"; exit 1; fi
[ -n "$have" ] || sudo tailscale serve --bg --https=3443 http://127.0.0.1:3081 >/dev/null
[ "$(sudo tailscale serve status --json | jq -r '.AllowFunnel["rick-dev.tail6fa71e.ts.net:3443"] // false')" = false ] \
  || { echo "dsh-cli: Funnel is ON for :3443; turn it off"; exit 1; }
echo "dsh-cli: dsh $("$HOME/.local/bin/dsh" --version), LiteLLM models for this key: $(curl -s -m 10 http://100.101.97.33:4000/v1/models \
  -H "Authorization: Bearer $(cat "$KEY")" | jq -r '[.data[].id] | join(", ")' 2>/dev/null || echo unreachable)"
