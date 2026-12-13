#!/usr/bin/env bash
# Renders per-bot Slack Socket Mode .env files (mode 600) into secrets/ from SOPS before docker compose starts.
# Reuses stacks/lead-channel/secrets.sops.yaml for bots with secret_source="lead-channel"; uses local
# secrets.sops.yaml for new bots added to this stack.
set -euo pipefail
cd "$(dirname "$0")"

install -d -m 700 secrets "$HOME/.local/state/orca-slack-bridge"
rm -f secrets/*.env

python3 - <<'PY'
import json, os, pathlib, subprocess

cfg = json.loads(pathlib.Path("bots.json").read_text())
for b in cfg.get("bots", []):
    name = b["name"]
    key = name.replace("-", "_")
    src = b.get("secret_source", "local")
    sops_file = "../lead-channel/secrets.sops.yaml" if src == "lead-channel" else "secrets.sops.yaml"
    bot_tok = subprocess.check_output(
        ["sops", "-d", "--extract", f'["slack_bot_{key}"]', sops_file], text=True
    ).strip()
    app_tok = subprocess.check_output(
        ["sops", "-d", "--extract", f'["slack_app_{key}"]', sops_file], text=True
    ).strip()
    out = pathlib.Path("secrets") / f"{name}.env"
    fd = os.open(out, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write(f"SLACK_BOT_TOKEN={bot_tok}\nSLACK_APP_TOKEN={app_tok}\n")
    files_dir = b.get("files_dir")
    if files_dir:
        for sub in ("", "in", "out"):
            os.makedirs(os.path.join(files_dir, sub), mode=0o700, exist_ok=True)
print("rendered secrets for:", ", ".join(b["name"] for b in cfg.get("bots", [])))
PY
