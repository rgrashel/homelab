#!/usr/bin/env bash
# Runs as lab-lead after render-secrets.sh. Installs the units; the updater timer then deploys the first release
# (GC_TARGET_SHA in config/env) and starts the daemon through the restart in deploy-release.sh.
set -euo pipefail
cd "$(dirname "$0")"
id ground-control >/dev/null 2>&1 || { echo "ground-control-v2: user ground-control missing (apply stack ground-control-user first)"; exit 1; }
for f in github-app.pem litellm.key brief-check.key lead-tools.token admin.token slack-webhook; do [ -s "secrets/$f" ] || { echo "ground-control-v2: secrets/$f missing"; exit 1; }; done
sudo -n /usr/local/sbin/homelab-install-units "$(realpath systemd)"
sudo -n systemctl enable homelab-ground-control-v2.service
sudo -n systemctl start --no-block homelab-ground-control-v2-tools.service
if systemctl is-active -q homelab-ground-control-v2.service; then sudo -n systemctl restart homelab-ground-control-v2.service; fi
echo "ground-control-v2: units installed; tools install started; updater timer $(systemctl is-active homelab-ground-control-v2-updater.timer)"
