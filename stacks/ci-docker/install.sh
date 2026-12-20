#!/usr/bin/env bash
# REMOVAL (2026-12-20): Rick stopped the integration-test rollout and asked to "get rid of those stacks" (#leads).
# Runs ON australia (apply.sh) once, then the stack folder is deleted. Removes engines 1-4 and everything install.sh
# made: the cidockN users and their homes (engine data, 8.5 GB each), sub-ids, slice limits, /srv/ci-docker and the
# wipe helper. Leaves uidmap/slirp4netns installed (stack local-docker needs them).
set -euo pipefail
for N in 1 2 3 4; do
  U=cidock$N ID=$((960 + N))
  if id "$U" >/dev/null 2>&1; then
    sudo systemctl --user -M $U@ disable --now docker.service >/dev/null 2>&1 || true
    sudo loginctl disable-linger $U
    sudo systemctl stop user@$ID.service || true
    sudo pkill -u $U || true            # by user id, only that engine's own processes
    sleep 2
    sudo userdel -r $U 2>/dev/null || sudo userdel $U
  fi
  getent group "$U" >/dev/null && sudo groupdel "$U"
  [ -d /var/lib/$U ] && sudo rm -rf --one-file-system -- "/var/lib/$U"
  sudo sed -i "/^$U:/d" /etc/subuid /etc/subgid
  sudo rm -f -- /etc/systemd/system/user-$ID.slice.d/50-homelab-limits.conf
  [ -d /etc/systemd/system/user-$ID.slice.d ] && sudo rmdir -- /etc/systemd/system/user-$ID.slice.d
  echo "engine $N removed"
done
sudo rm -rf --one-file-system -- /srv/ci-docker
sudo rm -f -- /usr/local/sbin/ci-docker-wipe
sudo systemctl daemon-reload
echo "ci-docker removed: users $(getent passwd | grep -c '^cidock' || true), /srv/ci-docker $( [ -e /srv/ci-docker ] && echo present || echo gone)"
