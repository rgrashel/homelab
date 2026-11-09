#!/usr/bin/env bash
# Nightly backup of LiteLLM to greenland (run as root by homelab-backup-litellm.timer):
# a pg_dump of the database (keys, users, spend) plus the stack's tailnet identity.
# Same layout and retention as stacks/monitoring/backup.sh (one directory per night, hard-linked, newest 7 kept).
set -euo pipefail
cd "$(dirname "$0")"
REPO=$(cd ../.. && pwd)
SSH="ssh -F $REPO/hosts/tasmania/ssh_config -i /home/rick/.ssh/id_ed25519_homelab -o UserKnownHostsFile=$REPO/hosts/tasmania/known_hosts"
DEST_HOST=greenland
DEST=/data/backups/homelab/litellm
NIGHT=$(date -u +%Y-%m-%dT%H%MZ)
VOL=/var/lib/docker/volumes
STAGE=$(mktemp -d /var/tmp/litellm-backup.XXXX)
trap 'rm -rf "$STAGE"' EXIT
docker exec litellm-postgres pg_dump -U litellm -d litellm -Fc > "$STAGE/litellm.pgdump"
cp -a "$VOL/litellm_tailscale-state/_data" "$STAGE/tailscale-state"
git -c safe.directory="$REPO" -C "$REPO" rev-parse HEAD > "$STAGE/repo-commit"
prev=$($SSH $DEST_HOST "ls -1d $DEST/*/ 2>/dev/null | tail -1" || true)
$SSH $DEST_HOST "mkdir -p $DEST/.incoming-$NIGHT"
rsync -a --delete -e "$SSH" ${prev:+--link-dest="$prev"} "$STAGE/" "$DEST_HOST:$DEST/.incoming-$NIGHT/"
$SSH $DEST_HOST "mv $DEST/.incoming-$NIGHT $DEST/$NIGHT && ls -1d $DEST/*/ | head -n -7 | xargs -r rm -rf"
echo "backup $NIGHT: $(du -sh "$STAGE" | cut -f1) staged, sent to $DEST_HOST:$DEST/$NIGHT"
