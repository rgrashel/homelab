#!/usr/bin/env bash
# Runs ON australia-dev (apply.sh): the loop's lead-tools MCP server (ground-control #1954), the leads' four checked
# GitHub actions (open_brief, lead_answer, lead_promote, check_brief). LiteLLM (tasmania) is its only caller: it
# connects to http://100.86.22.100:8391/mcp with the bearer token, and each lead's LiteLLM key is granted this server.
#   ~/.config/ground-control/lead-tools/token     the bearer token (600), the path the loop's settings name
#   ~/.config/systemd/user/lead-tools.service     the unit from ground-control's main (the run root's bin/, else a clone)
# The program is the loop's: the unit runs bin/lead-tools-start.sh (#1957), which starts lead-tools.py from the running
# watcher's copy (main's settings). The unit is started only once the starter exists.
set -euo pipefail
cd "$(dirname "$0")"
install -d -m 700 "$HOME/.config/ground-control/lead-tools"
install -m 600 secrets/token "$HOME/.config/ground-control/lead-tools/token"
install -d "$HOME/.config/systemd/user"
# The unit: from the loop's own flat copy of main (bin/, refreshed at each deploy), else from a clone of main. The loop's
# user ground-control has no git login, so its clone cannot fetch the private repo (2026-12-13, ground-control#2835).
if [ -r "$HOME/gc-run/scratchpad/bin/lead-tools.service" ]; then
  cp "$HOME/gc-run/scratchpad/bin/lead-tools.service" /tmp/lead-tools.service.$$
else
  git -C "$HOME/projects/ground-control" fetch -q origin
  git -C "$HOME/projects/ground-control" show origin/main:tools/by-hand/lead-tools.service > /tmp/lead-tools.service.$$
fi
if ! cmp -s /tmp/lead-tools.service.$$ "$HOME/.config/systemd/user/lead-tools.service"; then
  install -m 644 /tmp/lead-tools.service.$$ "$HOME/.config/systemd/user/lead-tools.service"; changed=1
fi
rm -f /tmp/lead-tools.service.$$
systemctl --user daemon-reload
systemctl --user enable lead-tools.service >/dev/null 2>&1
if [ -r "$HOME/gc-run/scratchpad/bin/lead-tools-start.sh" ]; then   # the starter (ground-control #1957)
  if [ -n "${changed:-}" ] || ! systemctl --user is-active -q lead-tools.service; then systemctl --user restart lead-tools.service; fi
  sleep 2; echo "lead-tools: $(systemctl --user is-active lead-tools.service)"
else
  echo "lead-tools: enabled, NOT started: ~/gc-run/scratchpad/bin/lead-tools-start.sh is not there yet (the loop's flat copy refreshes it)"
fi
