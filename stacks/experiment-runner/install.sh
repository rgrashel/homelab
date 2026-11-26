#!/usr/bin/env bash
# Runs ON greenland as rick (apply.sh): a host for Ground Control loop experiments (Rick 2026-11-26, #leads: "I am good with
# running experiments on greenland, but I think this would require a full setup"; ground-control-lead's split: this stack is
# the machine, gc-work's ab-run.sh is the experiment tooling). Same tools and versions as australia-dev, builds offline
# through australia's package caches (stack package-proxy), models through LiteLLM with this host's own key.
#   /data/experiments                         work disk for runs (greenland's 3.6 TB /data)
#   /data/experiments/host.env                PATH, JAVA_HOME, cache addresses, the LiteLLM address: ab-run.sh sources it
#   ~/.config/experiment-runner/litellm.key   LiteLLM key "experiment-greenland" (anthropic/*, deepseek-v4.1-flash-messages)
# Claude Code is pinned (auto-update off). Rick signs it in once himself (`claude auth login`); nobody copies credentials.
set -euo pipefail
cd "$(dirname "$0")"
NODE=v24.21.0          # same as australia-dev (Claude Code runs on it)
NVM=v0.40.3
CLAUDE_CODE=2.1.331    # same as the arms on australia-dev

need=""; for p in $(sed 's/#.*//' packages); do dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"; done
if [ -n "$need" ]; then sudo apt-get update -qq; sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends $need >/dev/null; echo "experiment-runner: installed$need"; fi

export NVM_DIR="$HOME/.nvm"
# greenland's own ~/.npmrc sets prefix=~/.npm-global (Rick's earlier Claude Code install), which nvm refuses to work with.
# Leave that file alone: nvm and npm here use this stack's npmrc (registry only, australia's cache).
install -d -m 700 "$HOME/.config/experiment-runner"
printf 'registry=http://100.86.175.2:4873/\n' > "$HOME/.config/experiment-runner/npmrc"
export NPM_CONFIG_USERCONFIG="$HOME/.config/experiment-runner/npmrc"
if [ ! -s "$NVM_DIR/nvm.sh" ]; then
  d=$(mktemp -d); git -c advice.detachedHead=false clone -q --depth 1 --branch "$NVM" https://github.com/nvm-sh/nvm.git "$d/nvm"
  mkdir -p "$NVM_DIR"; cp -a "$d/nvm/." "$NVM_DIR/"; rm -rf "$d"
fi
. "$NVM_DIR/nvm.sh"
nvm ls "$NODE" >/dev/null 2>&1 || nvm install "$NODE" >/dev/null
nodebin="$NVM_DIR/versions/node/$NODE/bin"
have=$(PATH=$nodebin:$PATH claude --version 2>/dev/null | awk '{print $1}' || true)
[ "$have" = "$CLAUDE_CODE" ] || PATH=$nodebin:$PATH npm install --global --no-fund --no-audit --allow-scripts=@anthropic-ai/claude-code --registry http://100.86.175.2:4873/ "@anthropic-ai/claude-code@$CLAUDE_CODE" >/dev/null

# Caches: Maven through australia (package-proxy), the Maven wrapper's own download too (MVNW_REPOURL); npm: the npmrc above.
install -d "$HOME/.m2"; install -m 644 maven-settings.xml "$HOME/.m2/settings.xml"
# Claude Code: no auto-update (as on australia-dev: DISABLE_AUTOUPDATER=1).
install -d -m 700 "$HOME/.claude"
python3 - "$HOME/.claude/settings.json" <<'PY'
import json, os, sys
p = sys.argv[1]
s = json.load(open(p)) if os.path.exists(p) else {}
s.setdefault("env", {})["DISABLE_AUTOUPDATER"] = "1"
json.dump(s, open(p, "w"), indent=2)
PY

install -d -m 700 "$HOME/.config/experiment-runner"
install -m 600 secrets/litellm.key "$HOME/.config/experiment-runner/litellm.key"
sudo install -d -o "$(id -u)" -g "$(id -g)" /data/experiments
cat > /data/experiments/host.env <<ENV
# Written by homelab stack experiment-runner. Source it before an experiment run.
export PATH=$nodebin:\$PATH
export JAVA_HOME=/usr/lib/jvm/java-25-openjdk-amd64
export MVNW_REPOURL=http://100.86.175.2:5007/central
export npm_config_registry=http://100.86.175.2:4873/ NPM_CONFIG_USERCONFIG=$HOME/.config/experiment-runner/npmrc
export IMAGE_CACHE_DOCKERHUB=australia.tail6fa71e.ts.net:5006 IMAGE_CACHE_MCR=australia.tail6fa71e.ts.net:5008 RIE_CACHE=australia.tail6fa71e.ts.net:5010
export LITELLM_BASE_URL=http://100.101.97.33:4000
export LITELLM_KEY_FILE=$HOME/.config/experiment-runner/litellm.key
export DISABLE_AUTOUPDATER=1
ENV
echo "experiment-runner: java $(java -version 2>&1 | head -1 | awk '{print $3}'), node $NODE, claude $(PATH=$nodebin:$PATH claude --version 2>/dev/null | awk '{print $1}'), bwrap $(bwrap --version | awk '{print $2}'), /data/experiments $(df -h /data | awk 'NR==2{print $4}') free, litellm $(curl -s -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $(cat "$HOME/.config/experiment-runner/litellm.key")" http://100.101.97.33:4000/v1/models)"
