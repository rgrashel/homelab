#!/usr/bin/env bash
# Runs ON australia (apply.sh). Rootless Docker engines for the PR runners (ruling 0992 amendment, prototype approved by
# Rick in #leads 2026-12-19). Same pattern as stack local-docker, but one engine per PR runner and never the deploy engine:
#   user     cidockN (uid/gid 960+N), sub-ids after lab-lead's range
#   socket   /srv/ci-docker/N/docker.sock   group cidockN, mode 660
#   ws       /srv/ci-docker/N/ws            the job's checkout lives here, at the SAME path in the runner, so the engine
#                                           can bind-mount files from it (owner 1001 = runner user, group cidockN)
#   ports    published on 192.168.16.1 (the ci-runner network's gateway) by default: reachable from the runners, not
#            from the tailnet or the LAN
#   limits   8 CPUs, 16 GB per engine (systemd user slice)
# PROTOTYPE: 4 engines (step 2, 4-at-once load test, Rick yes 2026-12-19), no runner uses them yet; tested from
# throwaway containers (see README).
set -euo pipefail
cd "$(dirname "$0")"
ENGINES=${ENGINES:-4}
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq uidmap slirp4netns >/dev/null
[ -f /etc/apparmor.d/rootlesskit ] || { echo "no stock AppArmor profile for rootlesskit on this host"; exit 1; }
for N in $(seq 1 "$ENGINES"); do
  U=cidock$N ID=$((960 + N)) SUBID=$((362144 + (N - 1) * 65536)) DIR=/srv/ci-docker/$N
  getent group "$U" >/dev/null || sudo groupadd --system --gid $ID "$U"
  id "$U" >/dev/null 2>&1 || sudo useradd --system --uid $ID --gid $ID --create-home --home-dir /var/lib/$U --shell /usr/sbin/nologin "$U"
  grep -q "^$U:" /etc/subuid || echo "$U:$SUBID:65536" | sudo tee -a /etc/subuid >/dev/null
  grep -q "^$U:" /etc/subgid || echo "$U:$SUBID:65536" | sudo tee -a /etc/subgid >/dev/null
  sudo install -d -o root -g root -m 755 /srv/ci-docker
  sudo install -d -o $U -g $U -m 2750 $DIR
  sudo install -d -o 1001 -g $U -m 2770 $DIR/ws
  sudo install -d /etc/systemd/system/user-$ID.slice.d
  sudo install -m 644 user-slice-limits.conf /etc/systemd/system/user-$ID.slice.d/50-homelab-limits.conf
  sudo systemctl daemon-reload
  sudo loginctl enable-linger $U
  for d in .config .config/systemd .config/systemd/user .config/docker; do sudo install -d -o $U -g $U /var/lib/$U/$d; done
  before=$({ sudo cat /var/lib/$U/.config/systemd/user/docker.service /var/lib/$U/.config/docker/daemon.json 2>/dev/null || true; } | sha256sum)
  unit=$(mktemp); sed -e "s#@DIR@#$DIR#g" -e "s#@USER@#$U#g" -e "s#runner N#runner $N#" docker.service > "$unit"
  sudo install -o $U -g $U -m 644 "$unit" /var/lib/$U/.config/systemd/user/docker.service; rm -f "$unit"   # not /dev/stdin: fails on re-apply
  sudo install -o $U -g $U -m 644 daemon.json /var/lib/$U/.config/docker/daemon.json
  after=$(sudo cat /var/lib/$U/.config/systemd/user/docker.service /var/lib/$U/.config/docker/daemon.json | sha256sum)
  sudo systemctl start user@$ID.service
  for i in $(seq 1 30); do sudo systemctl --user -M $U@ show-environment >/dev/null 2>&1 && break; sleep 1; done
  sudo systemctl --user -M $U@ daemon-reload
  sudo systemctl --user -M $U@ enable docker.service >/dev/null 2>&1
  if [ "$before" != "$after" ] || ! sudo systemctl --user -M $U@ is-active -q docker.service; then
    echo "engine $N config changed: restarting it"; sudo systemctl --user -M $U@ restart docker.service
  fi
  for i in $(seq 1 30); do sudo -u $U DOCKER_HOST=unix://$DIR/docker.sock docker info >/dev/null 2>&1 && break; sleep 1; done
  sudo -u $U DOCKER_HOST=unix://$DIR/docker.sock docker info --format "engine $N up: docker {{.ServerVersion}}, cgroup v{{.CgroupVersion}}, {{.SecurityOptions}}"
  sudo install -m 755 wipe.sh /usr/local/sbin/ci-docker-wipe
done
