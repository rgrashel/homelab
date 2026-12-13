#!/usr/bin/env bash
# Moves one lead's files from rick to its own user (security initiative step 8). Run by Rick, as root, once per lead:
#   sudo bash ~rick/.homelab/stacks/lead-users/move-lead.sh <lead>            stop rick's copy, copy, chown
#   sudo bash ~rick/.homelab/stacks/lead-users/move-lead.sh <lead> --rollback start rick's copy again
# Never chown the whole home: ~/.local/share/docker holds the user's rootless images, owned by its sub-uids.
# Copies, never moves: rick's files stay as they are until Rick says to delete them, so a rollback is only units.
# After the copy, lab-lead applies lead-channel as the lead user and starts its units (step 7's pattern on tasmania).
# What to copy comes from each lead's own list in #leads (2026-12-13).
set -euo pipefail
lead=${1:?usage: move-lead.sh <lead> [--rollback]}
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
R=/home/rick U=$lead H=/home/$lead
id "$U" >/dev/null 2>&1 || { echo "no user $U: apply stack lead-users first"; exit 1; }
rick() { systemctl --user -M rick@ "$@"; }
new() { systemctl --user -M "$U@" "$@"; }
copy() {   # copy <path under /home/rick>: to the same path under the new home, owned by the lead user
  local src=$R/$1 dst=$H/$1
  [ -e "$src" ] || { echo "missing: $src"; exit 1; }
  local p=$H; for part in $(dirname "$1" | tr '/' ' '); do [ "$part" = . ] && break; p=$p/$part; install -d -o "$U" -g "$U" "$p"; done
  rsync -a "$src" "$(dirname "$dst")/"
  chown -R "$U:$U" "$dst"
}
case $lead in
  ui-design-lead)
    units="lead-session@$lead.service lead-inbox@$lead.service"
    old_dir=$R/ui-design new_dir=$H/ui-design ;;
  *) echo "move-lead: $lead is not prepared yet"; exit 1 ;;
esac

if [ "${2:-}" = --rollback ]; then
  new stop $units 2>/dev/null || true; new disable $units 2>/dev/null || true
  [ "$lead" = ui-design-lead ] && tailscale serve --bg --http=8081 "$old_dir/mockups" >/dev/null
  rick enable $units 2>/dev/null; rick start $units
  echo "rollback: $lead runs as rick again ($(rick is-active $units | tr '\n' ' '))"; exit 0
fi

# 1. Stop rick's copy (the same Slack bot must never run twice), and keep it off at boot.
rick stop $units 2>/dev/null || true; rick disable $units 2>/dev/null || true
echo "stopped as rick: $units"

# 2. Copy.
case $lead in
  ui-design-lead)
    copy ui-design
    # node (the dsh web host and the Slack scripts run on it): the same version rick's leads use.
    nodever=$(basename "$(ls -d $R/.nvm/versions/node/v* | sort -V | tail -1)")
    copy ".nvm/versions/node/$nodever"
    copy .config/lead-channel/ui-design-lead.env
    copy .config/lead-channel/ui-design-lead.litellm-key
    copy .local/state/lead-channel/ui-design-lead-inbox
    # dsh keys its session folder on the working directory (ui-design-lead, #leads 2026-12-13): rename it and
    # rewrite the old path inside, or the conversation does not load.
    D=$H/.local/share/lead-channel/dsh-home/ui-design-lead
    copy .local/share/lead-channel/dsh-home/ui-design-lead
    [ -d "$D/sessions/--home-rick-ui-design--" ] && mv "$D/sessions/--home-rick-ui-design--" "$D/sessions/--home-ui-design-lead-ui-design--"
    find "$D" -name session.lock -delete
    grep -rl "$old_dir" "$D/storages" 2>/dev/null | xargs -r sed -i "s|$old_dir|$new_dir|g"
    for f in "$D"/sessions/*/*/session.v4.jsonl.zstd; do
      [ -e "$f" ] || continue
      # dsh reads the file as zstd frames and needs the header line ALONE in the first frame (assertZstdHeaderFrame;
      # one big frame was "corrupt", measured 2026-12-13): header frame, then one frame for the rest.
      t=$(mktemp); zstd -dcq "$f" | sed "s|$old_dir|$new_dir|g" > "$t"
      { head -n 1 "$t" | zstd -q -c; tail -n +2 "$t" | zstd -q -c; } > "$f.new" && rm -f "$t" && mv "$f.new" "$f"
    done
    chown -R "$U:$U" "$D"
    # The mockup site (tailscaled reads the folder as root): point it at the new folder.
    tailscale serve --bg --http=8081 "$new_dir/mockups" >/dev/null ;;
esac
du -sh "$H" | sed "s|^|copied: |"
echo "next: lab-lead applies lead-channel as $U and starts $units"
