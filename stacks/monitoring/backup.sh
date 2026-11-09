#!/usr/bin/env bash
# Nightly backup of the monitoring stack's data to greenland (run as root by homelab-backup-monitoring.timer).
#   Prometheus: TSDB snapshot (admin API), Grafana and Loki: their volumes, Tailscale: the stack's tailnet identity.
# Each night is a directory on greenland; unchanged files are hard links to the previous night (rsync --link-dest),
# so seven nights cost little more than one. Keeps the newest 7.
# Restore: restore.sh <night> on the new machine (see README).
set -euo pipefail
cd "$(dirname "$0")"
REPO=$(cd ../.. && pwd)
SSH="ssh -F $REPO/hosts/tasmania/ssh_config -i /home/rick/.ssh/id_ed25519_homelab -o UserKnownHostsFile=$REPO/hosts/tasmania/known_hosts"
DEST_HOST=greenland
DEST=/data/backups/homelab/monitoring
NIGHT=$(date -u +%Y-%m-%dT%H%MZ)
VOL=/var/lib/docker/volumes
STAGE=$(mktemp -d /var/tmp/monitoring-backup.XXXX)
trap 'rm -rf "$STAGE"; docker compose unpause grafana loki >/dev/null 2>&1 || true' EXIT

# Prometheus: consistent snapshot (hard links inside the data volume), then copy it out.
snap=$(curl -fsS -X POST "127.0.0.1:9090/api/v1/admin/tsdb/snapshot?skip_head=false" | python3 -c 'import json,sys;print(json.load(sys.stdin)["data"]["name"])')
mkdir -p "$STAGE/prometheus"
mv "$VOL/monitoring_prometheus-data/_data/snapshots/$snap" "$STAGE/prometheus/snapshot"

# Grafana and Loki: pause them for the copy so their files are consistent (a few seconds).
docker compose pause grafana loki >/dev/null
cp -a "$VOL/monitoring_grafana-data/_data" "$STAGE/grafana"
cp -a "$VOL/monitoring_loki-data/_data" "$STAGE/loki"
docker compose unpause grafana loki >/dev/null
cp -a "$VOL/monitoring_tailscale-state/_data" "$STAGE/tailscale-state"
git -c safe.directory="$REPO" -C "$REPO" rev-parse HEAD > "$STAGE/repo-commit"
# The whole repo (history, encrypted secrets) as one file, until it has an off-site home: git clone homelab.bundle
git -c safe.directory="$REPO" -C "$REPO" bundle create "$STAGE/homelab.bundle" --all 2>/dev/null

prev=$($SSH $DEST_HOST "ls -1d $DEST/*/ 2>/dev/null | tail -1" || true)
$SSH $DEST_HOST "mkdir -p $DEST/.incoming-$NIGHT"
rsync -a --delete -e "$SSH" ${prev:+--link-dest="$prev"} "$STAGE/" "$DEST_HOST:$DEST/.incoming-$NIGHT/"
$SSH $DEST_HOST "mv $DEST/.incoming-$NIGHT $DEST/$NIGHT && ls -1d $DEST/*/ | head -n -7 | xargs -r rm -rf"
echo "backup $NIGHT: $(du -sh "$STAGE" | cut -f1) staged, sent to $DEST_HOST:$DEST/$NIGHT"
