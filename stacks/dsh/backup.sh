#!/usr/bin/env bash
# Nightly backup of the dsh harness to greenland (run as root by homelab-backup-dsh.timer): chats and settings
# state (dsh-home), workspaces (documents, general) and the stack's tailnet identity. Newest 7 nights kept, hard-linked.
set -euo pipefail
cd "$(dirname "$0")"
REPO=$(cd ../.. && pwd)
SSH="ssh -F $REPO/hosts/tasmania/ssh_config -i /home/rick/.ssh/id_ed25519_homelab -o UserKnownHostsFile=$REPO/hosts/tasmania/known_hosts"
DEST=/data/backups/homelab/dsh
NIGHT=$(date -u +%Y-%m-%dT%H%MZ)
VOL=/var/lib/docker/volumes
STAGE=$(mktemp -d /var/tmp/dsh-backup.XXXX); trap 'rm -rf "$STAGE"' EXIT
for v in dsh-home documents general tailscale-state; do cp -a "$VOL/dsh_$v/_data" "$STAGE/$v"; done
git -c safe.directory="$REPO" -C "$REPO" rev-parse HEAD > "$STAGE/repo-commit"
prev=$($SSH greenland "ls -1d $DEST/*/ 2>/dev/null | tail -1" || true)
$SSH greenland "mkdir -p $DEST/.incoming-$NIGHT"
rsync -a --delete -e "$SSH" ${prev:+--link-dest="$prev"} "$STAGE/" "greenland:$DEST/.incoming-$NIGHT/"
$SSH greenland "mv $DEST/.incoming-$NIGHT $DEST/$NIGHT && ls -1d $DEST/*/ | head -n -7 | xargs -r rm -rf"
echo "backup $NIGHT sent to greenland:$DEST/$NIGHT"
