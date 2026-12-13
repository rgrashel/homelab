#!/usr/bin/env bash
# Runs after `docker compose up -d` in apply.sh:
# - Installs mcp-proxy.py, wake-daemon.py, and orca-slack-wake.service
# - Restarts orca-slack-bridge container if bridge.mjs or bots.json changed
# - Installs the lab-slack skill and registers the `slack` MCP tool for every bot in bots.json
set -euo pipefail
cd "$(dirname "$0")"

share="$HOME/.local/share/orca-slack-bridge"
install -d -m 755 "$share" "$HOME/.config/systemd/user"
install -d -m 700 "$HOME/.local/state/orca-slack-bridge"
install -m 755 mcp-proxy.py "$share/mcp-proxy.py"
install -m 755 wake-daemon.py "$share/wake-daemon.py"
install -m 644 orca-slack-wake.service "$HOME/.config/systemd/user/orca-slack-wake.service"

systemctl --user daemon-reload
systemctl --user enable --now orca-slack-wake.service >/dev/null 2>&1
systemctl --user restart orca-slack-wake.service

# Restart bridge container when its mounted files or secrets changed
h=$(sha256sum bridge.mjs bots.json secrets/*.env 2>/dev/null | sha256sum | cut -c1-16)
if [ "$(cat .config-applied 2>/dev/null || true)" != "$h" ]; then
  docker compose restart orca-slack-bridge >/dev/null
  echo "$h" > .config-applied
fi

ORCA_BIN="$HOME/.local/bin/orca-ide"
python3 - "$share" "$ORCA_BIN" <<'PY'
import json, os, pathlib, shutil, subprocess, sys

share, orca_bin = sys.argv[1], sys.argv[2]
cfg = json.loads(pathlib.Path("bots.json").read_text())
skill_src = pathlib.Path("skill/SKILL.md")

for b in cfg.get("bots", []):
    name = b["name"]
    orca_bot = b.get("orca_bot", name)
    bot_home = pathlib.Path.home() / ".orca" / "bots" / orca_bot
    if bot_home.is_dir():
        dst = bot_home / "skills" / "lab-slack" / "SKILL.md"
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(skill_src, dst)
        print(f"installed skill -> {dst}")

    cmd_str = f"/usr/bin/python3 {share}/mcp-proxy.py --bot {name}"
    subprocess.run([orca_bin, "bot", "tools", "rm", "slack", "--bot", orca_bot, "--json"], capture_output=True)
    res = subprocess.run(
        [orca_bin, "bot", "tools", "add", cmd_str, "--name", "slack", "--bot", orca_bot, "--json"],
        capture_output=True, text=True, check=True,
    )
    print(f"registered MCP tool 'slack' on bot:{orca_bot}")
PY
