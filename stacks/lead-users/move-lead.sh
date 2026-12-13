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
  # Missing parents only, 0700: install -d on an existing folder resets its mode (the 06ab8bd version turned
  # /home/ui-design-lead to 755, measured 2026-12-13).
  local p=$H; for part in $(dirname "$1" | tr '/' ' '); do [ "$part" = . ] && break; p=$p/$part; [ -d "$p" ] || install -d -m 700 -o "$U" -g "$U" "$p"; done
  rsync -a "$src" "$(dirname "$dst")/"
  chown -R "$U:$U" "$dst"
}
case $lead in
  ui-design-lead)
    units="lead-session@$lead.service lead-inbox@$lead.service"
    old_dir=$R/ui-design new_dir=$H/ui-design ;;
  shirelto-lead)
    units="lead-session@$lead.service"
    old_dir=$R/shirelto new_dir=$H/shirelto ;;
  *) echo "move-lead: $lead is not prepared yet"; exit 1 ;;
esac

# Shared folders a moved lead still uses in rick's home or another lead's (until those move too): traverse on the
# path, read or read-write on the folder, default entries so new files stay usable by both sides.
share_acl() {   # share_acl <user> <r|rw> <folder> [<user that must keep access to new files>]
  local u=$1 m=$2 f=$3 back=${4:-} d
  [ -d "$f" ] || { echo "acl: missing $f (skipped)"; return 0; }
  d=$(dirname "$f"); while [ "$d" != / ] && [ "$d" != /home ]; do setfacl -m "u:$u:x" "$d"; d=$(dirname "$d"); done
  [ "$m" = rw ] && m=rwX || m=rX
  setfacl -R -m "u:$u:$m" "$f"; setfacl -R -d -m "u:$u:$m" "$f"
  [ -n "$back" ] && { setfacl -R -m "u:$back:rwX" "$f"; setfacl -R -d -m "u:$back:rwX" "$f"; }
  echo "acl: $u $m on $f${back:+ (and $back on new files)}"
}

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
    { grep -rl "$old_dir" "$D/storages" 2>/dev/null || true; } | xargs -r sed -i "s|$old_dir|$new_dir|g"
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
  shirelto-lead)
    # Its list in #leads 2026-12-13 (post 1797171649.657619).
    copy shirelto
    copy shirelto-experiments
    nodever=$(basename "$(ls -d $R/.nvm/versions/node/v* | sort -V | tail -1)")
    copy ".nvm/versions/node/$nodever"
    copy .cache/ms-playwright
    copy .claude/mcp/searxng-search.mjs
    copy .config/shirelto-grafana-read
    copy .config/shirelto-dev-test-inbox
    copy .config/github-apps/ground-control-app.pem   # lead-github's gh/git wrapper signs ground-control-app tokens with it
    copy .aws/config                            # not ~/.aws/sso/cache: Rick signs in again as this user
    # Claude Code keys the conversation folder on the working directory: rename it, rewrite the old path inside
    # (text files only; the conversation, its memory and the two memory archives).
    copy .claude/projects/-home-rick-shirelto
    P=$H/.claude/projects
    mv "$P/-home-rick-shirelto" "$P/-home-shirelto-lead-shirelto"
    { grep -rlIF "$old_dir" "$P/-home-shirelto-lead-shirelto" || true; } | xargs -r sed -i "s|$old_dir|$new_dir|g"
    # settings.json without the statusLine (ground-control's gc-engine-status, not used here)
    python3 - "$R/.claude/settings.json" "$H/.claude/settings.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); d.pop("statusLine", None)
open(sys.argv[2], "w").write(json.dumps(d, indent=2) + "\n")
PY
    sed -i "s|$old_dir|$new_dir|g; s|$R/.claude/|$H/.claude/|g" "$H/.claude/settings.json"
    # ~/.claude.json: only the first-start answers and this folder's project entry (trust, notices), so the session
    # starts without dialogs. Not the account, the user-scope MCP servers or rick's other projects; searxng comes from
    # lead-channel's MCP config (SEARXNG_<lead>) and the sign-in from `claude auth login` as this user.
    python3 - "$R/.claude.json" "$H/.claude.json" "$old_dir" "$new_dir" <<'PY'
import json, sys
src, dst, old, new = sys.argv[1:]
d = json.load(open(src))
pre = ("has", "lastOnboarding", "lastReleaseNotes", "seen", "tips", "autoModeEnvSetup", "autoDefaultNotice",
       "remoteControlSurfaces", "groveChoice", "trainingConsent", "additionalModelOptionsAnswered", "lowerAutoWindow",
       "firstStart", "installMethod", "autoUpdates", "numStartups", "migrationVersion")
out = {k: v for k, v in d.items() if k.startswith(pre)}
p = dict(d.get("projects", {}).get(old) or {}); p.pop("mcpServers", None)
out["projects"] = {new: p}
open(dst, "w").write(json.dumps(out, indent=2) + "\n")
print("claude.json: kept", len(out), "keys; project entry", "found" if p else "MISSING")
PY
    for d in "$H/.local" "$H/.local/bin"; do [ -d "$d" ] || install -d -m 700 -o "$U" -g "$U" "$d"; done
    install -m 755 -o "$U" -g "$U" "$(dirname "$0")/claude-login" "$H/.local/bin/claude-login"
    chown -R "$U:$U" "$H/.claude" "$H/.claude.json"; chmod 700 "$H/.claude"; chmod 600 "$H/.claude.json"
    # Shared folders (until ground-control-lead moves): its drafts for the loop, the loop's checkout of shirelto, and
    # ui-design-lead's mockups (it posts mockup HTML and screenshots there).
    share_acl "$U" rw "$R/gc-work/drafts" rick
    share_acl "$U" r  "$R/gc-run/scratchpad/shirelto/shirelto"
    # One log, read only, for diagnosis (shirelto-lead 2026-12-13). Lost if the watcher recreates the file: then re-run.
    f=$R/gc-run/scratchpad/watch-repo-shirelto-shirelto.log; [ -f "$f" ] && setfacl -m "u:$U:r" "$f" && echo "acl: $U r on $f"
    share_acl "$U" rw /home/ui-design-lead/ui-design/mockups ui-design-lead
    echo "other $R/shirelto* folders (not copied): $(ls -d $R/shirelto* | grep -vxE "$R/shirelto|$R/shirelto-experiments" | tr '\n' ' ')" ;;
esac
du -sh "$H" | sed "s|^|copied: |"
echo "next: lab-lead applies lead-channel as $U and starts $units"
