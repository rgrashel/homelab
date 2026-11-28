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

# Secrets for shirelto's "Deploy to local", read by the workflow from <state>/local/secrets (shirelto-lead, 2026-11-11).
# Throwaway: the two database passwords are generated once and kept (the local MySQL volume was created with them);
# OIDC: dev's Google client since #669 (dummies before that).
# Owned by the runner user (uid 1001), readable only by it.
S=/srv/local-state/local/secrets
sudo install -d -o 1001 -g $U -m 2770 /srv/local-state/local
sudo install -d -o 1001 -g 1001 -m 700 $S
put() {   # put <file> <value>: create once (never overwrite), owner uid 1001, mode 600
  sudo test -s "$S/$1" && return 0
  printf '%s' "$2" | sudo tee "$S/$1" >/dev/null; sudo chown 1001:1001 "$S/$1"; sudo chmod 600 "$S/$1"
}
put database_master_password "$(openssl rand -hex 24)"
put database_app_password    "$(openssl rand -hex 24)"
# Real values from sops (secrets/, rendered by render-secrets.sh) replace the dummies and are kept in step (#669):
# dev's Google sign-in client, and the Tailscale join key for local's https address. The dummies stay only until
# the real values are in sops.
set_file() {   # set_file <file> <source>: write when different, owner uid 1001, mode 600
  [ -s "$2" ] || return 0
  sudo cmp -s "$2" "$S/$1" 2>/dev/null && return 0
  sudo install -o 1001 -g 1001 -m 600 "$2" "$S/$1" && echo "local secret updated: $1"
}
set_file oidc_client_id     secrets/oidc_client_id
set_file oidc_client_secret secrets/oidc_client_secret
set_file tailscale_authkey  secrets/tailscale_authkey
set_file s3_admin_secret_key secrets/s3_admin_secret_key
set_file s3_app_secret_key   secrets/s3_app_secret_key
set_file s3_test_inbox_writer_secret_key secrets/s3_test_inbox_writer_secret_key
set_file s3_test_inbox_reader_secret_key secrets/s3_test_inbox_reader_secret_key
set_file s3_email_reader_secret_key secrets/s3_email_reader_secret_key
set_file database_readonly_password secrets/database_readonly_password
set_file agent_runner_model_key secrets/agent_runner_model_key
set_file secrets_wrapping_key secrets/secrets_wrapping_key
put oidc_client_id           local-dummy-client-id
put oidc_client_secret       local-dummy-client-secret

sudo install -d /etc/systemd/system/user-$uid.slice.d
sudo install -m 644 user-slice-limits.conf /etc/systemd/system/user-$uid.slice.d/50-homelab-limits.conf
sudo systemctl daemon-reload
sudo loginctl enable-linger $U

for d in .config .config/systemd .config/systemd/user .config/docker; do sudo install -d -o $U -g $U /var/lib/$U/$d; done
# Restart the engine only when its unit or daemon.json changed: a restart stops every local container (local's app + MySQL).
before=$({ sudo cat /var/lib/$U/.config/systemd/user/docker.service /var/lib/$U/.config/docker/daemon.json 2>/dev/null || true; } | sha256sum)   # daemon.json may not exist yet
sudo install -o $U -g $U -m 644 docker.service /var/lib/$U/.config/systemd/user/docker.service
# daemon.json: trusts the local image registry (stack local-registry, plain HTTP on the tailnet address).
# daemon.json dns: Tailscale DNS first so containers resolve lab.shirelto.com (split DNS on the host only); public resolvers after it (2026-11-28, shirelto #1408).
sudo install -o $U -g $U -m 644 daemon.json /var/lib/$U/.config/docker/daemon.json
after=$(sudo cat /var/lib/$U/.config/systemd/user/docker.service /var/lib/$U/.config/docker/daemon.json | sha256sum)
# Linger starts the user's systemd manager, but not instantly (first apply 2026-11-11: "Transport endpoint is not
# connected"). Start it explicitly and wait until it answers.
sudo systemctl start user@$uid.service
for i in $(seq 1 30); do sudo systemctl --user -M $U@ show-environment >/dev/null 2>&1 && break; sleep 1; done
sudo systemctl --user -M $U@ daemon-reload
sudo systemctl --user -M $U@ enable docker.service >/dev/null 2>&1
if [ "$before" != "$after" ] || ! sudo systemctl --user -M $U@ is-active -q docker.service; then
  echo "engine config changed: restarting the local engine"; sudo systemctl --user -M $U@ restart docker.service
fi
for i in $(seq 1 30); do sudo -u $U DOCKER_HOST=unix:///srv/local-docker/docker.sock docker info >/dev/null 2>&1 && break; sleep 1; done
sudo -u $U DOCKER_HOST=unix:///srv/local-docker/docker.sock docker info --format 'local engine up: docker {{.ServerVersion}}, cgroup v{{.CgroupVersion}}, {{.SecurityOptions}}'
echo "localdeploy gid (the runners' group_add): $(getent group $U | cut -d: -f3)"
