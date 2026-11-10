#!/usr/bin/env bash
# Runs ON the target (apply.sh). Two guards against containers coming back from a reboot without their network:
#  1. dockerd starts after tailscaled, so ports bound to the Tailscale IP have a chance to exist (wait for the IP).
#  2. docker-guard.timer checks 2 min after boot and every 5 min, and recreates any such compose container (guard.sh).
set -euo pipefail
cd "$(dirname "$0")"
sudo install -D -m 755 guard.sh /usr/local/lib/docker-guard/guard.sh
sudo install -d /etc/systemd/system/docker.service.d
sudo tee /etc/systemd/system/docker.service.d/10-after-tailscale.conf >/dev/null <<'U'
# homelab stack docker-guard: published ports on the Tailscale IP need tailscale0 up first.
[Unit]
Wants=tailscaled.service
After=tailscaled.service
[Service]
ExecStartPre=/bin/sh -c 'for i in $$(seq 1 30); do ip -4 addr show tailscale0 2>/dev/null | grep -q "inet 100[.]" && exit 0; sleep 1; done; echo "tailscale0 has no IP after 30 s; starting docker anyway"'
U
sudo tee /etc/systemd/system/docker-guard.service >/dev/null <<'U'
[Unit]
Description=Restart containers that came up without their network (homelab docker-guard)
After=docker.service
Requires=docker.service
[Service]
Type=oneshot
ExecStart=/usr/local/lib/docker-guard/guard.sh
U
sudo tee /etc/systemd/system/docker-guard.timer >/dev/null <<'U'
[Unit]
Description=docker-guard: 2 min after boot, then every 5 min
[Timer]
OnBootSec=2min
OnUnitActiveSec=5min
[Install]
WantedBy=timers.target
U
sudo systemctl daemon-reload
sudo systemctl enable --now docker-guard.timer
echo "docker-guard installed (docker after tailscaled; guard timer active)"
