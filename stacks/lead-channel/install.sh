#!/usr/bin/env bash
# Runs ON the target machine (apply.sh): installs the chat bridge for the leads listed in .env (LEADS=...).
# CHAT in .env picks the chat: slack (default since 2026-11-11, Rick: back to Slack) or mattermost. Both bridges are
# installed; the MCP config names the chosen one, and lead-session loads that server as the channel. Switching is
# CHAT=... in env/<host>.env, apply, and a restart of the lead sessions.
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
CHAT=${CHAT:-slack}
case $CHAT in slack|mattermost) ;; *) echo "CHAT must be slack or mattermost"; exit 1;; esac
install -m 644 mattermost-channel.mjs slack-channel.mjs "$share/"
install -m 755 bin/lead-session "$HOME/.local/bin/lead-session"
docker image inspect "$IMG" >/dev/null 2>&1 || docker pull -q "$IMG" >/dev/null
for l in $LEADS; do
  install -m 600 "secrets/$l.env" "$conf/$l.env"
  install -d -m 700 "$share/files" "$share/files/$l"
  python3 - "$l" "$IMG" "$share" "$conf" "$state" "$(id -u):$(id -g)" "$CHAT" > "$conf/mcp/$l.json" <<'PY'
import json, sys
lead, img, share, conf, state, ug, chat = sys.argv[1:]
files = f"{share}/files/{lead}"
args = ["run", "-i", "--rm", "--network", "host", "--user", ug, "--read-only", "--cap-drop", "ALL",
        "--security-opt", "no-new-privileges", "--memory", "256m", "--label", f"lead-channel={lead}",
        "-e", f"LEAD_NAME={lead}", "-e", "LEAD_ENV_FILE=/run/lead.env", "-e", f"LEAD_LOG=/logs/{lead}.log",
        "-e", f"LEAD_FILES_DIR={files}", "-v", f"{files}:{files}",   # same path inside and out
        "-v", f"{conf}/{lead}.env:/run/lead.env:ro", "-v", f"{state}:/logs", "-v", f"{share}/{chat}-channel.mjs:/app/{chat}-channel.mjs:ro",
        img, "node", f"/app/{chat}-channel.mjs"]
print(json.dumps({"mcpServers": {chat: {"command": "docker", "args": args}}}, indent=2))
PY
  chmod 600 "$conf/mcp/$l.json"
done
# Session units: lead-session@<lead>.service per lead (folder + flags from .env DIR_<lead>/ARGS_<lead>). Enabled for
# boot, NOT started here: starting one while that lead already runs elsewhere (a herdr pane) would open a second copy
# of the same conversation. Rick starts them once (or the next boot does).
claude=$(ls -d "$HOME"/.nvm/versions/node/*/bin/claude 2>/dev/null | sort -V | tail -1 || true)
[ -n "$claude" ] || claude=$HOME/.local/bin/claude
install -m 755 accept-dev-channels.sh "$share/"
install -d -m 755 "$HOME/.config/systemd/user"; install -d -m 700 "$conf/session"
install -m 644 lead-session@.service "$HOME/.config/systemd/user/lead-session@.service"
systemctl --user daemon-reload
for l in $LEADS; do k=${l//-/_}; d=DIR_$k a=ARGS_$k
  [ -n "${!d:-}" ] || { echo "no $d in .env"; exit 1; }
  printf 'LEAD_DIR=%s\nLEAD_ARGS=%s\nPATH=%s:%s/.local/bin:/usr/local/bin:/usr/bin:/bin\n' "${!d}" "${!a:-}" "$(dirname "$claude")" "$HOME" > "$conf/session/$l.env"
  systemctl --user enable "lead-session@$l.service" 2>/dev/null
  echo "lead-session@$l: enabled ($(systemctl --user is-active "lead-session@$l.service" || true)), folder ${!d}"
done
# tasmania's older lab-lead.service is replaced by lead-session@lab-lead: off at boot from now on (not stopped here,
# it holds the running session; it ends at the next restart).
if [ -f "$HOME/.config/systemd/user/lab-lead.service" ] && systemctl --user is-enabled -q lab-lead.service 2>/dev/null; then
  systemctl --user disable lab-lead.service 2>/dev/null && echo "lab-lead.service disabled (replaced by lead-session@lab-lead)"
fi
# Leads no longer on this machine lose their token.
for f in "$conf"/*.env; do [ -e "$f" ] || continue; l=$(basename "$f" .env); case " $LEADS " in *" $l "*) ;; *) rm -f "$f" "$conf/mcp/$l.json";; esac; done
rm -rf secrets
echo "lead-channel ($CHAT) installed for: $LEADS"
