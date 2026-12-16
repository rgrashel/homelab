#!/usr/bin/env bash
# Runs ON australia-dev and rick-dev (apply.sh; rick-dev since 2026-12-16, by lab-lead, which has full sudo there), first applied by Rick (it needs full sudo, which lab-lead does not have): one Linux user
# per lead, so the leads stop running as `rick` (security initiative step 8, Rick 2026-12-13: "I just want the homelab
# to be secure and not use my creds everywhere"; agreed in #leads 2026-12-13 by all three leads).
#   users      ui-design-lead 2001, shirelto-lead 2002, ground-control-lead 2003 (fixed ids); home 0750; no sudo;
#              NOT in the docker group (root-equivalent here: it would reach Rick's home again)
#              plus the loop's existing user ground-control 1001 (group ground-control 1002, created 2026-10; ground-control#2835):
#              only its home mode, ssh key, rootless docker and linger are set here; rick stays in group ground-control
#   docker     each user's own rootless dockerd (docker.service, a user unit; socket /run/user/<uid>/docker.sock)
#   ssh        lab-lead's key, from tasmania's tailnet address only, so lab-lead applies the lead's stacks as that user
#   linger     on, so the lead's units run at boot without a login
# Additive: rick's running leads are untouched. Each lead moves later with move-lead.sh (see that file).
set -euo pipefail
cd "$(dirname "$0")"
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq uidmap slirp4netns rootlesskit >/dev/null
[ -f /etc/apparmor.d/rootlesskit ] || { echo "no stock AppArmor profile for rootlesskit"; exit 1; }
sudo apparmor_parser -r /etc/apparmor.d/rootlesskit   # load it now (kernel.apparmor_restrict_unprivileged_userns=1 here)
# put <owner> <mode> <dest>: standard input as a file, through a temp file (australia-dev's install is uutils 0.10.0:
# installing /dev/stdin over an existing file fails with "install: No such file or directory", measured 2026-12-13).
put() { local t; t=$(mktemp); cat > "$t"; sudo install -o "$1" -g "$1" -m "$2" "$t" "$3"; rm -f "$t"; }
H="${HOMELAB_HOST:-$(hostname -s)}"
case "$H" in
  australia-dev)
    SUBID=296608   # sub-ids after rick (100000), ground-control (165536) and lab-lead (231072); 65536 each
    SPECS="ui-design-lead:2001 shirelto-lead:2002 ground-control-lead:2003 ground-control:1001"; CAP="" ;;
  rick-dev)
    # The leads' new home (Rick 2026-12-16, plan "Move leads to rick-dev", step 1). Each lead user is capped so a dev
    # stack cannot crowd out Rick's own work on his VM (16 vCPU / 31 GiB): CAP = CPUQuota MemoryMax per user slice.
    SUBID=231072   # sub-ids after rick (100000) and lab-lead (165536); 65536 each (ui-design-lead retired 2026-12-16: not here)
    SPECS="shirelto-lead:2002 ground-control-lead:2003"; CAP="600% 10G" ;;
  *) echo "lead-users: no lead users for host $H"; exit 1 ;;
esac
i=0
for spec in $SPECS; do
  U=${spec%%:*} id_num=${spec##*:} sub=$((SUBID + i * 65536)); i=$((i + 1))
  [ "$U" = ground-control ] && ! id "$U" >/dev/null 2>&1 && { echo "user ground-control missing: not created here"; exit 1; }
  getent group "$U" >/dev/null || sudo groupadd --gid "$id_num" "$U"
  id "$U" >/dev/null 2>&1 || sudo useradd --uid "$id_num" --gid "$id_num" --create-home --home-dir "/home/$U" --shell /bin/bash "$U"
  sudo chmod 750 "/home/$U"
  grep -q "^$U:" /etc/subuid || echo "$U:$sub:65536" | sudo tee -a /etc/subuid >/dev/null
  grep -q "^$U:" /etc/subgid || echo "$U:$sub:65536" | sudo tee -a /etc/subgid >/dev/null
  id -nG "$U" | tr ' ' '\n' | grep -qx docker && sudo gpasswd -d "$U" docker >/dev/null
  sudo install -d -o "$U" -g "$U" -m 700 "/home/$U/.ssh"
  # keep any other key lines already there (ground-control's home predates this stack)
  { sudo cat "/home/$U/.ssh/authorized_keys" 2>/dev/null | grep -vF "$(cut -d' ' -f2 lab-lead.pub)" || true
    printf 'from="100.111.97.35" %s\n' "$(cat lab-lead.pub)"; } | put "$U" 600 "/home/$U/.ssh/authorized_keys"
  for d in .config .config/systemd .config/systemd/user .config/docker; do sudo install -d -o "$U" -g "$U" "/home/$U/$d"; done
  sudo install -o "$U" -g "$U" -m 644 docker.service "/home/$U/.config/systemd/user/docker.service"
  sudo install -o "$U" -g "$U" -m 644 daemon.json "/home/$U/.config/docker/daemon.json"
  # DOCKER_HOST for login shells and for ssh commands (apply.sh), so `docker` reaches the user's own engine.
  echo "export DOCKER_HOST=unix:///run/user/$id_num/docker.sock" | put "$U" 644 "/home/$U/.docker-host"
  # First line of .bashrc: Ubuntu's .bashrc returns early for non-interactive shells (ssh commands).
  sudo test -f "/home/$U/.bashrc" || put "$U" 644 "/home/$U/.bashrc" < /etc/skel/.bashrc
  sudo grep -qx '. ~/.docker-host' "/home/$U/.bashrc" || sudo sed -i '1i . ~/.docker-host' "/home/$U/.bashrc"
  # Standard lead layout on rick-dev (Rick 2026-12-16): the lead starts in ~/work (lead-channel DIR_<lead>).
  [ "$H" = rick-dev ] && { sudo test -d "/home/$U/work" || sudo install -d -m 700 -o "$U" -g "$U" "/home/$U/work"; }
  # Login shells (Orca's terminals source ~/.profile) get the newest nvm node on PATH, so a new Claude terminal finds
  # claude and node (shirelto-lead 2026-12-16: "claude: command not found"). One managed line, added once.
  if [ "$H" = rick-dev ] && ! sudo grep -q "homelab lead-users: nvm node" "/home/$U/.profile" 2>/dev/null; then
    printf '%s\n' '# homelab lead-users: nvm node on PATH (newest version)' \
      'd=$(ls -d "$HOME"/.nvm/versions/node/*/bin 2>/dev/null | sort -V | tail -1); [ -n "$d" ] && PATH="$d:$PATH"; unset d' \
      | sudo tee -a "/home/$U/.profile" >/dev/null
    sudo chown "$U:$U" "/home/$U/.profile"
  fi
  if [ -n "$CAP" ]; then
    sudo install -d -m 755 "/etc/systemd/system/user-$id_num.slice.d"
    printf '[Slice]\nCPUQuota=%s\nMemoryMax=%s\n' $CAP | put root 644 "/etc/systemd/system/user-$id_num.slice.d/50-lead-cap.conf"
    sudo systemctl daemon-reload
  fi
  sudo loginctl enable-linger "$U"
  sudo systemctl start "user@$id_num.service"
  for t in $(seq 1 30); do sudo systemctl --user -M "$U@" show-environment >/dev/null 2>&1 && break; sleep 1; done
  sudo systemctl --user -M "$U@" daemon-reload
  sudo systemctl --user -M "$U@" enable docker.service >/dev/null 2>&1
  sudo systemctl --user -M "$U@" is-active -q docker.service || sudo systemctl --user -M "$U@" restart docker.service
  ok=no; for t in $(seq 1 30); do sudo -u "$U" DOCKER_HOST="unix:///run/user/$id_num/docker.sock" docker info >/dev/null 2>&1 && { ok=yes; break; }; sleep 1; done
  echo "lead-users: $(id "$U") cap=$(systemctl show "user-$id_num.slice" -p CPUQuotaPerSecUSec -p MemoryMax --value 2>/dev/null | tr '\n' ' ')docker=$ok $(sudo -u "$U" DOCKER_HOST="unix:///run/user/$id_num/docker.sock" docker info --format '{{.SecurityOptions}}' 2>/dev/null | grep -o rootless || true)"
done
