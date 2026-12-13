#!/usr/bin/env bash
# Runs ON australia-dev (apply.sh): installs the /loop responder as a user service next to the board it reads
# (gc-board-web, 127.0.0.1:8765, ground-control-lead's). Runs in the same pinned Node image as the lead-channel bridge,
# read-only, no capabilities, host network (to reach the board on 127.0.0.1).
#   ~/.local/share/loop-command/loop-command.mjs   the responder
#   ~/.config/loop-command/loop.env                the Slack app-level token (600)
#   ~/.config/systemd/user/loop-command.service    the unit
# Logs: ~/.local/state/loop-command/loop-command.log (commands and sizes only, no message text, no tokens).
set -euo pipefail
cd "$(dirname "$0")"
IMG=node@sha256:be8204d4bd327363357f532187b752ff62759c31bedf98e9e18fc08c9cbd605c   # node 24.22.1 slim (same as lead-channel)
# The running user's Docker: a user without the docker group (the loop's user ground-control, ground-control#2835) has
# its own rootless Docker (stack lead-users), where root INSIDE the container is that user outside. For rick (docker
# group) nothing changes: same unit, --user <uid>:<gid>.
if [ -z "${DOCKER_HOST:-}" ] && [ -S "/run/user/$(id -u)/docker.sock" ] && ! id -nG | tr ' ' '\n' | grep -qx docker; then
  export DOCKER_HOST=unix:///run/user/$(id -u)/docker.sock
fi
if docker info --format '{{.SecurityOptions}}' 2>/dev/null | grep -q rootless; then CONTAINER_USER=0:0; else CONTAINER_USER=$(id -u):$(id -g); fi
ENVLINE=; [ -n "${DOCKER_HOST:-}" ] && ENVLINE="Environment=DOCKER_HOST=$DOCKER_HOST"$'\n'   # unit unchanged for rick
share=$HOME/.local/share/loop-command conf=$HOME/.config/loop-command state=$HOME/.local/state/loop-command
install -d -m 755 "$share" "$state" "$HOME/.config/systemd/user"; install -d -m 700 "$conf"
install -m 644 loop-command.mjs "$share/"
install -m 600 secrets/loop.env "$conf/loop.env"; rm -rf secrets
docker image inspect "$IMG" >/dev/null 2>&1 || docker pull -q "$IMG" >/dev/null
cat > "$HOME/.config/systemd/user/loop-command.service" <<EOF
# Managed by the homelab repo (stack loop-command); do not edit by hand.
[Unit]
Description=/loop Slack command: the Ground Control board in Slack (homelab loop-command)
[Service]
${ENVLINE}ExecStartPre=-/usr/bin/docker rm -f loop-command
ExecStart=/usr/bin/docker run --rm --name loop-command --network host --user $CONTAINER_USER --read-only --cap-drop ALL \\
  --security-opt no-new-privileges --memory 128m -e LOOP_ENV_FILE=/run/loop.env -e LOOP_LOG=/logs/loop-command.log \\
  -v $conf/loop.env:/run/loop.env:ro -v $state:/logs -v $share/loop-command.mjs:/app/loop-command.mjs:ro \\
  $IMG node /app/loop-command.mjs
ExecStop=/usr/bin/docker stop loop-command
Restart=always
RestartSec=5
[Install]
WantedBy=default.target
EOF
systemctl --user daemon-reload
systemctl --user enable loop-command.service >/dev/null 2>&1
h=$(cat loop-command.mjs "$conf/loop.env" "$HOME/.config/systemd/user/loop-command.service" | sha256sum | cut -c1-16)
if [ "$(cat "$state/.applied" 2>/dev/null)" != "$h" ] || ! systemctl --user is-active -q loop-command.service; then
  systemctl --user restart loop-command.service; echo "$h" > "$state/.applied"
fi
sleep 3; systemctl --user is-active loop-command.service && tail -2 "$state/loop-command.log" 2>/dev/null || true
