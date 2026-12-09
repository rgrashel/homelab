#!/usr/bin/env bash
# Our Hermes settings, applied by apply.sh after the stack is up (Hermes owns the rest of its config.yaml and may change
# it from its dashboard). Model: the home lab LiteLLM (this stack's own key, from the environment), DeepSeek by default.
set -euo pipefail
h() { docker exec hermes hermes config set "$@" >/dev/null; }
for i in $(seq 1 30); do docker exec hermes hermes config path >/dev/null 2>&1 && break; sleep 2; done
h model.provider custom
h model.base_url http://100.101.97.33:4000/v1          # LiteLLM's tailnet node (this container has no MagicDNS)
h model.api_key '${LITELLM_API_KEY}'                     # expanded by Hermes from secrets/hermes.env
h model.default deepseek-v4.1-flash
h model.context_length 262144
# Thinking level max (= Reasoning Effort 100, the engines' own default; Rick 2026-12-09: "Yes, please"). DeepSeek V4.1 takes
# only low/high/max or 1-100. v1.0.0 sends "medium" when unset (custom providers), LiteLLM returns
# 400, and Hermes retries with thinking OFF (seen 2026-12-09 after the upgrade), so it must be set explicitly.
h agent.reasoning_effort max
# GitHub (Rick 2026-11-23: "give Hermes access to the ground-control Github app"): LiteLLM's GitHub MCP server, which acts
# as ground-control-app, READ-ONLY (repos, issues, pull requests, Actions in the shirelto org). The app's private key stays
# in LiteLLM; Hermes signs with its own LiteLLM key (key "hermes", granted only that MCP server).
h mcp_servers.github.url http://100.101.97.33:4000/github/mcp
h mcp_servers.github.headers.x-litellm-api-key '${LITELLM_API_KEY}'
docker exec hermes hermes config get model.default
