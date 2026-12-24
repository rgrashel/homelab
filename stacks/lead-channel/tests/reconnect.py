"""Exercise old Orca reconnects without Docker, a live Slack socket or tokens."""
from pathlib import Path
import json
import os
import subprocess
import sys
import tempfile

launcher = Path(__file__).resolve().parents[1] / "files/lead-bridge-codex"
home = Path(tempfile.mkdtemp(prefix="lead-reconnect-"))
local = home / ".local/bin"
profile = home / ".codex/lab-lead.config.toml"
mcp = home / ".config/lead-channel/mcp"
for path in (local, profile.parent, mcp):
    path.mkdir(parents=True)
env = {"HOME": str(home), "PATH": str(local) + os.pathsep + "/usr/bin:/bin"}
for name, body in (("docker", 'if [ "$1" = ps ]; then echo checked >> "$HOME/ps"; exit 0; fi; echo "$@"'),
                   ("lead-slack", 'echo "client $1 $LEAD_SLACK_PROFILE"')):
    target = local / name
    target.write_text("#!/bin/sh\n" + body + "\n")
    target.chmod(0o700)

def run(lead, *args):
    return subprocess.check_output([sys.executable, launcher, lead, *args], env=env, text=True).strip()

def mode(command):
    profile.write_text(f'[mcp_servers.slack]\ncommand = "{local / command}"\n')

mode("lead-slack")
for _ in range(3):
    assert run("lab-lead") == "client mcp lab-lead"
assert not (home / "ps").exists()
for lead in ("lab-lead", "shirelto-lead"):
    config = {"command": "docker", "args": ["run", "-e", "LEAD_FILES_DIR=/fixture"]}
    (mcp / (lead + ".json")).write_text(json.dumps({"mcpServers": {"slack": config}}))
assert "LEAD_SCOPED_REPLIES=1" in run("lab-lead", "--background")
assert "LEAD_INBOX=/fixture/inbox" in run("shirelto-lead")
profile = home / ".codex/shirelto-lead.config.toml"
mode("lead-slack")
assert run("shirelto-lead") == "client mcp shirelto-lead"
args = run("shirelto-lead", "--background")
assert "--name lead-slack-shirelto-lead" in args
assert "LEAD_INBOX=/logs/shirelto-lead-inbox" in args
assert "LEAD_SCOPED_REPLIES=1" in args and "lab-lead" not in args
mode("lead-bridge-codex")
assert "LEAD_INBOX=/fixture/inbox" in run("shirelto-lead")
profile = home / ".codex/lab-lead.config.toml"
mode("lead-bridge-codex")
assert "LEAD_INBOX=/fixture/inbox" in run("lab-lead")
assert len((home / "ps").read_text().splitlines()) == 5
print("PASS: legacy reconnects cannot launch a second receiver, service startup, other profile and rollback")
