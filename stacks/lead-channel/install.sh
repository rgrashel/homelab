#!/usr/bin/env bash
# Runs ON the target machine (apply.sh): installs the chat bridge for the leads listed in .env (LEADS=...).
# The chat is Slack (since 2026-11-11; Mattermost was removed the same day, its bridge is in git history).
#   ~/.local/share/lead-channel/slack-channel.mjs        the bridge (run in a pinned Node container)
#   ~/.config/lead-channel/<lead>.env                     the lead's bot token (600; moved out of secrets/)
#   ~/.config/lead-channel/mcp/<lead>.json                the MCP config Claude Code loads
#   ~/.local/bin/lead-session                             launcher: lead-session <lead> [claude args...]
#   <lead folder>/.slack-files/{in,out}                  attachment exchange (fetch_file saves to in/; attach from out/).
#     Inside the lead's own folder (DIR_<lead>), so the session reads it without a permission prompt (Rick, 2026-11-13);
#     git-ignored locally via .git/info/exclude when the folder is a repository; the bridge deletes files older than a week.
# Logs: ~/.local/state/lead-channel/<lead>.log (no message text, no tokens).
set -euo pipefail
cd "$(dirname "$0")"
. ./.env
IMG=node@sha256:be8204d4bd327363357f532187b752ff62759c31bedf98e9e18fc08c9cbd605c   # node 24.22.1 slim (same as dsh)
# tasmania's lead (lab-lead) runs as the lab-lead user since 2026-12-13 (security initiative step 7): never as rick,
# or a second copy of the same Slack bot would start in rick's account.
if [ "${HOMELAB_HOST:-}" = tasmania ] && [ "$(id -un)" != lab-lead ]; then echo "lead-channel on tasmania: apply as lab-lead"; exit 1; fi
# Each lead is installed only by its own Linux user (security initiative step 8): USER_<lead> in .env names it, and a
# lead without one is still rick's. Applying as one user never touches another user's leads.
all=$LEADS LEADS=""
for l in $all; do k=${l//-/_}; u=USER_$k; [ "${!u:-rick}" = "$(id -un)" ] && LEADS="$LEADS $l"; done
LEADS=${LEADS# }
[ -n "$LEADS" ] || { echo "lead-channel: no leads for user $(id -un) on ${HOMELAB_HOST:-this host} (USER_<lead> in .env)"; exit 1; }
# A lead user's own rootless Docker (stack lead-users): containers run as root INSIDE, which is the lead user outside
# (the lead user's own uid inside would be a sub-uid outside and could not read its own 0700 folders).
if [ -z "${DOCKER_HOST:-}" ] && [ -S "/run/user/$(id -u)/docker.sock" ] && ! id -nG | tr ' ' '\n' | grep -qx docker; then
  export DOCKER_HOST=unix:///run/user/$(id -u)/docker.sock
fi
if docker info --format '{{.SecurityOptions}}' 2>/dev/null | grep -q rootless; then CONTAINER_USER=0:0; else CONTAINER_USER=$(id -u):$(id -g); fi
export CONTAINER_USER
share=$HOME/.local/share/lead-channel conf=$HOME/.config/lead-channel state=$HOME/.local/state/lead-channel
install -d -m 755 "$share" "$HOME/.local/bin" "$state"; install -d -m 700 "$conf" "$conf/mcp"
CHAT=slack
install -m 644 slack-channel.mjs "$share/"; rm -f "$share/mattermost-channel.mjs"
install -m 755 bin/lead-session "$HOME/.local/bin/lead-session"
install -m 755 bin/lead-session-orca "$HOME/.local/bin/lead-session-orca"   # LEAD_UI=orca: the session in an Orca terminal
docker image inspect "$IMG" >/dev/null 2>&1 || docker pull -q "$IMG" >/dev/null
for l in $LEADS; do
  install -m 600 "secrets/$l.env" "$conf/$l.env"
  k=${l//-/_}; d=DIR_$k; [ -n "${!d:-}" ] || { echo "no $d in .env"; exit 1; }
  files=${!d}/.slack-files
  install -d -m 700 "$files" "$files/in" "$files/out"
  if git -C "${!d}" rev-parse --git-dir >/dev/null 2>&1; then
    ex=$(git -C "${!d}" rev-parse --absolute-git-dir)/info/exclude; mkdir -p "$(dirname "$ex")"
    grep -qx '/.slack-files/' "$ex" 2>/dev/null || echo '/.slack-files/' >> "$ex"
  fi
  # SearXNG search tool (SEARXNG_<lead>=1): for a lead whose ~/.claude.json no longer carries it (moved to its own user).
  sx=SEARXNG_$k; searx=""; [ "${!sx:-}" = 1 ] && searx=$HOME/.claude/mcp/searxng-search.mjs
  # the script lives in this stack (files/, copied from the hand-installed one, same sha256): install it if missing
  if [ -n "$searx" ] && [ ! -e "$searx" ]; then install -d -m 755 "$(dirname "$searx")"; install -m 644 files/searxng-search.mjs "$searx"; fi
  nodebin=$(ls -d "$HOME"/.nvm/versions/node/*/bin/node 2>/dev/null | sort -V | tail -1 || true)
  [ -n "$nodebin" ] || nodebin=$(command -v node || true)   # no nvm (rick on rick-dev: /usr/local/bin/node)
  python3 - "$l" "$IMG" "$share" "$conf" "$state" "$CONTAINER_USER" "$CHAT" "secrets/$l.mcp-key" "$files" "$searx" "$nodebin" > "$conf/mcp/$l.json" <<'PY'
import json, sys
lead, img, share, conf, state, ug, chat, mcpkey, files, searx, nodebin = sys.argv[1:]
args = ["run", "-i", "--rm", "--network", "host", "--user", ug, "--read-only", "--cap-drop", "ALL",
        "--security-opt", "no-new-privileges", "--memory", "256m", "--label", f"lead-channel={lead}",
        "-e", f"LEAD_NAME={lead}", "-e", "LEAD_ENV_FILE=/run/lead.env", "-e", f"LEAD_LOG=/logs/{lead}.log",
        "-e", f"LEAD_FILES_DIR={files}", "-v", f"{files}:{files}",   # same path inside and out
        "-v", f"{conf}/{lead}.env:/run/lead.env:ro", "-v", f"{state}:/logs", "-v", f"{share}/{chat}-channel.mjs:/app/{chat}-channel.mjs:ro",
        img, "node", f"/app/{chat}-channel.mjs"]
servers = {chat: {"command": "docker", "args": args}}
# GitHub as ground-control-app, through LiteLLM's MCP gateway, with this lead's own key (only where one exists).
import os
if os.path.exists(mcpkey):
    servers["github"] = {"type": "http", "url": "https://llm.lab.shirelto.com/github/mcp",
                         "headers": {"x-litellm-api-key": "Bearer " + open(mcpkey).read().strip()}}
    # The loop's four checked GitHub actions (ground-control #1954), same key, its own LiteLLM path.
    servers["lead-tools"] = {"type": "http", "url": "https://llm.lab.shirelto.com/lead_tools/mcp",
                             "headers": {"x-litellm-api-key": "Bearer " + open(mcpkey).read().strip()}}
    # Lab Grafana, read-only: Loki logs (local, dev AWS app, lab) and Prometheus (Rick 2026-12-20), same key.
    servers["grafana"] = {"type": "http", "url": "https://llm.lab.shirelto.com/grafana/mcp",
                          "headers": {"x-litellm-api-key": "Bearer " + open(mcpkey).read().strip()}}
if searx:
    if not os.path.exists(searx): sys.exit(f"SEARXNG_{lead}=1 but no {searx}")
    if nodebin:
        servers["searxng"] = {"command": nodebin, "args": [searx], "env": {"SEARXNG_URL": "https://searxng.tail6fa71e.ts.net"}}
    else:   # no node on the host (tasmania's lab-lead): the same node image as the Slack bridge, script mounted read-only
        servers["searxng"] = {"command": "docker", "args": ["run", "-i", "--rm", "--network", "host", "--user", ug, "--read-only",
            "--cap-drop", "ALL", "--security-opt", "no-new-privileges", "--memory", "128m", "--label", f"lead-searxng={lead}",
            "-e", "SEARXNG_URL=https://searxng.tail6fa71e.ts.net", "-v", f"{searx}:/app/searxng-search.mjs:ro",
            img, "node", "/app/searxng-search.mjs"]}
print(json.dumps({"mcpServers": servers}, indent=2))
PY
  chmod 600 "$conf/mcp/$l.json"
  # CODEX_<lead>=1 in .env (Rick 2026-12-20: "I want this to be able to use it as shirelto-lead"): the same lead in Codex,
  # launched manually or by Orca at boot. A Codex profile (~/.codex/<lead>.config.toml, layered on the
  # base config only when -p names it, so other Codex windows and Orca's bots are unchanged) loads the same bridge
  # container through lead-bridge-codex, codex-inbox.mjs (events into the session via `codex queue`), and the lead's
  # LiteLLM MCP tools. Model: CODEX_MODEL_<lead>. The bridge and GitHub/Grafana tools are pre-approved; lead_tools asks.
  cx=CODEX_$k cm=CODEX_MODEL_$k e=ENGINE_$k u=UI_$k
  if [ "${!e:-}" = codex ]; then
    [ "${!u:-}" = orca ] && [ "${!cx:-}" = 1 ] && [ -x "$HOME/.local/bin/codex" ] || {
      echo "ENGINE_$k=codex requires UI_$k=orca, CODEX_$k=1 and an installed Codex CLI"; exit 1
    }
  fi
  if [ "${!cx:-}" = 1 ] && [ -x "$HOME/.local/bin/codex" ]; then
    org=GIT_READ_ORG_$k
    if [ -n "${!org:-}" ]; then
      test -s "secrets/$l.app-ids" && test -r "$HOME/.config/github-apps/ground-control-app.pem" || {
        echo "Missing GitHub App configuration for $l"; exit 1
      }
      install -m 755 files/git-credential-lead-read "$share/git-credential-lead-read"
    fi
    flag=BACKGROUND_$k; bg=${!flag:-0}; reader_node=""
    if [ "$bg" = 1 ]; then
      # Use host-installed Node at the exact path reviewed for this hook.
      case "$l" in
        lab-lead) reader_node=/usr/bin/node ;;
        shirelto-lead) reader_node=/usr/local/bin/node ;;
        *) echo "No reviewed Slack reader for $l"; exit 1 ;;
      esac
      test -s "secrets/$l.litellm-key" || { echo "Missing reader key for $l"; exit 1; }
      "$reader_node" --no-warnings -e 'require("node:sqlite")'
      install -d -m 700 "$share/background" "$HOME/.config/systemd/user"
      install -m 600 "secrets/$l.litellm-key" "$conf/$l.litellm-key"
      install -m 644 background/*.mjs "$share/background/"
      worker=RUN_WORKER_$k
      if [ "${!worker:-0}" = 1 ]; then
        [ "$l" = lab-lead ] && [ "${HOMELAB_HOST:-}" = tasmania ] && [ "${!e:-}" = codex ] && test -s "secrets/$l.worker-key" || {
          echo "Invalid run status worker configuration"; exit 1
        }
        install -m 600 "secrets/$l.worker-key" "$conf/$l.worker-key"
        install -m 644 background/worker.toml "$share/background/"
      fi
      sed -e "s|@LEAD@|$l|g" -e "s|@NODE@|$reader_node|g" lead-slack.service.in > "$HOME/.config/systemd/user/lead-slack-$l.service"
      sed "s|@NODE@|$reader_node|g" bin/lead-slack > "$HOME/.local/bin/lead-slack.tmp"
      chmod 755 "$HOME/.local/bin/lead-slack.tmp"
      mv "$HOME/.local/bin/lead-slack.tmp" "$HOME/.local/bin/lead-slack"
    fi
    install -m 755 files/lead-bridge-codex "$HOME/.local/bin/lead-bridge-codex"
    install -m 644 files/codex-inbox.mjs "$share/codex-inbox.mjs"
    install -m 644 files/codex-session.mjs "$share/codex-session.mjs"
    install -d -m 700 "$HOME/.codex"
    ( umask 077; python3 - "$l" "${!cm:-}" "$HOME" "$share" "$files" "$nodebin" "secrets/$l.mcp-key" "$searx" "files/codex-instructions/$l.md" "${!org:-}" "$bg" "$reader_node" > "$HOME/.codex/$l.config.toml.tmp" ) <<'PY'
import json, os, sys
lead, model, home, share, files, nodebin, mcpkey, searx, instr, org, bg, reader_node = sys.argv[1:]
q = json.dumps
print(f"# Managed by homelab stacks/lead-channel: Codex as {lead} with the Slack bridge. Start: codex -p {lead} (in {os.path.dirname(files)}).")
if model: print(f"model = {q(model)}")
# files/codex-instructions/<lead>.md (lab-lead since 2026-12-22): the lead's standing instructions (who it is, where its
# memory and rules live), what Claude Code gets from its memory index. Developer instructions, so Codex's own stay.
if os.path.exists(instr): print(f"developer_instructions = {q(open(instr).read())}")
# Per-lead defaults go before the generated MCP tables. Codex 0.179.0 refuses --add-dir on resume.
defaults = f"files/codex-instructions/{lead}.toml"
if os.path.isfile(defaults): print(open(defaults).read())
# Session-only settings. The user’s Git config, personal gh login and working tree are unchanged.
env = {}
caches = f"secrets/{lead}.caches"
if os.path.isfile(caches):
    for line in open(caches):
        key, _, value = line.strip().partition("=")
        if key in {"npm_config_registry", "MVNW_REPOURL", "IMAGE_CACHE_DOCKERHUB", "IMAGE_CACHE_MCR", "RIE_CACHE"}:
            env[key] = value
    if not env.get("npm_config_registry"): sys.exit("Missing lab npm cache")
if org:
    import shlex
    app, installation = open(f"secrets/{lead}.app-ids").read().split()
    helper = shlex.join([share + "/git-credential-lead-read", org, app, installation])
    env.update(GIT_CONFIG_GLOBAL="/dev/null", GIT_TERMINAL_PROMPT="0",
               GH_CONFIG_DIR=home + "/.config/lead-channel/gh/" + lead,
               GIT_CONFIG_COUNT="3",
               GIT_CONFIG_KEY_0="credential.https://github.com.helper", GIT_CONFIG_VALUE_0="",
               GIT_CONFIG_KEY_1="credential.https://github.com.useHttpPath", GIT_CONFIG_VALUE_1="true",
               GIT_CONFIG_KEY_2="credential.https://github.com.helper", GIT_CONFIG_VALUE_2=helper)
    print('\n[shell_environment_policy]\nexclude = ["GH_TOKEN", "GITHUB_TOKEN", "GH_ENTERPRISE_TOKEN", "GITHUB_ENTERPRISE_TOKEN"]')
if bg == "1":
    env["LEAD_SLACK_PROFILE"] = lead
if env:
    print("\n[shell_environment_policy.set]")
    for key, value in env.items(): print(f"{key} = {q(value)}")

if bg == "1":
    # Codex hooks/list reports the hash for each reviewed command. An
    # unexpected path or command must not silently acquire hook trust.
    prefix = "" if lead == "lab-lead" else f"LEAD_SLACK_PROFILE={lead} "
    hook = f"{prefix}{reader_node} --no-warnings {share}/background/pending.mjs"
    trust = {
        "/usr/bin/node --no-warnings /home/lab-lead/.local/share/lead-channel/background/pending.mjs":
            "sha256:5623df6c48bbac02e75ea5788b0c2bcaaa51050fb794d116a1e6ea5c9a520ff4",
        "LEAD_SLACK_PROFILE=shirelto-lead /usr/local/bin/node --no-warnings /home/rick/.local/share/lead-channel/background/pending.mjs":
            "sha256:c4363922fa63293dd1458241dfb67183c760033843b2b468f1f142b65a556371",
    }
    print(f"""
[[hooks.UserPromptSubmit]]
[[hooks.UserPromptSubmit.hooks]]
type = "command"
command = {q(hook)}
timeout = 3
[hooks.state."{home}/.codex/{lead}.config.toml:user_prompt_submit:0:0"]
trusted_hash = {q(trust[hook])}
[mcp_servers.slack]
command = {q(home + '/.local/bin/lead-slack')}
args = ["mcp"]
env = {{ LEAD_SLACK_PROFILE = {q(lead)} }}
startup_timeout_sec = 60
default_tools_approval_mode = "approve"
""")
else:
    print(f"\n[mcp_servers.slack]\ncommand = {q(home + '/.local/bin/lead-bridge-codex')}\nargs = [{q(lead)}]\n"
          'startup_timeout_sec = 60\ndefault_tools_approval_mode = "approve"')
    print(f"\n[mcp_servers.slack_inbox]\ncommand = {q(nodebin)}\nargs = [{q(share + '/codex-inbox.mjs')}]\n"
          f"env = {{ LEAD_NAME = {q(lead)}, LEAD_INBOX = {q(files + '/inbox')} }}")
if os.path.exists(mcpkey):
    h = "{ " + q("x-litellm-api-key") + " = " + q("Bearer " + open(mcpkey).read().strip()) + " }"
    for name, p, approve in (("github", "github", True), ("grafana", "grafana", True), ("lead_tools", "lead_tools", False)):
        print(f"\n[mcp_servers.{name}]\nurl = {q('https://llm.lab.shirelto.com/' + p + '/mcp')}\nhttp_headers = {h}"
              + ('\ndefault_tools_approval_mode = "approve"' if approve else ""))
# Codex merges profile tables with the user's base config. Inherit an existing SearXNG
# server (rick-dev uses HTTP) instead of layering a stdio command over a URL.
import tomllib
base = os.path.join(home, ".codex", "config.toml")
base_servers = {}
if os.path.isfile(base):
    with open(base, "rb") as f:
        base_servers = tomllib.load(f).get("mcp_servers", {})
if searx and nodebin and "searxng" not in base_servers:
    print(f"\n[mcp_servers.searxng]\ncommand = {q(nodebin)}\nargs = [{q(searx)}]\n"
          'env = { SEARXNG_URL = "https://searxng.tail6fa71e.ts.net" }\ndefault_tools_approval_mode = "approve"')
PY
    chmod 600 "$HOME/.codex/$l.config.toml.tmp"; mv "$HOME/.codex/$l.config.toml.tmp" "$HOME/.codex/$l.config.toml"
    # ~/.local/bin/<lead>: one short command to (re)start that Codex session (Rick 2026-12-20, Orca mobile could not
    # copy the long resume line): cd to its folder, resume CODEX_SESSION_<lead> (else a new session) with CODEX_ARGS_<lead>.
    cs=CODEX_SESSION_$k ca=CODEX_ARGS_$k
    { printf '#!/usr/bin/env bash\n# Managed by homelab stacks/lead-channel: start Codex as %s.\ncd %q || exit 1\n' "$l" "$(dirname "$files")"
      if [ -n "${!cs:-}" ]; then printf 'exec %q -p %q resume %q %s "$@"\n' "$HOME/.local/bin/codex" "$l" "${!cs}" "${!ca:-}"
      else printf 'exec %q -p %q %s "$@"\n' "$HOME/.local/bin/codex" "$l" "${!ca:-}"; fi; } > "$HOME/.local/bin/$l.tmp"
    chmod 755 "$HOME/.local/bin/$l.tmp"; mv "$HOME/.local/bin/$l.tmp" "$HOME/.local/bin/$l"
  fi
done
# Session units: lead-session@<lead>.service per lead (folder + flags from .env DIR_<lead>/ARGS_<lead>). Enabled for
# boot, NOT started here: starting one while that lead already runs elsewhere (a herdr pane) would open a second copy
# of the same conversation. Rick starts them once (or the next boot does).
claude=$(ls -d "$HOME"/.nvm/versions/node/*/bin/claude 2>/dev/null | sort -V | tail -1 || true)
[ -n "$claude" ] || claude=$HOME/.local/bin/claude
install -m 755 accept-dev-channels.sh "$share/"
install -d -m 755 "$HOME/.config/systemd/user"; install -d -m 700 "$conf/session"
install -m 644 lead-session@.service "$HOME/.config/systemd/user/lead-session@.service"
# Antigravity (agy) variant of a lead session, side by side with the Claude one (Rick 2026-11-24: replace the
# australia-dev leads with Gemini 4 Neon sessions; ported by Neon, reviewed and changed by lab-lead, agy/). Installed only
# where agy is (stack antigravity-cli); never enabled or started here: a lead switches by stopping lead-session@<lead>
# and starting lead-session-agy@<lead> (same Slack bot, so never both at once), and back the same way.
if [ -x "$HOME/.local/bin/agy" ]; then
  install -m 755 agy/slack-channel-agy.mjs "$share/slack-channel-agy.mjs"
  install -m 755 agy/lead-session-agy "$HOME/.local/bin/lead-session-agy"
  install -m 644 agy/lead-session-agy@.service "$HOME/.config/systemd/user/lead-session-agy@.service"
elif [ -e "$HOME/.config/systemd/user/lead-session-agy@.service" ]; then   # agy removed from this host (australia-dev 2026-12-13)
  for l in $LEADS; do systemctl --user disable --now "lead-session-agy@$l.service" 2>/dev/null || true; rm -f "$conf/session/$l-agy.env"; done
  rm -rf "$share/slack-channel-agy.mjs" "$HOME/.local/bin/lead-session-agy" "$HOME/.config/systemd/user/lead-session-agy@.service" "$conf/agy"
  echo "lead-channel: agy variant removed (no agy here)"
fi
systemctl --user daemon-reload
for l in $LEADS; do k=${l//-/_}; d=DIR_$k a=ARGS_$k e=ENGINE_$k
  [ -n "${!d:-}" ] || { echo "no $d in .env"; exit 1; }
  engine=${!e:-claude}
  printf 'LEAD_DIR=%s\nLEAD_ARGS=%s\nLEAD_ENGINE=%s\nNODE_BIN=%s\nPATH=%s:%s/.local/bin:/usr/local/bin:/usr/bin:/bin\n' "${!d}" "${!a:-}" "$engine" "$(dirname "$claude")/node" "$(dirname "$claude")" "$HOME" > "$conf/session/$l.env"
  worker=RUN_WORKER_$k
  if [ "${!worker:-0}" = 1 ]; then
    printf 'LEAD_RUN_WORKER=1\nLEAD_WORKER_IMAGE=%s\nLEAD_WORKER_USER=%s\n' "$IMG" "$CONTAINER_USER" >> "$conf/session/$l.env"
  fi
  # Host-wide: the session (and its tmux server) inherit it from the unit. Only where the host's .env sets it.
  [ -n "${DOCKER_HOST:-}" ] && printf 'DOCKER_HOST=%s\n' "$DOCKER_HOST" >> "$conf/session/$l.env"
  [ -n "${DISABLE_AUTOUPDATER:-}" ] && printf 'DISABLE_AUTOUPDATER=%s\n' "$DISABLE_AUTOUPDATER" >> "$conf/session/$l.env"
  # UI_<lead>=orca in .env: the session runs in an Orca terminal (bin/lead-session-orca) instead of tmux (Rick 2026-12-16).
  u=UI_$k; printf 'LEAD_UI=%s\n' "${!u:-tmux}" >> "$conf/session/$l.env"
  wake=WAKE_IDLE_$k bg=BACKGROUND_$k cs=CODEX_SESSION_$k
  if [ "${!wake:-0}" = 1 ]; then
    [[ "${!bg:-0}" = 1 && "$engine" = codex && "${!u:-}" = orca && -n "${!cs:-}" ]] || exit 1
    printf 'LEAD_WAKE_THREAD=%s\n' "${!cs}" >> "$conf/session/$l.env"
  fi
  # BIN_<lead>=<dir> in .env: a lead that runs as rick (Rick 2026-12-17) gets its own tools first on PATH, inside its
  # session only: the gh wrapper as ground-control-app (stack lead-as-rick) and git's GitHub logins through it, without
  # touching rick's own gh login or ~/.gitconfig. lead-session sources this file.
  b=BIN_$k; sh_env=$conf/session/$l.shell.env; rm -f "$sh_env"
  if [ -n "${!b:-}" ]; then
    { printf 'PATH=%s:$PATH\n' "${!b}"
      if [ -x "${!b}/gh" ]; then
        printf 'GIT_CONFIG_COUNT=4\n'
        i=0; for h in https://github.com https://gist.github.com; do
          printf 'GIT_CONFIG_KEY_%d=credential.%s.helper\nGIT_CONFIG_VALUE_%d=\n' $i "$h" $i; i=$((i+1))
          printf "GIT_CONFIG_KEY_%d=credential.%s.helper\nGIT_CONFIG_VALUE_%d='!%s/gh auth git-credential'\n" $i "$h" $i "${!b}"; i=$((i+1))
        done
      fi; } > "$sh_env"
  fi
  # REPOS_<lead>="owner/repo ...": cloned to ~/repos/<repo> and added as Orca projects (Rick 2026-12-16).
  r=REPOS_$k; [ -n "${!r:-}" ] && printf 'LEAD_REPOS=%s\n' "${!r}" >> "$conf/session/$l.env"
  # Engine per lead (ENGINE_<lead> in .env): claude (default), codex (Orca) or agy (Antigravity; Rick 2026-11-24 for
  # shirelto-lead). Exactly one of the two units is enabled for boot (same Slack bot: never both). Apply never starts or
  # stops a session; switching a running lead is: stop the old unit, start the new one.
  m=AGY_MODEL_$k
  # The agy variant's settings, for every lead where agy exists (also when it runs on Claude, so a test switch or a
  # rollforward finds them): model, watch folders/hosts, extra allow rules.
  if [ -x "$HOME/.local/bin/agy" ]; then
    wr=WATCH_ROOTS_$k wh=WATCH_HOSTS_$k al=AGY_ALLOW_$k
    { printf 'AGY_MODEL=%s\n' "${!m:-gemini-4-neon-high}"
      [ -n "${!wr:-}" ] && printf 'WATCH_ROOTS=%s\n' "${!wr}"
      [ -n "${!wh:-}" ] && printf 'WATCH_HOSTS=%s\n' "${!wh}"
      bo=BROWSER_ORIGINS_$k; [ -n "${!bo:-}" ] && printf 'BROWSER_ORIGINS=%s\n' "${!bo}"; true; } > "$conf/session/$l-agy.env"
    install -d -m 700 "$conf/agy"
    printf '%s\n' "${!al:-}" | sed 's/ ;; /\n/g' | sed '/^$/d' > "$conf/agy/$l.allow"; chmod 600 "$conf/agy/$l.allow"
  fi
  if [ "$engine" = dsh ]; then
    # DeepSeek Harness lead (Rick 2026-11-25: ui-design-lead; "All leads should have the same pattern and convention"):
    # the same lead-session@ unit (tmux, lead-session -> lead-session-dsh runs its dsh web Host) plus lead-inbox@, its
    # Slack listener. Settings: DSH_VERSION, DSH_PORT_<lead>, DSH_HTTPS_<lead>, BROWSER_ORIGINS_<lead> in .env.
    p=DSH_PORT_$k h=DSH_HTTPS_$k bo=BROWSER_ORIGINS_$k mk=MOCKUPS_HTTP_$k
    printf 'DSH_VERSION=%s\nDSH_PORT=%s\nDSH_PUBLIC_URL=https://%s:%s\n' "${DSH_VERSION:?}" "${!p:?}" \
      "$(tailscale status --self --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["Self"]["DNSName"].rstrip("."))')" "${!h:?}" >> "$conf/session/$l.env"
    DSH_VERSION=$DSH_VERSION LEAD_DIR=${!d} FILES_DIR=${!d}/.slack-files DSH_PORT=${!p} DSH_HTTPS=${!h} BROWSER_ORIGINS=${!bo:-} MOCKUPS_HTTP=${!mk:-} NODE_BIN="$(dirname "$claude")/node" \
      bash dsh/install-dsh-lead.sh "$l"
    systemctl --user daemon-reload
    systemctl --user disable "lead-session-agy@$l.service" 2>/dev/null || true
    systemctl --user enable "lead-session@$l.service" "lead-inbox@$l.service" 2>/dev/null
    echo "lead-session@$l (dsh): enabled ($(systemctl --user is-active "lead-session@$l.service" || true)), lead-inbox@$l ($(systemctl --user is-active "lead-inbox@$l.service" || true)), folder ${!d}"
  elif [ "$engine" = agy ]; then
    [ -x "$HOME/.local/bin/agy" ] || { echo "ENGINE_$k=agy but no agy on this host"; exit 1; }
    systemctl --user disable "lead-session@$l.service" 2>/dev/null || true
    systemctl --user enable "lead-session-agy@$l.service" 2>/dev/null
    [ "$(systemctl --user is-active "lead-session@$l.service" || true)" = active ] && echo "WARNING: lead-session@$l (claude) still runs; stop it before starting lead-session-agy@$l"
    echo "lead-session-agy@$l: enabled, agy model ${!m:-gemini-4-neon-high} ($(systemctl --user is-active "lead-session-agy@$l.service" || true)), folder ${!d}"
  elif [ "$engine" = off ]; then
    # ENGINE_<lead>=off: this lead's sessions here are retired (Rick 2026-12-17: shirelto-lead's role moved to dev-lead,
    # Antigravity as rick). Both units off at boot and stopped; its Slack bot is used by stack dev-lead-slack instead.
    systemctl --user disable --now "lead-session@$l.service" "lead-session-agy@$l.service" 2>/dev/null || true
    echo "lead-session@$l: off ($(systemctl --user is-active "lead-session@$l.service" || true))"
  else
    systemctl --user disable "lead-session-agy@$l.service" 2>/dev/null || true
    systemctl --user enable "lead-session@$l.service" 2>/dev/null
    echo "lead-session@$l: enabled ($(systemctl --user is-active "lead-session@$l.service" || true)), folder ${!d}"
  fi
done
for l in $LEADS; do
  flag=BACKGROUND_${l//-/_}
  if [ "${!flag:-0}" = 1 ]; then
    systemctl --user enable "lead-slack-$l.service"
    echo "Slack service enabled for $l. Start or restart after verifying exclusive bridge ownership."
  elif systemctl --user is-enabled -q "lead-slack-$l.service" 2>/dev/null; then
    systemctl --user disable --now "lead-slack-$l.service"
  fi
done
# tasmania's older lab-lead.service is replaced by lead-session@lab-lead: off at boot from now on (not stopped here,
# it holds the running session; it ends at the next restart).
if [ -f "$HOME/.config/systemd/user/lab-lead.service" ] && systemctl --user is-enabled -q lab-lead.service 2>/dev/null; then
  systemctl --user disable lab-lead.service 2>/dev/null && echo "lab-lead.service disabled (replaced by lead-session@lab-lead)"
fi
# Leads no longer on this machine, or moved to their own user (USER_<lead>), lose their token here.
for f in "$conf"/*.env; do [ -e "$f" ] || continue; l=$(basename "$f" .env); case " $LEADS " in *" $l "*) ;; *) rm -f "$f" "$conf/mcp/$l.json";; esac; done
rm -rf secrets
echo "lead-channel ($CHAT) installed for: $LEADS"
