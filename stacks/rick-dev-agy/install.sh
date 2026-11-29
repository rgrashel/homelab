#!/usr/bin/env bash
# Runs ON rick-dev as rick (apply.sh): a browser for Rick's Antigravity CLI (agy) sessions in this VM (Rick 2026-11-29,
# terminal: "Yes, add it please." to adding Playwright to agy's MCP config here). Microsoft's Playwright MCP server, the
# same image digest the agy leads use (stacks/lead-channel/agy/lead-session-agy), started by agy per session in a
# locked-down container: headless Chromium, host network (so it reaches this VM's own dev servers on 127.0.0.1),
# no capabilities, 2 GB. Unlike the leads it has NO origin allow-list: this is Rick's own VM.
# Screenshots and other output: ~/playwright-mcp (also the working folder, so a bare filename lands there too).
# Writes only the "playwright" entry of agy's global MCP config (~/.gemini/config/mcp_config.json); any other entry
# Rick adds there is kept. agy reads the file when a session starts: restart the agy session to pick it up.
set -euo pipefail
IMG=mcr.microsoft.com/playwright/mcp@sha256:690763cbb437ee7233f538a953bb5390bf03791eb5c965b471e59d17a6132fcb
OUT="$HOME/playwright-mcp"
CFG="$HOME/.gemini/config/mcp_config.json"
install -d "$OUT" "$(dirname "$CFG")"
docker image inspect "$IMG" >/dev/null 2>&1 || docker pull -q "$IMG" >/dev/null
python3 - "$CFG" "$IMG" "$OUT" "$(id -u):$(id -g)" <<'PY'
import json, os, sys
cfg, img, out, uid = sys.argv[1:]
try:
    text = open(cfg).read().strip()
    d = json.loads(text) if text else {}
except FileNotFoundError:
    d = {}
servers = d.setdefault("mcpServers", {})
servers["playwright"] = {"command": "docker", "args": [
    "run", "-i", "--rm", "--network", "host", "--user", uid, "-e", "HOME=/tmp",
    "--shm-size", "1g", "--memory", "2g", "--cap-drop", "ALL", "--security-opt", "no-new-privileges",
    "--label", "agy-browser=rick", "-v", f"{out}:{out}", "-w", out, img,
    "--headless", "--isolated", "--viewport-size", "1280,900", "--output-dir", out]}
tmp = cfg + ".tmp"
with open(tmp, "w") as f:
    json.dump(d, f, indent=2); f.write("\n")
os.replace(tmp, cfg)
print("rick-dev-agy: agy MCP servers:", ", ".join(sorted(servers)))
PY
