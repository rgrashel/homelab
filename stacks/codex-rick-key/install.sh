#!/usr/bin/env bash
# codex-rick-key: puts the current LiteLLM key (alias rick-dev) into Rick's OWN Codex setup on tasmania:
# /home/rick/.config/litellm/litellm.key and the two x-litellm-api-key headers in /home/rick/.codex/config.toml
# ([model_providers.litellm], [mcp_servers.searxng]). Stack codex-cli does this when Rick applies it himself; lab-lead
# applies as itself on tasmania, so Rick's home is written by the root oneshot unit homelab-codex-rick-key.service
# (Rick 2026-12-20: replace the keys exposed in the quiet-inbox test). Touches nothing else of Rick's; prints no key.
set -euo pipefail
cd "$(dirname "$0")"
[ "${HOMELAB_HOST:-}" = tasmania ] || { echo "codex-rick-key: tasmania only"; exit 0; }
sudo -n /usr/local/sbin/homelab-install-units "$(realpath systemd)"
sudo -n systemctl start homelab-codex-rick-key.service
echo "codex-rick-key: $(systemctl show -p Result --value homelab-codex-rick-key.service)"
