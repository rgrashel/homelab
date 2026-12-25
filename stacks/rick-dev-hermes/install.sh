#!/usr/bin/env bash
# Publish Rick's existing Hermes Webapp through Tailscale Serve. Keep the gateway on loopback.
set -euo pipefail
[[ $(hostname -s) == rick-dev ]]
port=9120
name=$(tailscale status --json | jq -er '.Self.DNSName | rtrimstr(".") | select(startswith("rick-dev."))')
address="$name:$port"
backend="http://127.0.0.1:$port"
gateway=(sudo -n systemctl --machine=rick@.host --user)
"${gateway[@]}" is-active --quiet hermes-gateway.service

# No reset or replacement of an unrelated service, even if the port belongs to a TCP forwarder.
route() {
  sudo -n tailscale serve status --json | jq -er --arg addr "$address" --arg port "$port" --arg url "$backend" '
    if .AllowFunnel[$addr] then error("Funnel is enabled for the Webapp address")
    elif .TCP[$port] == null and .Web[$addr] == null then "absent"
    elif .TCP[$port].HTTPS and .Web[$addr].Handlers == {"/":{"Proxy":$url}} then "ready"
    else error("Serve port is already in use") end'
}
route >/dev/null

# Use the installed CLI to preserve the user's configuration and password choices.
# Only the first install creates a password. Keep its delivery copy encrypted for the OS user.
sudo -n -H -u rick env XDG_RUNTIME_DIR="/run/user/$(id -u rick)" python3 - "https://$address" "$port" <<'PY'
import os, pathlib, secrets, subprocess, sys, yaml

os.umask(0o077)
home = pathlib.Path.home()
os.chdir(home)
cli = home / ".local/bin/hermes"
config = home / ".hermes/config.yaml"
url, port = sys.argv[1:]
doc = yaml.safe_load(config.read_text())
web = doc.get("webapp") or {}
if not web.get("enabled") or web.get("host") != "127.0.0.1" or web.get("port") != int(port):
    sys.exit("Expected the existing loopback Hermes Webapp")
if web.get("public_url") not in (None, "", url):
    sys.exit("Hermes already has a different public URL")
auth = (doc.get("dashboard") or {}).get("basic_auth") or {}
if not auth.get("username") or not (auth.get("password_hash") or auth.get("password")):
    folder = config.parent / "webapp"
    delivery = folder / "initial-password.cred"
    if any(auth.values()) or delivery.exists() or (folder / "sign-in-registration.json").exists():
        sys.exit("Existing sign-in setup needs review")
    password = secrets.token_urlsafe(24).encode()
    subprocess.run(["systemd-creds", "encrypt", "--user", "-", delivery], input=password, check=True)
    subprocess.run([cli, "webapp", "password", "--username", "rick", "--password-stdin"],
                   input=password + b"\n", stdout=subprocess.DEVNULL, check=True)
if web.get("public_url") != url:
    subprocess.run([cli, "config", "set", "webapp.public_url", url], stdout=subprocess.DEVNULL, check=True)
PY

gated() {
  curl -fsS --max-time 3 -H "Host: $address" "$backend/api/health" 2>/dev/null |
    jq -e '.ok == true and .auth_required == true' >/dev/null
}
if ! gated; then
  "${gateway[@]}" restart hermes-gateway.service
  for _ in {1..45}; do gated && break; sleep 1; done
  gated || { echo "Hermes did not confirm sign-in enforcement" >&2; exit 1; }
fi
if [[ $(route) == absent ]]; then
  sudo -n tailscale serve --bg --https="$port" "$backend" >/dev/null
fi
[[ $(route) == ready ]]
echo "Hermes Webapp available on the tailnet at https://$address/"
