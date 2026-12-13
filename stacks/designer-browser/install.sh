#!/usr/bin/env bash
# Runs ON australia-dev (apply.sh): a headless browser for the loop's designer role (Rick 2026-11-19, #leads: a design
# step whose designer is DeepSeek at highest thinking and makes PNG + clickable HTML mockups). Microsoft's Playwright
# MCP server with headless Chromium, the same image and settings tasmania's dsh-browser used (stack dsh, removed 2026-12-01).
# - Listens on 127.0.0.1:8931 only (host network): the loop's dsh, running on this host behind without-keys.sh (bwrap that
#   keeps the network), reaches it with the dsh row `mcp-browser` (transport streamable-http, url http://127.0.0.1:8931/mcp).
# - Sees GC_RUN_ROOT ($HOME/gc-run/scratchpad of the running user; ground-control-lead 2026-11-19) at the same path, as that user, so a
#   screenshot saved with an absolute path inside the designer's clone lands in that clone, and file:// opens its HTML.
#   A bare filename lands in the container's own folder: the designer saves with absolute paths.
# - Reaches local at https://env-router-local.tail6fa71e.ts.net (measured 2026-11-19); no saved logins, nothing kept
#   between restarts (--isolated).
# The image comes through the lab's MCR cache (stack package-proxy, australia:5008), pinned by digest: v0.0.83, built 2026-10-09.
set -euo pipefail
cd "$(dirname "$0")"
IMG=australia.tail6fa71e.ts.net:5008/playwright/mcp@sha256:690763cbb437ee7233f538a953bb5390bf03791eb5c965b471e59d17a6132fcb
RUNS=$HOME/gc-run/scratchpad   # GC_RUN_ROOT of the loop's user (ground-control.service: %h/gc-run/scratchpad)
# The running user's Docker: a user without the docker group (the loop's user ground-control, ground-control#2835) has
# its own rootless Docker (stack lead-users), where root INSIDE the container is that user outside. For rick (docker
# group) nothing changes: same unit, --user <uid>:<gid>.
if [ -z "${DOCKER_HOST:-}" ] && [ -S "/run/user/$(id -u)/docker.sock" ] && ! id -nG | tr ' ' '\n' | grep -qx docker; then
  export DOCKER_HOST=unix:///run/user/$(id -u)/docker.sock
fi
if docker info --format '{{.SecurityOptions}}' 2>/dev/null | grep -q rootless; then CONTAINER_USER=0:0; else CONTAINER_USER=$(id -u):$(id -g); fi
ENVLINE=; [ -n "${DOCKER_HOST:-}" ] && ENVLINE="Environment=DOCKER_HOST=$DOCKER_HOST"$'\n'   # unit unchanged for rick
install -d -m 755 "$HOME/.config/systemd/user"
docker image inspect "$IMG" >/dev/null 2>&1 || docker pull -q "$IMG" >/dev/null
cat > "$HOME/.config/systemd/user/designer-browser.service" <<UNIT
# Managed by the homelab repo (stack designer-browser); do not edit by hand.
[Unit]
Description=Headless browser (Playwright MCP) for the loop's designer role (homelab designer-browser)
[Service]
${ENVLINE}ExecStartPre=-/usr/bin/docker rm -f designer-browser
ExecStart=/usr/bin/docker run --rm --name designer-browser --network host --init --user $CONTAINER_USER \\
  --cap-drop ALL --security-opt no-new-privileges --memory 2g --shm-size 1g \\
  -v $RUNS:$RUNS -w $RUNS \\
  $IMG --host 127.0.0.1 --port 8931 --allowed-hosts 127.0.0.1:8931,localhost:8931 --isolated \\
  --viewport-size 1280,900 --output-dir $RUNS/.playwright-mcp --allow-unrestricted-file-access
ExecStop=/usr/bin/docker stop designer-browser
Restart=always
RestartSec=5
[Install]
WantedBy=default.target
UNIT
systemctl --user daemon-reload
systemctl --user enable designer-browser.service >/dev/null 2>&1
h=$(sha256sum < "$HOME/.config/systemd/user/designer-browser.service" | cut -c1-16)
st=$HOME/.local/state/designer-browser; install -d -m 755 "$st"
if [ "$(cat "$st/.applied" 2>/dev/null)" != "$h" ] || ! systemctl --user is-active -q designer-browser.service; then
  systemctl --user restart designer-browser.service; echo "$h" > "$st/.applied"
fi
sleep 4; systemctl --user is-active designer-browser.service
