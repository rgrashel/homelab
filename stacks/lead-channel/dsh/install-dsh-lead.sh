#!/usr/bin/env bash
# install-dsh-lead.sh <lead>: called by ../install.sh (on the target host) for a lead with ENGINE_<lead>=dsh. Sets up
# everything the lead's dsh Host needs; never starts or stops a session (same rule as the Claude leads).
#   ~/.local/share/lead-channel/dsh-<DSH_VERSION>/     dsh itself (npm pin + allowed install scripts, as stack loop-dsh)
#   ~/.local/share/lead-channel/dsh/                   slack-lead.mjs, slack-inbox.js (plugin), redirector.js, plugins/
#   ~/.local/share/lead-channel/dsh-home/<lead>/       DSH_HOME: cordis.patch.yml (models, tools, permissions), AGENTS.md
#   ~/.config/lead-channel/<lead>.litellm-key          the lead's LiteLLM model key (DeepSeek only)
#   tailscale serve https://<host>:<DSH_HTTPS>          -> redirector 127.0.0.1:<DSH_PORT+1> -> dsh web 127.0.0.1:<DSH_PORT>
# Env (from install.sh): LEAD_DIR, FILES_DIR, DSH_VERSION, DSH_PORT, DSH_HTTPS, BROWSER_ORIGINS and MOCKUPS_HTTP (optional), NODE_BIN.
set -euo pipefail
lead=${1:?usage: install-dsh-lead.sh <lead>}
cd "$(dirname "$0")"
: "${LEAD_DIR:?}" "${FILES_DIR:?}" "${DSH_VERSION:?}" "${DSH_PORT:?}" "${DSH_HTTPS:?}" "${NODE_BIN:?}"
share=$HOME/.local/share/lead-channel conf=$HOME/.config/lead-channel state=$HOME/.local/state/lead-channel
export PATH="$(dirname "$NODE_BIN"):$PATH"

# dsh, pinned, its four install scripts allowed (npm 11 skips unlisted ones; see stacks/loop-dsh).
d=$share/dsh-$DSH_VERSION
pj=$(python3 -c 'import json,sys; print(json.dumps({"dependencies": {"@deepseek-ai/dsh": sys.argv[1]}, "allowScripts": json.load(open(sys.argv[2]))}, indent=2))' "$DSH_VERSION" "allow-scripts/$DSH_VERSION.json")
have=$("$d/node_modules/.bin/dsh" --version 2>/dev/null || true)
if [ "$have" != "$DSH_VERSION" ] || [ "$(cat "$d/package.json" 2>/dev/null)" != "$pj" ]; then
  mkdir -p "$d"; printf '%s\n' "$pj" > "$d/package.json"
  (cd "$d" && npm install --no-fund --no-audit --omit=dev >/dev/null && npm rebuild >/dev/null)
fi
left=$(cd "$d" && npm install-scripts ls 2>/dev/null | grep -c "^  " || true)
[ "$left" = 0 ] || { echo "dsh lead: $d has $left install script(s) not allowed (npm install-scripts ls)"; exit 1; }

install -d -m 755 "$share/dsh" "$share/dsh/plugins/searxng" "$state"
install -m 644 slack-lead.mjs slack-inbox.js redirector.js "$share/dsh/"
install -m 644 plugins/searxng/index.js "$share/dsh/plugins/searxng/index.js"
install -m 755 lead-session-dsh "$HOME/.local/bin/lead-session-dsh"
install -m 644 lead-inbox@.service "$HOME/.config/systemd/user/lead-inbox@.service"
install -m 600 "../secrets/$lead.litellm-key" "$conf/$lead.litellm-key"

home=$share/dsh-home/$lead
install -d -m 700 "$home"
mem=$LEAD_DIR/memory
install -d "$mem"; [ -f "$mem/MEMORY.md" ] || printf '# Memory index\n' > "$mem/MEMORY.md"
sed -e "s#@LEAD@#$lead#g" -e "s#@FILES@#$FILES_DIR#g" -e "s#@MEM@#$mem#g" -e "s#@MOCKUPS_DIR@#$LEAD_DIR/mockups#g" AGENTS.md.in \
  | if [ -n "${MOCKUPS_HTTP:-}" ]; then sed 's#^@MOCKUPS@ ##'; else sed '/^@MOCKUPS@ /d'; fi > "$home/AGENTS.md"
if git -C "$LEAD_DIR" rev-parse --git-dir >/dev/null 2>&1; then
  ex=$(git -C "$LEAD_DIR" rev-parse --absolute-git-dir)/info/exclude
  grep -qx '/memory/' "$ex" 2>/dev/null || echo '/memory/' >> "$ex"
fi

# The patch: models through LiteLLM (the lead's key), the Slack inbox and tools, GitHub and lead-tools (the lead's -mcp
# key, as the Claude leads), web search through the lab SearXNG, the browser (origins only), Auto review.
umask 077
python3 - "$home/cordis.patch.yml" "$lead" "$LEAD_DIR" "$FILES_DIR" "$share" "$state" "$conf" "$NODE_BIN" "../secrets/$lead.mcp-key" <<'PY'
import json, os, sys
out, lead, lead_dir, files, share, state, conf, node, mcpkey = sys.argv[1:]
q = json.dumps   # JSON strings are valid YAML scalars
rows = [
  {"id": "llm-pi-ai", "name": "@deepseek-ai/dsh-llm-pi-ai", "config": {"providers": {"litellm": {
     "displayName": "LiteLLM (home lab)", "api": "openai-completions", "baseURL": "http://100.101.97.33:4000/v1",
     "apiKeyEnv": "LITELLM_KEY", "compat": {"supportsDeveloperRole": False, "maxTokensField": "max_tokens"}, "reasoning": "high",
     "models": [{"id": "deepseek-v4.1-flash", "name": "DeepSeek V4.1 Flash 1017", "contextWindow": 262144, "maxTokens": 32768,
                 "input": ["text", "image"], "reasoningEfforts": {"low": "low", "high": "high", "max": "max"},
                 "compat": {"thinkingFormat": "deepseek", "supportsReasoningEffort": True}}]}}}},
  {"id": "agent-default-model", "name": "@deepseek-ai/dsh-agent-default-model", "config": {"provider": "litellm", "model": "deepseek-v4.1-flash"}},
  {"id": "web", "config": {"searchProvider": "searxng-local", "fetchProvider": "http"}},
]
ins = [
  {"id": "mcp-slack", "name": "@deepseek-ai/dsh-mcp-client", "config": {"serverName": "slack", "transport": "stdio", "command": node,
   "args": [f"{share}/dsh/slack-lead.mjs", "mcp"], "env": {"LEAD_NAME": lead, "LEAD_ENV_FILE": f"{conf}/{lead}.env",
   "LEAD_STATE": f"{state}/{lead}-inbox", "LEAD_FILES_DIR": files}}},
  {"id": "web-search-searxng", "name": f"{share}/dsh/plugins/searxng/index.js", "config": {"baseURL": "http://100.117.103.64:8080"}},
  {"id": "auto-review", "name": "@deepseek-ai/dsh-experimental-auto-review"},
  # after auto-review: slack-inbox prepends its Slack-tool exemption ahead of auto-review's pre-execute listener
  {"id": "slack-inbox", "name": f"{share}/dsh/slack-inbox.js",
   "config": {"stateDir": f"{state}/{lead}-inbox", "cwd": lead_dir, "title": lead, "preset": "auto", "approval": "never"}},
]
if os.path.exists(mcpkey):
    key = open(mcpkey).read().strip()
    for name, path in (("github", "github"), ("lead-tools", "lead_tools")):
        ins.append({"id": f"mcp-{name}", "name": "@deepseek-ai/dsh-mcp-client", "config": {"serverName": name,
                    "transport": "streamable-http", "url": f"https://llm.lab.shirelto.com/{path}/mcp",
                    "headers": {"x-litellm-api-key": f"Bearer {key}"}, "toolCallTimeoutMs": 120000}})
origins = os.environ.get("BROWSER_ORIGINS", "").strip()
if origins:
    o = os.path.join(files, "out")
    img = "mcr.microsoft.com/playwright/mcp@sha256:690763cbb437ee7233f538a953bb5390bf03791eb5c965b471e59d17a6132fcb"
    ins.append({"id": "mcp-browser", "name": "@deepseek-ai/dsh-mcp-client", "config": {"serverName": "browser", "transport": "stdio",
                "command": "docker", "args": ["run", "-i", "--rm", "--network", "host", "--user", os.environ.get("CONTAINER_USER", f"{os.getuid()}:{os.getgid()}"),
                "-e", "HOME=/tmp", "-w", o, "--shm-size", "1g", "--memory", "2g", "--cap-drop", "ALL", "--security-opt", "no-new-privileges",
                "--label", f"lead-browser={lead}", "-v", f"{o}:{o}", img, "--headless", "--isolated", "--viewport-size", "1280,900",
                "--allowed-origins", origins, "--output-dir", o], "toolCallTimeoutMs": 120000}})
with open(out, "w") as f:
    f.write(f"# {lead}: written by homelab stack lead-channel (dsh/install-dsh-lead.sh) at every apply. Edit there.\n")
    for r in rows: f.write(f"- {q(r)}\n")
    f.write(f"- insert:\n")
    for r in ins: f.write(f"    - {q(r)}\n")
PY
umask 022

# tailscale serve needs sudo: rick has it; a lead's own user (stack lead-users, step 8) does not, and there
# stacks/lead-users/move-lead.sh (run by Rick as root) points the serve config at the new folder.
if id -nG | tr " " "\n" | grep -qx sudo; then   # group check: a failed sudo by a lead user would be logged as an incident
  # The lead's dsh page on the tailnet (https, this host's name, port DSH_HTTPS).
  want="http://127.0.0.1:$((DSH_PORT + 1))"
  have=$(sudo tailscale serve status --json | python3 -c "import json,sys; d=json.load(sys.stdin); w=d.get('Web',{}); print(next((h.get('Proxy','') for k,v in w.items() if k.endswith(':$DSH_HTTPS') for h in v.get('Handlers',{}).values()), ''))")
  [ "$have" = "$want" ] || sudo tailscale serve --bg --https="$DSH_HTTPS" "$want" >/dev/null
  # Mockup preview (Rick 2026-11-25: Slack can't open HTML files): <LEAD_DIR>/mockups served read-only by tailscale serve on
  # this host's tailnet name, port MOCKUPS_HTTP (plain http, tailnet only); the lab's Caddy gives it the name
  # https://mockups.lab.shirelto.com (stacks/lab). Files only: tailscaled serves the folder, no code runs.
  if [ -n "${MOCKUPS_HTTP:-}" ]; then
    install -d "$LEAD_DIR/mockups"
    have=$(sudo tailscale serve status --json | python3 -c "import json,sys; d=json.load(sys.stdin); print(next((h.get('Path','') for k,v in d.get('Web',{}).items() if k.endswith(':$MOCKUPS_HTTP') for h in v.get('Handlers',{}).values()), ''))")
    [ "$have" = "$LEAD_DIR/mockups" ] || sudo tailscale serve --bg --http="$MOCKUPS_HTTP" "$LEAD_DIR/mockups" >/dev/null
  fi
else echo "dsh lead $lead: tailscale serve left as is (no sudo as $(id -un); set by stack lead-users)"; fi
echo "dsh lead $lead: dsh $("$d/node_modules/.bin/dsh" --version), page https://$(tailscale status --self --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["Self"]["DNSName"].rstrip("."))'):$DSH_HTTPS"
