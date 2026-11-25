#!/usr/bin/env bash
# Runs ON australia-dev as rick (apply.sh): the DeepSeek Harness (dsh) versions the Ground Control loop's builder and
# designer can run, each in its own folder ~/.local/share/ground-control/dsh-<version> (package.json pin + npm install),
# side by side, so a version switch is one change to the loop's settings (dsh.install + dsh.version) with no window where
# builders can't start (ground-control-lead's plan, #leads 2026-11-25; Rick: "I want to update the builder also").
# The loop's original install, ~/.local/share/ground-control/dsh (0.2.0-rc.2, set up by hand), is left untouched here;
# removing it later is a separate step on Rick's yes. Never deletes a folder.
set -euo pipefail
cd "$(dirname "$0")"
VERSIONS="0.2.2-rc.5"
export PATH="$(ls -d "$HOME"/.nvm/versions/node/*/bin | sort -V | tail -1):$PATH"
for v in $VERSIONS; do
  d="$HOME/.local/share/ground-control/dsh-$v"
  have=$("$d/node_modules/.bin/dsh" --version 2>/dev/null || true)
  if [ "$have" != "$v" ]; then
    mkdir -p "$d"
  fi
  # npm 11 runs a dependency's install script only when package.json allows it (allowScripts). dsh needs these four:
  # its command-runner spawn helper, node-pty (terminal), koffi (native calls), protobufjs. Listed per version in
  # allow-scripts/<version>.json (from `npm install-scripts ls`); npm rebuild runs them for an existing install too.
  pj=$(python3 -c 'import json,sys; print(json.dumps({"dependencies": {"@deepseek-ai/dsh": sys.argv[1]}, "allowScripts": json.load(open(sys.argv[2]))}, indent=2))' "$v" "allow-scripts/$v.json")
  if [ "$have" != "$v" ] || [ "$(cat "$d/package.json" 2>/dev/null)" != "$pj" ]; then
    printf '%s\n' "$pj" > "$d/package.json"
    (cd "$d" && npm install --no-fund --no-audit --omit=dev >/dev/null && npm rebuild >/dev/null)
  fi
  left=$(cd "$d" && npm install-scripts ls 2>/dev/null | grep -c "^  " || true)
  [ "$left" = 0 ] || { echo "loop-dsh: $d has $left install script(s) not allowed; see npm install-scripts ls"; exit 1; }
  echo "loop-dsh: $d -> dsh $(DSH_TELEMETRY_DISABLED=1 "$d/node_modules/.bin/dsh" --version) (node $(node --version))"
done
