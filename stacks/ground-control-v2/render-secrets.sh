#!/usr/bin/env bash
# secrets/ (mode 600, lab-lead) for the units' LoadCredential=; systemd reads them as root, so the ground-control user
# never sees this folder. The App key is the one LiteLLM's GitHub MCP already uses (stacks/litellm, one copy in sops).
set -euo pipefail
cd "$(dirname "$0")"
install -d -m 700 secrets
umask 077
sops decrypt --extract '["github_app_private_key"]' ../litellm/secrets.sops.yaml > secrets/github-app.pem
sops decrypt --extract '["litellm_key"]' secrets.sops.yaml > secrets/litellm.key
# Brief standards check (v2#129/#131): its own key, alias ground-control-v2-brief-check, gpt-6.2-sol only (2026-12-18)
sops decrypt --extract '["brief_check_key"]' secrets.sops.yaml > secrets/brief-check.key
sops decrypt --extract '["lead_tools_token"]' secrets.sops.yaml > secrets/lead-tools.token
# Control token (/api/control/*, resume, the updater), separate from lead-tools (/mcp, /api/leads/*) since 2026-12-14
sops decrypt --extract '["admin_token"]' secrets.sops.yaml > secrets/admin.token
# #loop-alerts incoming webhook (the watcher app's, as v1, runner-watch and backup-agent use)
sops decrypt --extract '["watcher_leads_webhook"]' ../lead-channel/secrets.sops.yaml > secrets/slack-webhook
