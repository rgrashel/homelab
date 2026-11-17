#!/usr/bin/env bash
# Render the "loop" app's Socket Mode token into secrets/loop.env (mode 600). Called by apply.sh.
# Only the app-level token is needed: slash commands are answered on the socket itself.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf secrets; install -d -m 700 secrets
umask 077
[ -f secrets.sops.yaml ] || { echo "no secrets.sops.yaml yet: Rick runs set-slack-tokens.sh first" >&2; exit 1; }
printf 'SLACK_APP_TOKEN=%s\n' "$(sops decrypt --extract '["slack_app"]' secrets.sops.yaml)" > secrets/loop.env
