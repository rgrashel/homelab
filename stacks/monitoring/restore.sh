#!/usr/bin/env bash
# Restore the monitoring stack's data from a greenland backup into this machine's Docker volumes.
#   Usage (as root, stack stopped):  restore.sh            list the nights available
#                                    restore.sh <night>    restore that night, then run ../../apply.sh monitoring
# The restored tailscale-state gives this machine the stack's tailnet name and address (monitoring); turn the old
# machine's stack off first, or both will claim it.
set -euo pipefail
cd "$(dirname "$0")"
REPO=$(cd ../.. && pwd)
SSH="ssh -F $REPO/hosts/tasmania/ssh_config -i /home/rick/.ssh/id_ed25519_homelab -o UserKnownHostsFile=$REPO/hosts/tasmania/known_hosts"
SRC_HOST=greenland
SRC=/data/backups/homelab/monitoring
if [ $# -eq 0 ]; then $SSH $SRC_HOST "ls -1 $SRC"; exit 0; fi
night=$1
[ -z "$(docker compose ps -q 2>/dev/null)" ] || { echo "stop the stack first: docker compose down"; exit 1; }
docker compose create >/dev/null 2>&1 || true   # creates empty volumes if this is a new machine
VOL=/var/lib/docker/volumes
declare -A VOLUME=([grafana]=monitoring_grafana-data [loki]=monitoring_loki-data [tailscale-state]=monitoring_tailscale-state)
for part in "${!VOLUME[@]}"; do
  rsync -a --delete -e "$SSH" "$SRC_HOST:$SRC/$night/$part/" "$VOL/${VOLUME[$part]}/_data/"
done
rsync -a --delete -e "$SSH" "$SRC_HOST:$SRC/$night/prometheus/snapshot/" "$VOL/monitoring_prometheus-data/_data/"
echo "restored $night (backup made at commit $($SSH $SRC_HOST cat $SRC/$night/repo-commit)). Now: ../../apply.sh monitoring"
