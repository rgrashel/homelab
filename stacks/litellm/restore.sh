#!/usr/bin/env bash
# Restore LiteLLM from a greenland backup (or from a local directory with the same layout) into this machine.
#   Usage (as root):  restore.sh                 list the nights on greenland
#                     restore.sh <night|/path>   restore it, then run ../../apply.sh litellm
# Stops the stack, refills the volumes, loads the database dump into a fresh PostgreSQL.
# The restored tailscale-state carries the "litellm" tailnet identity: stop the old machine's stack first.
set -euo pipefail
cd "$(dirname "$0")"
REPO=$(cd ../.. && pwd)
SSH="ssh -F $REPO/hosts/tasmania/ssh_config -i /home/rick/.ssh/id_ed25519_homelab -o UserKnownHostsFile=$REPO/hosts/tasmania/known_hosts"
SRC_HOST=greenland
SRC=/data/backups/homelab/litellm
if [ $# -eq 0 ]; then $SSH $SRC_HOST "ls -1 $SRC"; exit 0; fi
case $1 in
  /*) from=$1/ ;;
  *)  from=$(mktemp -d /var/tmp/litellm-restore.XXXX)/; rsync -a -e "$SSH" "$SRC_HOST:$SRC/$1/" "$from" ;;
esac
[ -s secrets/postgres.env ] || { echo "run ./render-secrets.sh as rick first (root has no age key)"; exit 1; }
docker compose down
VOL=/var/lib/docker/volumes
docker volume rm litellm_postgres-data >/dev/null 2>&1 || true
docker compose create >/dev/null
for v in tailscale-state; do
  [ -d "$from$v" ] && rsync -a --delete --numeric-ids "$from$v/" "$VOL/litellm_$v/_data/"
done
docker compose up -d postgres
until docker exec litellm-postgres pg_isready -U litellm -d litellm >/dev/null 2>&1; do sleep 1; done
docker exec -i litellm-postgres pg_restore -U litellm -d litellm --no-owner --exit-on-error < "${from}litellm.pgdump"
echo "restored from $from. Now: ../../apply.sh litellm"
