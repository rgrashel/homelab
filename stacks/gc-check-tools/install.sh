#!/usr/bin/env bash
# Runs ON tasmania as lab-lead (apply.sh). Needs uidmap + slirp4netns (stacks/host-packages, tasmania.list) and the
# ground-control user and Node (stacks ground-control-user, ground-control-v2). Installs the units, (re)starts
# ground-control's rootless dockerd, fills the tool caches, then runs the end-to-end verify.
set -euo pipefail
cd "$(dirname "$0")"
id ground-control >/dev/null 2>&1 || { echo "gc-check-tools: user ground-control missing"; exit 1; }
[ "$(id -u ground-control)" = 2001 ] || { echo "gc-check-tools: ground-control is not uid 2001 (units assume /run/user/2001)"; exit 1; }
for b in /usr/bin/newuidmap /usr/bin/slirp4netns /usr/bin/dockerd-rootless.sh; do [ -x "$b" ] || { echo "gc-check-tools: $b missing (apply host-packages)"; exit 1; }; done
grep -q '^ground-control:' /etc/subuid && grep -q '^ground-control:' /etc/subgid || { echo "gc-check-tools: no subuid/subgid for ground-control"; exit 1; }
sudo -n /usr/local/sbin/homelab-install-units "$(realpath systemd)"
sudo -n systemctl enable homelab-gc-dockerd.service
sudo -n systemctl restart homelab-gc-dockerd.service
sudo -n systemctl start homelab-gc-check-tools.service
rc=0; sudo -n systemctl start homelab-gc-check-tools-verify.service || rc=$?
since=$(systemctl show -p ExecMainStartTimestamp --value homelab-gc-check-tools-verify.service)
sudo -n journalctl -u homelab-gc-check-tools-verify.service --since "$since" -o cat --no-pager | grep -E '^(PASS|FAIL|verify:)'
exit $rc
