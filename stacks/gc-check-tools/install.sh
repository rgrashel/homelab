#!/usr/bin/env bash
# Runs ON greenland (with ground-control-v2, since 2026-12-18; was tasmania) as lab-lead (apply.sh). Needs the ground-control user (stack ground-control-user) and uidmap
# (stacks/host-packages). Installs the units, stops the retired rootless dockerd (Rick 2026-12-14), runs setup.sh
# (terraform off PATH + removal of the Docker data and browsers), then the verify.
set -euo pipefail
cd "$(dirname "$0")"
id ground-control >/dev/null 2>&1 || { echo "gc-check-tools: user ground-control missing"; exit 1; }
[ "$(id -u ground-control)" = 2001 ] || { echo "gc-check-tools: ground-control is not uid 2001 (units assume /run/user/2001)"; exit 1; }
for b in /usr/bin/newuidmap; do [ -x "$b" ] || { echo "gc-check-tools: $b missing (apply host-packages)"; exit 1; }; done
grep -q '^ground-control:' /etc/subuid && grep -q '^ground-control:' /etc/subgid || { echo "gc-check-tools: no subuid/subgid for ground-control"; exit 1; }
sudo -n /usr/local/sbin/homelab-install-units "$(realpath systemd)"
# Retired 2026-12-14: homelab-gc-dockerd.service is no longer shipped. homelab-install-units cannot delete unit files,
# so its old file stays in /etc/systemd/system, disabled and stopped (inert).
if systemctl cat homelab-gc-dockerd.service >/dev/null 2>&1; then
  sudo -n systemctl disable homelab-gc-dockerd.service 2>/dev/null || true
  sudo -n systemctl stop homelab-gc-dockerd.service
fi
sudo -n systemctl start homelab-gc-mysql.service
sudo -n systemctl start homelab-gc-check-tools.service
since=$(date -u '+%Y-%m-%d %H:%M:%S')
rc=0; sudo -n systemctl start homelab-gc-check-tools-verify.service || rc=$?
sudo -n journalctl -u homelab-gc-check-tools-verify.service --since "$since" -o cat --no-pager | grep -E '^(PASS|FAIL|verify:)'
exit $rc
