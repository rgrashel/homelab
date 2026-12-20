#!/usr/bin/env bash
# ExecStartPre of the updater (runs as ground-control): warns in the updater's journal when this stack's pinned
# deploy-release.sh differs from the copy the last deploy installed (current-deploy-release.sh, the deployed commit's
# deploy/deploy-release.sh). Never blocks the updater. Fix a warning by re-vendoring that file into this stack.
pinned=$(sha256sum < "$CREDENTIALS_DIRECTORY/deploy-release.sh" | cut -d' ' -f1)
f=/home/ground-control/.local/share/ground-control-v2/current-deploy-release.sh
[ -r "$f" ] || exit 0
deployed=$(sha256sum < "$f" | cut -d' ' -f1)
[ "$pinned" = "$deployed" ] || echo "WARNING: pinned deploy-release.sh (${pinned:0:16}) differs from the deployed commit's copy (${deployed:0:16}); re-vendor it into homelab stacks/ground-control-v2"
exit 0
