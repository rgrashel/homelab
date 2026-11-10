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
docker exec hermes hermes config get model.default
