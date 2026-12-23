#!/usr/bin/env bash
# Runs ON rick-dev as lab-lead (apply.sh): hands ground-control-v2's lead-tools token to dev-lead (Antigravity, running as
# rick here) so it can call https://gc2.lab.shirelto.com/mcp as ground-control-app (Rick 2026-12-14 in #leads: "Yes, you
# can. Knowing ultimately that all leads will need this token eventually."). The token opens only /mcp and /api/leads/*
# (open/edit/check/close briefs and issues, answer/promote stops, hold/release, stop runs, re-run main); not v2's
# control endpoints or updater (admin token, tasmania only). I cannot write rick's home, so the file stays in
# lab-lead's and rick alone gets read access by ACL (home and folder: traverse only); dev-lead copies it into its own
# MCP config. Revoke: rotate lead_tools_token in stacks/ground-control-v2, apply both stacks.
set -euo pipefail
cd "$(dirname "$0")"
[ -s secrets/lead-tools.token ] || { echo "gc2-lead-token: secrets/lead-tools.token missing"; exit 1; }
command -v setfacl >/dev/null || { echo "gc2-lead-token: setfacl missing (apply stacks/host-packages: acl)"; exit 1; }
D="$HOME/handoff"
if ! cmp -s secrets/lead-tools.token "$D/gc2-lead-tools.token"; then
  install -d -m 700 "$D"
  install -m 600 secrets/lead-tools.token "$D/gc2-lead-tools.token"
fi
setfacl -m u:rick:x "$HOME" "$D"
setfacl -m u:rick:r "$D/gc2-lead-tools.token"
# Both managed leads already run under the account with this ACL. No session
# restart, new grant or credential exported to the managed shell is required.
sudo -n install -m 0755 gc2-upload /usr/local/bin/gc2-upload
echo "gc2-lead-token: $D/gc2-lead-tools.token ($(stat -c %s "$D/gc2-lead-tools.token") bytes), rick: $(getfacl -p "$D/gc2-lead-tools.token" 2>/dev/null | grep -c '^user:rick:r')"
