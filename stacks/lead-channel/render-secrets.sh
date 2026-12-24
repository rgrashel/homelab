#!/usr/bin/env bash
# Render the bot tokens for the leads that run on $HOMELAB_HOST (env/<host>.env: LEADS=...) into secrets/<lead>.env
# (mode 600). Only that host's leads: a machine never receives another machine's tokens. Called by apply.sh.
set -euo pipefail
cd "$(dirname "$0")"
: "${HOMELAB_HOST:?}"
# And only the leads of the user it is applied as (USER_<lead>, default rick; security initiative step 8): a lead's
# own user never receives another lead's tokens. That user is APPLY_USER for a remote host, else whoever runs apply.sh
# (rick, or lab-lead, whose ssh logins are its own).
me=$(id -un); [ "$HOMELAB_HOST" != "$(hostname)" ] && [ -n "${APPLY_USER:-}" ] && me=$APPLY_USER
. "env/$HOMELAB_HOST.env"
rm -rf secrets; install -d -m 700 secrets
umask 077
x() { sops decrypt --extract "[\"$1\"]" secrets.sops.yaml; }
# Stage the selected profile's nonsecret build settings and App IDs with the other
# per-host inputs. No App key is shipped. lead-as-rick already installs it on rick-dev.
LEADS=$(for l in $LEADS; do u=USER_${l//-/_}; [ "${!u:-rick}" = "$me" ] && printf '%s ' "$l"; done; true)
for l in $LEADS; do k=${l//-/_}
  caches=BUILD_CACHES_$k org=GIT_READ_ORG_$k
  if [ "${!caches:-}" = 1 ]; then install -m 600 ../dev-tools/caches.env "secrets/$l.caches"; fi
  if [ -n "${!org:-}" ]; then
    python3 -I - > "secrets/$l.app-ids" <<'PYAPP'
import yaml
with open("../litellm/config/config.yaml") as f:
    app = yaml.safe_load(f)["mcp_servers"]["github"]["env"]
print(int(app["GITHUB_APP_ID"]), int(app["GITHUB_APP_INSTALLATION_ID"]))
PYAPP
  fi
  printf 'SLACK_BOT_TOKEN=%s\nSLACK_APP_TOKEN=%s\n' "$(x slack_bot_$k)" "$(x slack_app_$k)" > "secrets/$l.env"
  # GitHub through LiteLLM's MCP gateway (pilot 2026-11-11): the lead's own LiteLLM key, granted only the github server.
  if m=$(x litellm_mcp_key_$k 2>/dev/null); then printf '%s' "$m" > "secrets/$l.mcp-key"; else rm -f "secrets/$l.mcp-key"; fi
  worker=RUN_WORKER_$k
  if [ "${!worker:-0}" = 1 ]; then
    [ "$l" = lab-lead ] && [ "$HOMELAB_HOST" = tasmania ] || exit 1
    x "litellm_worker_key_$k" > "secrets/$l.worker-key"
  fi
  # A lead on the DeepSeek Harness also has its own model key (DeepSeek through LiteLLM).
  if m=$(x litellm_key_$k 2>/dev/null); then printf '%s' "$m" > "secrets/$l.litellm-key"; else rm -f "secrets/$l.litellm-key"; fi
done
