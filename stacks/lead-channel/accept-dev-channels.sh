#!/usr/bin/env bash
# DUCT TAPE, by Rick's explicit decision (2026-11-10): Claude Code shows a "Loading development channels" dialog on
# EVERY start when a custom channel (our Slack bridge) is loaded, with no setting to pre-approve it
# (anthropics/claude-code#42486, open). For unattended starts, wait for that exact dialog in the tmux pane and choose
# option 1 ("I am using this for local development", the preselected one). Remove this once #42486 is fixed or the
# bridge loads through an allowlisted plugin.
#   accept-dev-channels.sh <tmux-target> [timeout-seconds]
set -u
target=${1:?usage: accept-dev-channels.sh <tmux-target> [timeout]}; timeout=${2:-120}
[ "${LEAD_ENGINE:-claude}" = claude ] || exit 0   # only Claude Code shows the dialog (a dsh lead has none)
for i in $(seq 1 "$timeout"); do
  screen=$(tmux -L "$target" capture-pane -p -t "$target" 2>/dev/null || true)   # per-lead tmux server (-L <lead>)
  if grep -q "Loading development channels" <<<"$screen" && grep -q "I am using this for local development" <<<"$screen"; then
    tmux -L "$target" send-keys -t "$target" Enter
    echo "accepted the development-channel dialog in $target after ${i}s"
    exit 0
  fi
  # Already past it (session up without the dialog): nothing to do.
  grep -q "Channels (experimental)" <<<"$screen" && { echo "no dialog in $target"; exit 0; }
  sleep 1
done
echo "no development-channel dialog seen in $target within ${timeout}s"
