#!/usr/bin/env bash
# Render settings.yml from settings.template.yml + secrets.sops.yaml into rendered/ (git-ignored), readable only by
# the container's searxng user (uid 977). Called by apply.sh. The ownership is set by a one-off root container of the
# stack's own pinned image (no sudo: lab-lead applies it with its docker access, 2026-12-13).
set -euo pipefail
cd "$(dirname "$0")"
sk=$(sops decrypt --extract '["secret_key"]' secrets.sops.yaml)
bk=$(sops decrypt --extract '["brave_api_key"]' secrets.sops.yaml)
t=$(mktemp); chmod 600 "$t"; trap 'rm -f "$t"' EXIT
SK="$sk" BK="$bk" python3 -c 'import os,sys; s=open("settings.template.yml").read(); sys.stdout.write(s.replace("@SECRET_KEY@", os.environ["SK"]).replace("@BRAVE_API_KEY@", os.environ["BK"]))' > "$t"
img=$(sed -nE 's/^ *image: (searxng\/searxng@sha256:[0-9a-f]+).*/\1/p' compose.yaml)
docker run --rm --user 0 --network none --entrypoint sh -v "$PWD:/stack" -v "$t:/in:ro" "$img" \
  -c 'install -d -m 700 -o 977 -g 977 /stack/rendered && install -m 600 -o 977 -g 977 /in /stack/rendered/settings.yml'
rm -f "$t"
