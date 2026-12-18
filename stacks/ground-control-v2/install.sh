#!/usr/bin/env bash
# Runs as lab-lead after render-secrets.sh. Installs the units; the updater timer then deploys the first release
# (GC_TARGET_SHA in config/env) and starts the daemon through the restart in deploy-release.sh.
set -euo pipefail
cd "$(dirname "$0")"
# 2026-12-18 (Rick in #leads, plan agreed): v2 moved tasmania -> greenland for CPU (tasmania's 14 threads were pegged by
# builders' Maven verifies). tasmania stays in HOSTS only so an apply there stops and disables the old units (never
# both hosts: two updaters would act on the same issues). Its data stays until Rick's delete yes.
if [ "$(hostname -s)" = tasmania ]; then
  for u in homelab-ground-control-v2-updater.timer homelab-ground-control-v2.service; do
    sudo -n systemctl disable --now "$u" >/dev/null 2>&1 || true
    sudo -n systemctl reset-failed "$u" >/dev/null 2>&1 || true  # the JVM exits 143 on stop: clear "failed"
  done
  echo "ground-control-v2 (tasmania): retired; daemon $(systemctl is-active homelab-ground-control-v2.service), updater timer $(systemctl is-active homelab-ground-control-v2-updater.timer)"
  exit 0
fi
id ground-control >/dev/null 2>&1 || { echo "ground-control-v2: user ground-control missing (apply stack ground-control-user first)"; exit 1; }
for f in github-app.pem litellm.key brief-check.key lead-tools.token admin.token slack-webhook; do [ -s "secrets/$f" ] || { echo "ground-control-v2: secrets/$f missing"; exit 1; }; done
sudo -n /usr/local/sbin/homelab-install-units "$(realpath systemd)"
sudo -n systemctl enable homelab-ground-control-v2.service
sudo -n systemctl start --no-block homelab-ground-control-v2-tools.service
if systemctl is-active -q homelab-ground-control-v2.service; then sudo -n systemctl restart homelab-ground-control-v2.service
# A host that received a release with its state (the 2026-12-18 move) starts at once instead of waiting for a new main.
elif sudo -n test -e /home/ground-control/.local/share/ground-control-v2/current/quarkus-app/quarkus-run.jar; then sudo -n systemctl start homelab-ground-control-v2.service; fi
echo "ground-control-v2: units installed; tools install started; updater timer $(systemctl is-active homelab-ground-control-v2-updater.timer)"
