#!/usr/bin/env bash
# Network-disabled test of the paired reader and client. Only fixture credentials.
set -eu
cd "$(dirname "$0")"
base=$(cd .. && pwd)
image=$(sed -n 's/^IMG=\(node@sha256:[a-f0-9]\{64\}\).*/\1/p' "$base/install.sh")
test -n "$image"
for lead in lab-lead shirelto-lead; do
echo "Testing $lead"
docker run --init --network none --read-only --pull=never --cap-drop ALL --user 2000:2000 \
  --security-opt no-new-privileges --pids-limit 170 --tmpfs /tmp:rw,exec,nosuid,size=30m \
  --tmpfs "/run/user/2000/lead-slack-$lead:rw,nosuid,uid=2000,gid=2000,mode=700" \
  -v "$base/background:/app:ro" -v "$base/slack-channel.mjs:/bridge.mjs:ro" -v "$PWD/service:/test:ro" \
  -e HOME=/tmp/fixture -e "RUNTIME_DIRECTORY=/run/user/2000/lead-slack-$lead" -e NODE_NO_WARNINGS=1 \
  -e LEAD_ENV_FILE=/tmp/fake.env -e "LEAD_NAME=$lead" -e "LEAD_SLACK_PROFILE=$lead" -e LEAD_SCOPED_REPLIES=1 -e LEAD_GAP_CHANNELS=C1,C2 \
  -e "LEAD_INBOX=/tmp/fixture/.local/state/lead-channel/$lead-inbox" "$image" sh -ec '
    mkdir -p "$HOME/.local/bin" "$HOME/.config/lead-channel"
    echo test > "$HOME/.config/lead-channel/$LEAD_NAME.litellm-key"
    printf "SLACK_BOT_TOKEN=test\nSLACK_APP_TOKEN=test\n" >/tmp/fake.env
    printf "#!/bin/sh\nexec node --import /test/service-network.mjs /bridge.mjs\n" >"$HOME/.local/bin/lead-bridge-codex"
    chmod 700 "$HOME/.local/bin/lead-bridge-codex"
    timeout 12 node /test/service-check.mjs
  '
done
