#!/usr/bin/env bash
# Runs as the ground-control user (homelab-ground-control-v2-check.service, started by hand): one tiny call per role,
# with the same gateway settings CliAgentRunner (416cd5a) uses. Prints only each answer and exit code, never credentials.
set -uo pipefail
export PATH=$HOME/.local/bin:$HOME/.npm-global/bin:/usr/bin:/bin
GW=${GROUNDCONTROL_LITELLM_BASE_URL%/}
KEY=$(head -n1 "$CREDENTIALS_DIRECTORY/litellm.key")
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT; cd "$t"
P='Reply with exactly the word ok and nothing else.'

a=$(CLAUDE_CODE_DISABLE_AUTO_MEMORY=1 ANTHROPIC_BASE_URL=$GW ANTHROPIC_CUSTOM_HEADERS="x-litellm-api-key: Bearer $KEY" \
    timeout 180 claude -p --model "$GROUNDCONTROL_ROLE_ARCHITECT_MODEL" "$P" 2>&1 | tail -c 300); echo "architect claude/$GROUNDCONTROL_ROLE_ARCHITECT_MODEL rc=$?: $a"

codex_role() {  # $1 role $2 model
  GC_LITELLM_KEY=$KEY GC_LITELLM_SESSION_ID=gc2-check-$1 timeout 300 codex exec --ephemeral --skip-git-repo-check -s read-only \
    -m "$2" -c model_provider=gclitellm \
    -c "model_providers.gclitellm={name=\"Ground Control via LiteLLM\",base_url=\"$GW/v1\",wire_api=\"responses\",requires_openai_auth=true,supports_websockets=false,env_http_headers={\"x-litellm-api-key\"=\"GC_LITELLM_KEY\",\"x-litellm-session-id\"=\"GC_LITELLM_SESSION_ID\"}}" \
    -o "$t/$1.txt" - <<<"$P" >"$t/$1.log" 2>&1
  rc=$?; echo "$1 codex/$2 rc=$rc: $(head -c 200 "$t/$1.txt" 2>/dev/null) $( [ $rc = 0 ] || grep -iE 'error|unauthor|denied|login' "$t/$1.log" | grep -viE 'sk-|bearer' | tail -3)"
}
codex_role builder "$GROUNDCONTROL_ROLE_BUILDER_MODEL"
codex_role reviewer "$GROUNDCONTROL_ROLE_REVIEWER_MODEL"
