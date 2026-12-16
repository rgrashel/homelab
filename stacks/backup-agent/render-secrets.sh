#!/usr/bin/env bash
# The Kopia server password for root@$HOMELAB_HOST (stored with the server's secrets) -> secrets/client.env (600).
set -euo pipefail
cd "$(dirname "$0")"
: "${HOMELAB_HOST:?}"
rm -rf secrets; install -d -m 700 secrets; umask 077
if [ -f "../backup/clients/$HOMELAB_HOST.sops.yaml" ]; then
  # Hosts added since 2026-12-16: Rick-only key. lab-lead cannot decrypt it, so lab-lead's apply leaves the password
  # out and install.sh keeps the one on the machine; Rick puts it there with add-host.sh.
  if p=$(sops decrypt --extract '["client"]' "../backup/clients/$HOMELAB_HOST.sops.yaml" 2>/dev/null); then
    printf 'KOPIA_PASSWORD=%s\n' "$p" > secrets/client.env
  fi
  unset p
else
  printf 'KOPIA_PASSWORD=%s\n' "$(sops decrypt --extract "[\"client_${HOMELAB_HOST//-/_}\"]" ../backup/secrets.sops.yaml)" > secrets/client.env
fi
# The #loop-alerts webhook (the watcher app's, as runner-watch uses) for the failed-backup alert -> secrets/alert_webhook.
sops decrypt --extract '["watcher_leads_webhook"]' ../lead-channel/secrets.sops.yaml > secrets/alert_webhook
