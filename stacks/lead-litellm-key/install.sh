#!/usr/bin/env bash
# lead-litellm-key: a lead's own LiteLLM key at ~/.config/litellm/litellm.key (mode 600), for its dev stack's agent runs.
#   secrets.sops.yaml litellm_key   LiteLLM key shirelto-lead-rick-dev (deepseek-v4.1-flash only, 120 rpm, 4 parallel),
#                                   read by shirelto's `dev.sh seed`. Rick 2026-12-17, via shirelto-lead.
# Apply as the lead: APPLY_USER=shirelto-lead ./apply.sh lead-litellm-key rick-dev
set -euo pipefail
cd "$(dirname "$0")"
install -d -m 700 "$HOME/.config/litellm"
install -m 600 secrets/litellm.key "$HOME/.config/litellm/litellm.key"
rm -rf secrets
echo "lead-litellm-key: $(id -un) /v1/models $(curl -s -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $(cat "$HOME/.config/litellm/litellm.key")" https://llm.lab.shirelto.com/v1/models)"
