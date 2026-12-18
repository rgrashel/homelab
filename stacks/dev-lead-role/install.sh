#!/usr/bin/env bash
# dev-lead-role: dev-lead (Antigravity, Gemini Neon High, running as rick in Rick's Orca on rick-dev) takes over the
# shirelto-lead role (Rick 2026-12-17: "use dev-lead as shirelto-lead"; the Claude Code shirelto-lead is retired,
# ENGINE_shirelto_lead=off in stack lead-channel). Runs as lab-lead (full sudo on rick-dev); writes in rick's home:
#   ~/shirelto-lead/memory/                 shirelto-lead's Claude memory, copied once (later edits are the agent's own)
#   ~/.gemini/config/rules/*.md             role + Slack rules (this stack owns these two files)
#   ~/.config/shirelto-lead/                LiteLLM MCP key (shirelto-lead's, mode 600) + stdio bridge for GitHub MCP + slack-watch.py
#   ~/.gemini/config/mcp_config.json        adds servers "shirelto-github" and "searxng" (the others are left as they are)
# agy loads rules and MCP servers at session start: the running agent needs a new session to pick them up.
set -euo pipefail
cd "$(dirname "$0")"
R=/home/rick G=$R/.gemini/config SRC=/home/shirelto-lead/.claude/projects/-home-shirelto-lead-work/memory
sudo test -d "$G/rules"
if ! sudo test -d "$R/shirelto-lead/memory"; then
  sudo install -d -o rick -g rick -m 700 "$R/shirelto-lead"
  sudo cp -a "$SRC" "$R/shirelto-lead/memory" && sudo chown -R rick:rick "$R/shirelto-lead/memory"
  echo "memory copied: $(sudo ls "$R/shirelto-lead/memory" | wc -l) files"
fi
# the Slack rules file was dev-lead's own until now: keep its last own version once, outside the rules folder
sudo test -e "$R/shirelto-lead/dev-lead-slack.md.before-20261217" || sudo cp -p "$G/rules/dev-lead-slack.md" "$R/shirelto-lead/dev-lead-slack.md.before-20261217"
# 2026-12-17: the Slack rules and MCP server are named shirelto-lead-slack (were dev-lead-slack; the old rules file is this stack's own)
sudo rm -f "$G/rules/dev-lead-slack.md"
for f in rules/*.md; do sudo install -o rick -g rick -m 644 "$f" "$G/rules/$(basename "$f")"; done
sudo install -d -o rick -g rick -m 700 "$R/.config/shirelto-lead"
sudo install -o rick -g rick -m 600 secrets/litellm-mcp.key "$R/.config/shirelto-lead/litellm-mcp.key"
sudo install -o rick -g rick -m 755 mcp-http-bridge.py "$R/.config/shirelto-lead/mcp-http-bridge.py"
sudo install -o rick -g rick -m 700 gc2-mcp-bridge.py "$R/.config/ground-control-v2/gc2-mcp-bridge.py"   # v2 lead-tools bridge (360 s, errors as JSON-RPC)
sudo install -o rick -g rick -m 755 slack-watch.py "$R/.config/shirelto-lead/slack-watch.py"   # Slack poller, fixed path (was in an agy scratch dir)
rm -rf secrets
sudo test -e "$G/mcp_config.json.before-20261217" || sudo cp -p "$G/mcp_config.json" "$G/mcp_config.json.before-20261217"
sudo python3 - "$G/mcp_config.json" <<'PY'
import json, sys
p = sys.argv[1]; d = json.load(open(p))
m = d.setdefault("mcpServers", {})
if "dev-lead-slack" in m: m["shirelto-lead-slack"] = m.pop("dev-lead-slack")
m["shirelto-github"] = {"command": "python3", "args": ["-u", "/home/rick/.config/shirelto-lead/mcp-http-bridge.py"],
    "env": {"MCP_URL": "https://llm.lab.shirelto.com/github/mcp", "KEY_FILE": "/home/rick/.config/shirelto-lead/litellm-mcp.key"}}
# web search (Rick 2026-12-17: SearXNG is every lead's primary search): the same stdio script the Claude leads use,
# installed in rick's home by stack lead-as-rick
m["searxng"] = {"command": "/usr/local/bin/node", "args": ["/home/rick/.claude/mcp/searxng-search.mjs"],
    "env": {"SEARXNG_URL": "https://searxng.tail6fa71e.ts.net"}}
json.dump(d, open(p, "w"), indent=2); print("mcp servers:", ", ".join(d["mcpServers"]))
PY
# smoke test as rick: the bridge lists the GitHub tools
n=$(printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"t","version":"1"}}}' '{"jsonrpc":"2.0","method":"notifications/initialized"}' '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' \
  | sudo -u rick env MCP_URL=https://llm.lab.shirelto.com/github/mcp KEY_FILE=$R/.config/shirelto-lead/litellm-mcp.key python3 -u $R/.config/shirelto-lead/mcp-http-bridge.py \
  | python3 -c 'import json,sys
for l in sys.stdin:
  d=json.loads(l)
  if d.get("id")==2: print(len(d.get("result",{}).get("tools",[])) if "result" in d else d.get("error"))')
echo "dev-lead-role: shirelto-github tools via bridge: $n"
# smoke test as rick: the SearXNG server lists its tools
n=$(printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"t","version":"1"}}}' '{"jsonrpc":"2.0","method":"notifications/initialized"}' '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' \
  | sudo -u rick env SEARXNG_URL=https://searxng.tail6fa71e.ts.net timeout 20 /usr/local/bin/node $R/.claude/mcp/searxng-search.mjs \
  | python3 -c 'import json,sys
for l in sys.stdin:
  try: d=json.loads(l)
  except ValueError: continue
  if d.get("id")==2: print([t["name"] for t in d.get("result",{}).get("tools",[])] if "result" in d else d.get("error"))')
echo "dev-lead-role: searxng tools: $n"
