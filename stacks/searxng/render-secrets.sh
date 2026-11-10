#!/usr/bin/env bash
# Render settings.yml from settings.template.yml + secrets.sops.yaml into rendered/ (git-ignored), readable only by
# the container's searxng user (uid 977). Called by apply.sh (as rick; uses sudo for the ownership).
set -euo pipefail
cd "$(dirname "$0")"
sk=$(sops decrypt --extract '["secret_key"]' secrets.sops.yaml)
bk=$(sops decrypt --extract '["brave_api_key"]' secrets.sops.yaml)
t=$(mktemp); chmod 600 "$t"
SK="$sk" BK="$bk" python3 -c 'import os,sys; s=open("settings.template.yml").read(); sys.stdout.write(s.replace("@SECRET_KEY@", os.environ["SK"]).replace("@BRAVE_API_KEY@", os.environ["BK"]))' > "$t"
sudo install -d -m 700 -o 977 -g 977 rendered
sudo install -m 600 -o 977 -g 977 "$t" rendered/settings.yml
rm -f "$t"
