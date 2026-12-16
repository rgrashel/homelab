#!/usr/bin/env bash
# The Kopia server password for root@$HOMELAB_HOST (stored with the server's secrets) -> secrets/client.env (600).
set -euo pipefail
cd "$(dirname "$0")"
: "${HOMELAB_HOST:?}"
rm -rf secrets; install -d -m 700 secrets; umask 077
if [ -f "../backup/clients/$HOMELAB_HOST.sops.yaml" ]; then   # hosts added since 2026-12-16 (see backup/post-apply.sh)
  printf 'KOPIA_PASSWORD=%s\n' "$(sops decrypt --extract '["client"]' "../backup/clients/$HOMELAB_HOST.sops.yaml")" > secrets/client.env
else
  printf 'KOPIA_PASSWORD=%s\n' "$(sops decrypt --extract "[\"client_${HOMELAB_HOST//-/_}\"]" ../backup/secrets.sops.yaml)" > secrets/client.env
fi
# The #loop-alerts webhook (the watcher app's, as runner-watch uses) for the failed-backup alert -> secrets/alert_webhook.
sops decrypt --extract '["watcher_leads_webhook"]' ../lead-channel/secrets.sops.yaml > secrets/alert_webhook
