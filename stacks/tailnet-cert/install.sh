#!/usr/bin/env bash
# Runs ON the host (apply.sh): this machine's tailnet TLS certificate in /etc/homelab/tls (tailnet.crt, tailnet.key),
# renewed daily by homelab-tailnet-cert.timer. Used by services that clients reach directly on the tailnet address,
# where tailscale serve can't sit in front: local containers (the CI runners and engines) connect to 100.x on this
# same machine, which never passes through tailscaled's serve listener (seen 2026-11-17). First user: package-proxy's
# image caches (HTTPS so Jib and Docker need no insecure-registry setting).
set -euo pipefail
cd "$(dirname "$0")"
sudo install -m 755 renew.sh /usr/local/sbin/homelab-tailnet-cert
sudo tee /etc/systemd/system/homelab-tailnet-cert.service >/dev/null <<'U'
# Managed by the homelab repo (stack tailnet-cert); do not edit by hand.
[Unit]
Description=Renew this machine's tailnet TLS certificate (homelab tailnet-cert)
After=tailscaled.service docker.service
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/homelab-tailnet-cert
U
sudo tee /etc/systemd/system/homelab-tailnet-cert.timer >/dev/null <<'U'
# Managed by the homelab repo (stack tailnet-cert); do not edit by hand.
[Unit]
Description=Daily tailnet certificate check (homelab tailnet-cert)
[Timer]
OnCalendar=*-*-* 09:20:00 UTC
RandomizedDelaySec=15m
Persistent=true
[Install]
WantedBy=timers.target
U
sudo systemctl daemon-reload
sudo systemctl enable -q --now homelab-tailnet-cert.timer
sudo /usr/local/sbin/homelab-tailnet-cert
