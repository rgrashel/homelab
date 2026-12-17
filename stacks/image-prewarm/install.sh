#!/usr/bin/env bash
# Runs ON rick-dev via apply.sh (lab-lead has full sudo there).
set -euo pipefail
cd "$(dirname "$0")"
command -v skopeo >/dev/null || { echo "skopeo missing"; exit 1; }
for u in systemd/*; do sudo install -o root -g root -m 0644 "$u" /etc/systemd/system/; done
sudo systemctl daemon-reload
sudo systemctl enable --now homelab-image-prewarm.timer >/dev/null
echo "image-prewarm: $(systemctl is-active homelab-image-prewarm.timer)"
