#!/usr/bin/env bash
# Runs ON the target machine (apply.sh): installs the nightly Kopia backup of this machine.
#   /etc/homelab-backup/{agent.env,client.env}   what to back up / the client password (root-only)
#   /usr/local/lib/homelab-backup/agent.sh        the snapshot script (runs in the pinned Kopia container)
#   /var/lib/homelab-backup/{config,cache}        Kopia client state
#   homelab-backup.timer -> homelab-backup.service (03:30 UTC +/- 30 min); a stack's pre-backup step (database
#   dumps) is /usr/local/lib/homelab-backup/prepare.d/*, run first.
set -euo pipefail
cd "$(dirname "$0")"
IMG=kopia/kopia@sha256:89fd95ee2942880ca00eae964266958a394421ddbdf69bca62e38afc55f5900e   # 0.23.1 (same as the server)
sudo install -d -m 700 /etc/homelab-backup /var/lib/homelab-backup /var/lib/homelab-backup/config /var/lib/homelab-backup/cache
sudo install -d -m 755 /usr/local/lib/homelab-backup /usr/local/lib/homelab-backup/prepare.d
sudo install -m 755 agent.sh /usr/local/lib/homelab-backup/agent.sh
# This machine's pre-backup steps (prepare/<host>/*), and nothing left over from earlier ones.
sudo find /usr/local/lib/homelab-backup/prepare.d -mindepth 1 -delete
# Retired 2026-12-13 on Rick's yes (security initiative): the old per-stack timers ran rick-writable
# /home/rick/homelab/stacks/*/backup.sh as root with rick's SSH key. Kopia covers the same data.
for s in hermes lab litellm monitoring searxng; do
  u=homelab-backup-$s
  if [ -e /etc/systemd/system/$u.timer ] || [ -e /etc/systemd/system/$u.service ]; then
    sudo systemctl disable --now $u.timer >/dev/null 2>&1 || true
    sudo rm -f /etc/systemd/system/$u.timer /etc/systemd/system/$u.service
    sudo systemctl daemon-reload; echo "retired $u"
  fi
done
if [ -d "prepare/$HOMELAB_HOST" ]; then for f in "prepare/$HOMELAB_HOST"/*; do sudo install -m 755 "$f" /usr/local/lib/homelab-backup/prepare.d/; done; fi
# docker --env-file takes values literally (no shell quoting), so strip the quotes the .env files use.
{ sed -E '/^\s*(#|$)/d; s/^([A-Z_]+)="(.*)"$/\1=\2/' .env; echo "HOMELAB_HOST=$HOMELAB_HOST"; } | sudo tee /etc/homelab-backup/agent.env >/dev/null
sudo chmod 600 /etc/homelab-backup/agent.env
if [ -f secrets/client.env ]; then sudo install -m 600 secrets/client.env /etc/homelab-backup/client.env
elif ! sudo test -f /etc/homelab-backup/client.env; then echo "backup-agent: no client password on $HOMELAB_HOST yet (Rick runs backup-agent/add-host.sh)"; fi
sudo install -m 600 secrets/alert_webhook /etc/homelab-backup/alert_webhook; rm -rf secrets
# A failed backup posts to #loop-alerts (2026-12-13: tasmania's backup failed silently for 32 nights).
sudo install -m 755 alert.sh /usr/local/lib/homelab-backup/alert.sh
sudo tee /etc/systemd/system/homelab-backup-alert@.service >/dev/null <<'UNIT'
[Unit]
Description=Post a failed %i to Slack #loop-alerts (homelab repo: stacks/backup-agent)

[Service]
Type=oneshot
ExecStart=/usr/local/lib/homelab-backup/alert.sh %i
UNIT
sudo tee /etc/systemd/system/homelab-backup.service >/dev/null <<UNIT
[Unit]
Description=Nightly Kopia backup of this machine (homelab repo: stacks/backup-agent)
Wants=network-online.target
After=network-online.target docker.service
OnFailure=homelab-backup-alert@%n.service

[Service]
Type=oneshot
ExecStartPre=/bin/sh -c 'for s in /usr/local/lib/homelab-backup/prepare.d/*; do [ -x "\$s" ] || continue; "\$s" || exit 1; done'
ExecStart=/usr/bin/docker run --rm --name homelab-backup --network host --hostname $HOMELAB_HOST \\
  --env-file /etc/homelab-backup/agent.env --env-file /etc/homelab-backup/client.env \\
  -v /var/lib/homelab-backup/config:/app/config -v /var/lib/homelab-backup/cache:/app/cache \\
  -v /usr/local/lib/homelab-backup/agent.sh:/agent.sh:ro -v /:/host:ro \\
  --entrypoint /bin/sh $IMG /agent.sh
UNIT
sudo tee /etc/systemd/system/homelab-backup.timer >/dev/null <<UNIT
[Unit]
Description=Nightly Kopia backup of this machine

[Timer]
OnCalendar=*-*-* 03:30:00 UTC
RandomizedDelaySec=30min
Persistent=true

[Install]
WantedBy=timers.target
UNIT
sudo systemctl daemon-reload
sudo systemctl enable --now homelab-backup.timer >/dev/null 2>&1
docker image inspect "$IMG" >/dev/null 2>&1 || docker pull -q "$IMG" >/dev/null
echo "homelab-backup installed on $HOMELAB_HOST: $(systemctl show homelab-backup.timer -p NextElapseUSecRealtime --value)"
