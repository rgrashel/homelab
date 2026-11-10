#!/usr/bin/env bash
# Runs ON the target machine (apply.sh): installs the Mattermost bridge for the leads listed in .env (LEADS=...).
#   ~/.local/share/lead-channel/mattermost-channel.mjs   the bridge (run in a pinned Node container)
#   ~/.config/lead-channel/<lead>.env                     the lead's bot token (600; moved out of secrets/)
#   ~/.config/lead-channel/mcp/<lead>.json                the MCP config Claude Code loads
#   ~/.local/bin/lead-session                             launcher: lead-session <lead> [claude args...]
#   ~/.local/share/lead-channel/files/<lead>/{in,out}    attachment exchange (fetch_file saves to in/; attach from out/)
# Logs: ~/.local/state/lead-channel/<lead>.log (no message text, no tokens).
set -euo pipefail
cd "$(dirname "$0")"
. ./.env
IMG=node@sha256:be8204d4bd327363357f532187b752ff62759c31bedf98e9e18fc08c9cbd605c   # node 24.22.1 slim (same as dsh)
share=$HOME/.local/share/lead-channel conf=$HOME/.config/lead-channel state=$HOME/.local/state/lead-channel
install -d -m 755 "$share" "$HOME/.local/bin" "$state"; install -d -m 700 "$conf" "$conf/mcp"
install -m 644 mattermost-channel.mjs "$share/"
install -m 755 bin/lead-session "$HOME/.local/bin/lead-session"
docker image inspect "$IMG" >/dev/null 2>&1 || docker pull -q "$IMG" >/dev/null
for l in $LEADS; do
  install -m 600 "secrets/$l.env" "$conf/$l.env"
  install -d -m 700 "$share/files" "$share/files/$l"
  python3 - "$l" "$IMG" "$share" "$conf" "$state" "$(id -u):$(id -g)" > "$conf/mcp/$l.json" <<'PY'
import json, sys
lead, img, share, conf, state, ug = sys.argv[1:]
files = f"{share}/files/{lead}"
args = ["run", "-i", "--rm", "--network", "host", "--user", ug, "--read-only", "--cap-drop", "ALL",
        "--security-opt", "no-new-privileges", "--memory", "256m", "--label", f"lead-channel={lead}",
        "-e", f"LEAD_NAME={lead}", "-e", "LEAD_ENV_FILE=/run/lead.env", "-e", f"LEAD_LOG=/logs/{lead}.log",
        "-e", f"LEAD_FILES_DIR={files}", "-v", f"{files}:{files}",   # same path inside and out
        "-v", f"{conf}/{lead}.env:/run/lead.env:ro", "-v", f"{state}:/logs", "-v", f"{share}/mattermost-channel.mjs:/app/mattermost-channel.mjs:ro",
        img, "node", "/app/mattermost-channel.mjs"]
print(json.dumps({"mcpServers": {"mattermost": {"command": "docker", "args": args}}}, indent=2))
PY
  chmod 600 "$conf/mcp/$l.json"
done
# Leads no longer on this machine lose their token.
for f in "$conf"/*.env; do [ -e "$f" ] || continue; l=$(basename "$f" .env); case " $LEADS " in *" $l "*) ;; *) rm -f "$f" "$conf/mcp/$l.json";; esac; done
rm -rf secrets
echo "lead-channel installed for: $LEADS"
