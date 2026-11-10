#!/usr/bin/env bash
# Nightly backup of SearXNG's tailnet identity to greenland (run as root by homelab-backup-searxng.timer).
# Settings are in git (secrets in sops); the cache is disposable.
set -euo pipefail
cd "$(dirname "$0")"
REPO=$(cd ../.. && pwd)
SSH="ssh -F $REPO/hosts/tasmania/ssh_config -i /home/rick/.ssh/id_ed25519_homelab -o UserKnownHostsFile=$REPO/hosts/tasmania/known_hosts"
DEST=/data/backups/homelab/searxng
NIGHT=$(date -u +%Y-%m-%dT%H%MZ)
STAGE=$(mktemp -d /var/tmp/searxng-backup.XXXX); trap 'rm -rf "$STAGE"' EXIT
cp -a /var/lib/docker/volumes/searxng_tailscale-state/_data "$STAGE/tailscale-state"
git -c safe.directory="$REPO" -C "$REPO" rev-parse HEAD > "$STAGE/repo-commit"
$SSH greenland "mkdir -p $DEST"
rsync -a -e "$SSH" "$STAGE/" "greenland:$DEST/$NIGHT/"
$SSH greenland "ls -1d $DEST/*/ | head -n -7 | xargs -r rm -rf"
echo "backup $NIGHT sent to greenland:$DEST/$NIGHT"
