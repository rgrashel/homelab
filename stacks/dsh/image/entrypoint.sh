#!/bin/sh
# dsh web + its token redirector, in one container (stack homelab/stacks/dsh).
set -eu
P="$DSH_HOME/profiles/web"
mkdir -p "$P/plugins"
# The profile skeleton comes from the image; the settings (cordis.patch.yml) come from the repo, read-only.
for f in package.json pnpm-workspace.yaml cordis.yml; do [ -f "$P/$f" ] || cp "/opt/dsh/profile/$f" "$P/$f"; done
rm -rf "$P/plugins/searxng"; cp -r /opt/dsh/profile/plugins/searxng "$P/plugins/searxng"
cp /opt/dsh/config/cordis.patch.yml "$P/cordis.patch.yml"
: > /tmp/dsh-web.log
node /opt/dsh/redirector.js &
dsh web --host 127.0.0.1 --port 3080 --no-open \
  --trusted-host dsh.lab.shirelto.com --trusted-host dsh.lab.shirelto.com:443 2>&1 | tee -a /tmp/dsh-web.log
