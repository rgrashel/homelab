#!/usr/bin/env bash
# Runs ON australia-dev (apply.sh): the loop's GitHub state reader (ground-control #1966), one instance per repository.
# A full GraphQL read at start, on a change and every 10 minutes; raw answers in <run root>/<repo>/state/raw/.
# It has no token of its own: it uses the app key (~/.config/github-apps), like the watcher.
#   ~/.config/systemd/user/state-reader@.service   the unit from ground-control's main (tools/by-hand/state-reader@.service)
# The program is the loop's: the unit runs bin/state-reader-start.sh %i from the flat copy. Started only once the starter exists.
set -euo pipefail
INSTANCES="shirelto-ground-control shirelto-shirelto"
git -C "$HOME/projects/ground-control" fetch -q origin
install -d "$HOME/.config/systemd/user"
tmp=$(mktemp)
git -C "$HOME/projects/ground-control" show origin/main:tools/by-hand/state-reader@.service > "$tmp"
if ! cmp -s "$tmp" "$HOME/.config/systemd/user/state-reader@.service"; then
  install -m 644 "$tmp" "$HOME/.config/systemd/user/state-reader@.service"; changed=1
fi
rm -f "$tmp"
systemctl --user daemon-reload
for i in $INSTANCES; do
  systemctl --user enable "state-reader@$i.service" >/dev/null 2>&1
  if [ -r "$HOME/gc-run/scratchpad/bin/state-reader-start.sh" ]; then
    if [ -n "${changed:-}" ] || ! systemctl --user is-active -q "state-reader@$i.service"; then systemctl --user restart "state-reader@$i.service"; fi
  fi
done
sleep 3
for i in $INSTANCES; do echo "state-reader@$i: $(systemctl --user is-active "state-reader@$i.service")"; done
