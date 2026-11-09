#!/usr/bin/env bash
# Restore Mattermost from a greenland backup (or from a local directory with the same layout) into this machine.
#   Usage (as root):  restore.sh                 list the nights on greenland
#                     restore.sh <night|/path>   restore it, then run ../../apply.sh mattermost
# Stops the stack, refills the volumes, loads the database dump into a fresh PostgreSQL.
# The restored tailscale-state carries the "mattermost" tailnet identity: stop the old machine's stack first.
set -euo pipefail
cd "$(dirname "$0")"
REPO=$(cd ../.. && pwd)
SSH="ssh -F $REPO/hosts/tasmania/ssh_config -i /home/rick/.ssh/id_ed25519_homelab -o UserKnownHostsFile=$REPO/hosts/tasmania/known_hosts"
SRC_HOST=greenland
SRC=/data/backups/homelab/mattermost
if [ $# -eq 0 ]; then $SSH $SRC_HOST "ls -1 $SRC"; exit 0; fi
case $1 in
  /*) from=$1/ ;;
  *)  from=$(mktemp -d /var/tmp/mattermost-restore.XXXX)/; rsync -a -e "$SSH" "$SRC_HOST:$SRC/$1/" "$from" ;;
esac
[ -s secrets/postgres.env ] || { echo "run ./render-secrets.sh as rick first (root has no age key)"; exit 1; }
docker compose down
VOL=/var/lib/docker/volumes
docker volume rm mattermost_postgres-data >/dev/null 2>&1 || true
docker compose create >/dev/null
for v in config data plugins client-plugins tailscale-state; do
  [ -d "$from$v" ] && rsync -a --delete --numeric-ids "$from$v/" "$VOL/mattermost_$v/_data/"
done
docker compose up -d postgres
until docker exec mattermost-postgres pg_isready -U mmuser -d mattermost >/dev/null 2>&1; do sleep 1; done
docker exec -i mattermost-postgres pg_restore -U mmuser -d mattermost --no-owner --exit-on-error < "${from}mattermost.pgdump"
echo "restored from $from. Now: ../../apply.sh mattermost"
