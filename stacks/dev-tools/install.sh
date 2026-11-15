#!/usr/bin/env bash
# Runs ON the host (apply.sh): installs the distro packages listed in ./packages (comments and blank lines ignored).
set -euo pipefail
cd "$(dirname "$0")"
need=""; for p in $(sed 's/#.*//' packages); do dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"; done
if [ -n "$need" ]; then
  sudo apt-get update -qq
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends $need >/dev/null
  echo "dev-tools: installed$need"
fi
echo "dev-tools: $(for p in $(sed 's/#.*//' packages); do printf '%s %s; ' "$p" "$(dpkg-query -W -f='${Version}' "$p")"; done)"
