#!/usr/bin/env bash
# set-token.sh: Rick stores the dev-lead bot token (xoxb-) in secrets.sops.yaml, then commits and pushes it.
# Run in your ~/homelab on tasmania. Input is hidden; the token never appears on screen, in history or on a command line.
set -euo pipefail
cd "$(dirname "$0")"
read -rsp "Bot User OAuth Token for dev-lead (xoxb-...): " B; echo
[[ $B == xoxb-* ]] || { echo "not an xoxb- token; nothing saved" >&2; exit 1; }
r=$(printf 'Authorization: Bearer %s\n' "$B" | curl -sS -H @- https://slack.com/api/auth.test)
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d.get("ok"), d.get("error"); print("bot token ok: user", d["user"], "in", d["team"])' "$r" \
  || { echo "Slack rejected the token; nothing saved" >&2; exit 1; }
printf '"%s"' "$B" | sops set --value-stdin secrets.sops.yaml '["slack_bot_dev_lead"]'; unset B
git add secrets.sops.yaml && git commit -qm "dev-lead-slack: dev-lead bot token (Rick)" && git push -q
echo "saved and pushed. lab-lead takes it from here."
