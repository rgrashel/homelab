#!/usr/bin/env bash
# Runs ON australia (apply.sh). The shared "local" Docker engine for shirelto's local deploys (#leads plan, 2026-11-11):
# a ROOTLESS dockerd running as the ordinary user `localdeploy`, so a CI job that drives it gets that user's rights,
# never root on australia. australia's main Docker (engine, runners, monitoring) is not touched or restarted.
#   socket   /srv/local-docker/docker.sock   (mounted into the CI runners at /run/local-docker; group localdeploy)
#   state    /srv/local-state                 (Terraform state shared by the 3 runners, uid 1001 = runner user)
#   limits   the whole localdeploy user: 8 CPUs, 8 GB (systemd user slice), so local never starves the engine or VMs
#   app      published ports appear on australia's own addresses (the app uses 18080)
set -euo pipefail
cd "$(dirname "$0")"
U=localdeploy SUBID=231072   # subordinate ids after rick (100000+) and kiosk (165536+)

sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq uidmap slirp4netns >/dev/null
# AppArmor: Ubuntu 26.04 ships /etc/apparmor.d/rootlesskit (userns + exec), which is what rootless mode needs. Do NOT
# add Docker's older usr.bin.rootlesskit profile: on 26.04 it shadows the stock one and rootlesskit fails with
# "fork/exec /proc/self/exe: permission denied" (seen 2026-11-11).
[ -f /etc/apparmor.d/rootlesskit ] || { echo "no stock AppArmor profile for rootlesskit on this host"; exit 1; }
if [ -f /etc/apparmor.d/usr.bin.rootlesskit ] && grep -q "homelab stack local-docker" /etc/apparmor.d/usr.bin.rootlesskit; then
  sudo apparmor_parser -R /etc/apparmor.d/usr.bin.rootlesskit && sudo rm /etc/apparmor.d/usr.bin.rootlesskit
fi

# Fixed uid/gid 951: the CI runners' compose names the group by number (group_add), so it must not depend on install order.
getent group "$U" >/dev/null || sudo groupadd --system --gid 951 "$U"
id "$U" >/dev/null 2>&1 || sudo useradd --system --uid 951 --gid 951 --create-home --home-dir /var/lib/$U --shell /usr/sbin/nologin "$U"
grep -q "^$U:" /etc/subuid || echo "$U:$SUBID:65536" | sudo tee -a /etc/subuid >/dev/null
grep -q "^$U:" /etc/subgid || echo "$U:$SUBID:65536" | sudo tee -a /etc/subgid >/dev/null
uid=$(id -u $U)
sudo install -d -o $U -g $U -m 2750 /srv/local-docker
sudo install -d -o 1001 -g $U -m 2770 /srv/local-state

sudo install -d /etc/systemd/system/user-$uid.slice.d
sudo install -m 644 user-slice-limits.conf /etc/systemd/system/user-$uid.slice.d/50-homelab-limits.conf
sudo systemctl daemon-reload
sudo loginctl enable-linger $U

for d in .config .config/systemd .config/systemd/user; do sudo install -d -o $U -g $U /var/lib/$U/$d; done
sudo install -o $U -g $U -m 644 docker.service /var/lib/$U/.config/systemd/user/docker.service
# Linger starts the user's systemd manager, but not instantly (first apply 2026-11-11: "Transport endpoint is not
# connected"). Start it explicitly and wait until it answers.
sudo systemctl start user@$uid.service
for i in $(seq 1 30); do sudo systemctl --user -M $U@ show-environment >/dev/null 2>&1 && break; sleep 1; done
sudo systemctl --user -M $U@ daemon-reload
sudo systemctl --user -M $U@ enable docker.service >/dev/null 2>&1
sudo systemctl --user -M $U@ restart docker.service
for i in $(seq 1 30); do sudo -u $U DOCKER_HOST=unix:///srv/local-docker/docker.sock docker info >/dev/null 2>&1 && break; sleep 1; done
sudo -u $U DOCKER_HOST=unix:///srv/local-docker/docker.sock docker info --format 'local engine up: docker {{.ServerVersion}}, cgroup v{{.CgroupVersion}}, {{.SecurityOptions}}'
echo "localdeploy gid (the runners' group_add): $(getent group $U | cut -d: -f3)"
