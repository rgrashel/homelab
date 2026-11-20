#!/usr/bin/env bash
# Runs ON rick-dev as rick (apply.sh): DeepSeek Harness (dsh) as an ordinary program in Rick's dev VM, so it works on the
# VM's own files (Rick 2026-11-20: tasmania's dsh is a container and can't reach his files). Same dsh version as
# tasmania's image; models through LiteLLM with this VM's own key (deepseek-v4.1-flash only).
#   dsh headless "task"   one task in the current folder, prints the answer
#   dsh-web               dsh's web UI on this VM's tailnet address, port 3080, for the current folder
set -euo pipefail
cd "$(dirname "$0")"
DSH=0.2.2-rc.1
NPM_BIN="$HOME/.npm-global/bin"
have=$("$NPM_BIN/dsh" --version 2>/dev/null || true)
if [ "$have" != "$DSH" ]; then
  npm install --global --prefix "$HOME/.npm-global" --no-fund --no-audit "@deepseek-ai/dsh@$DSH" >/dev/null
  echo "dsh-cli: dsh ${have:-none} -> $DSH"
fi
install -d -m 700 "$HOME/.config/dsh-lab" "$HOME/.dsh"
install -m 600 secrets/litellm.key "$HOME/.config/dsh-lab/litellm.key"
rm -rf "$HOME/.dsh/plugins/searxng"; install -d "$HOME/.dsh/plugins"; cp -r files/plugins/searxng "$HOME/.dsh/plugins/searxng"
sed "s|@HOME@|$HOME|" files/cordis.patch.yml > "$HOME/.dsh/cordis.patch.yml"
install -d "$HOME/.local/bin"
# `dsh` wrapper: sets the key and telemetry off, then runs the real dsh (~/.local/bin comes first on PATH).
cat > "$HOME/.local/bin/dsh" <<W
#!/bin/sh
# Managed by homelab stacks/dsh-cli.
LITELLM_KEY=\$(cat "\$HOME/.config/dsh-lab/litellm.key") DSH_TELEMETRY_DISABLED=1 exec "$NPM_BIN/dsh" "\$@"
W
cat > "$HOME/.local/bin/dsh-web" <<'W'
#!/bin/sh
# Managed by homelab stacks/dsh-cli: dsh's web UI for the current folder, on this VM's tailnet address. Open the link it
# prints (it carries the login token). Ctrl+C stops it.
ip=$(tailscale ip -4 | head -1)
exec dsh web --host "$ip" --port "${DSH_PORT:-3080}" --no-open --trusted-host "$ip:${DSH_PORT:-3080}" \
  --trusted-host "rick-dev:${DSH_PORT:-3080}" --trusted-host "rick-dev.tail6fa71e.ts.net:${DSH_PORT:-3080}" "$@"
W
chmod 755 "$HOME/.local/bin/dsh" "$HOME/.local/bin/dsh-web"
echo "dsh-cli: dsh $("$HOME/.local/bin/dsh" --version), LiteLLM models for this key: $(curl -s -m 10 http://100.101.97.33:4000/v1/models \
  -H "Authorization: Bearer $(cat "$HOME/.config/dsh-lab/litellm.key")" | jq -r '[.data[].id] | join(", ")' 2>/dev/null || echo unreachable)"
