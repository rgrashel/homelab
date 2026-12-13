#!/usr/bin/env bash
# Moves the loop (to its user ground-control, ground-control#2835, decision record
# docs/decisions/2835-the-loop-runs-as-its-own-user.md) and ground-control-lead (to its user ground-control-lead) off rick,
# in one window (security initiative step 8). Run by Rick, as root, on australia-dev:
#   sudo bash ~/.homelab/stacks/lead-users/move-loop.sh prepare    set the October files aside, login helpers, read group,
#                                                                 then the big copy in the background (the loop keeps running)
#   sudo bash ~/.homelab/stacks/lead-users/move-loop.sh status     the background copy: running or done, sizes
#   sudo bash ~/.homelab/stacks/lead-users/move-loop.sh cutover    at a moment with no active run (ground-control-lead calls it):
#                                                                 stop rick's loop and lead, final copy, keys, grants, start
#   sudo bash ~/.homelab/stacks/lead-users/move-loop.sh rollback   stop the new copies, start rick's again
# Copies, never moves: rick's files stay as they are until Rick says to delete them, so a rollback is only units.
# The lists come from ground-control-lead in #leads 2026-12-13 (posts 1797180981, 1797181096, 1797181169, 1797181198)
# and the loop's code at b6fad7a. Not copied on purpose: .aws, .config/gh, .gitconfig, ssh keys, .config/shirelto-*
# (no loop step uses them), the Claude and Codex logins (Rick signs in fresh as each user), ~/.ground-control-gateway's
# socket and lock (the gateway makes new ones).
# After the cutover lab-lead applies, as ground-control: loop-command, designer-browser, watcher-webhook, lead-tools; as
# ground-control-lead: lead-github, dev-tools, lead-channel (USER_ground_control_lead), and starts its session.
set -euo pipefail
mode=${1:?usage: move-loop.sh prepare|status|cutover|rollback}
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
here=$(cd "$(dirname "$0")" && pwd)
R=/home/rick
G=ground-control GH=/home/ground-control            # the loop's user (uid 1001)
L=ground-control-lead LH=/home/ground-control-lead  # the lead's user (uid 2003)
READ=gc-run-readers READ_GID=2100                   # the leads' read group on the run root (setgid, r-x, no write)
LOG=/var/log/move-loop.log
for u in $G $L shirelto-lead; do id "$u" >/dev/null 2>&1 || { echo "no user $u: apply stack lead-users first"; exit 1; }; done
as() { systemctl --user -M "$1@" "${@:2}"; }

# rick's units for the loop and the lead (gc-board-web: the board; designer-browser, loop-command: homelab stacks).
LOOP_UNITS="ground-control.timer ground-control.service lead-tools.service gc-board-web.service designer-browser.service loop-command.service"
LEAD_UNITS="lead-session@$L.service"
NEW_LOOP_UNITS="ground-control.timer lead-tools.service gc-board-web.service"   # ground-control.service is the timer's

# What to copy: <path under /home/rick> <user> <path under that user's home> [keep: caches, files already there stay
# (ground-control's own October ~/.m2); otherwise the final pass deletes what rick's side deleted since prepare].
loop_data() { cat <<EOF
gc-run/scratchpad $G gc-run/scratchpad
.cache/ground-control/terraform $G .cache/ground-control/terraform keep
projects/ground-control $G projects/ground-control
projects/shirelto $G projects/shirelto
.m2/repository $G .m2/repository keep
.m2/wrapper $G .m2/wrapper keep
gc-work $L gc-work
.claude/projects/-home-rick-gc-work $L .claude/projects/-home-ground-control-lead-gc-work
EOF
}
loop_keys() { cat <<EOF
.config/github-apps $G .config/github-apps
.config/ground-control/litellm $G .config/ground-control/litellm
.config/ground-control/lead-tools/token $G .config/ground-control/lead-tools/token
.config/ground-control/leads-webhook $G .config/ground-control/leads-webhook
.config/ground-control/watcher-bot-token $G .config/ground-control/watcher-bot-token
.ground-control-gateway $G .ground-control-gateway
.claude/skills $L .claude/skills
.claude/mcp/searxng-search.mjs $L .claude/mcp/searxng-search.mjs
.config/github-apps/ground-control-app.pem $L .config/github-apps/ground-control-app.pem
EOF
}

mkparents() {   # mkparents <user> <home> <relative path>: missing parents only, 0700 (install -d resets an existing mode)
  local u=$1 p=$2 part; for part in $(dirname "$3" | tr '/' ' '); do [ "$part" = . ] && break; p=$p/$part; [ -d "$p" ] || install -d -m 700 -o "$u" -g "$u" "$p"; done
}
copy_one() {   # copy_one <src rel> <user> <dst rel> [keep]: rsync, then chown to the user
  local src=$R/$1 u=$2 h=/home/$2 dst=/home/$2/$3 del=--delete; [ "${4:-}" = keep ] && del=
  [ -e "$src" ] || { echo "missing: $src"; return 1; }
  mkparents "$u" "$h" "$3"
  if [ -d "$src" ]; then rsync -a $del --exclude gateway.sock --exclude gateway.lock "$src/" "$dst/"; else rsync -a "$src" "$dst"; fi
  chown -R "$u:$u" "$dst"
  echo "$(date -u +%FT%TZ) copied $src -> $dst ($(du -sh "$dst" | cut -f1))"
}
copy_list() { local s u d k; while read -r s u d k; do copy_one "$s" "$u" "$d" "$k"; done; }

share_acl() {   # share_acl <user> <r|rw> <folder> [<user that must keep access to new files>] (as in move-lead.sh)
  local u=$1 m=$2 f=$3 back=${4:-} d
  [ -d "$f" ] || { echo "acl: missing $f (skipped)"; return 0; }
  d=$(dirname "$f"); while [ "$d" != / ] && [ "$d" != /home ]; do setfacl -m "u:$u:x" "$d"; d=$(dirname "$d"); done
  [ "$m" = rw ] && m=rwX || m=rX
  setfacl -R -m "u:$u:$m" "$f"; setfacl -R -d -m "u:$u:$m" "$f"
  [ -n "$back" ] && { setfacl -R -m "u:$back:rwX" "$f"; setfacl -R -d -m "u:$back:rwX" "$f"; }
  echo "acl: $u $m on $f${back:+ (and $back on new files)}"
}

run_busy() {   # run_busy <user>: the user's processes with /gc-run/scratchpad/ in their args, other than the long-running five
  # (a run, its roles, hand-off or anything added later; ground-control-lead, #leads post 1797181517).
  # designer-browser (a docker container that mounts the run root: docker client, docker-init, tini, node /app/cli.js) is
  # no run either (ground-control-lead, post 1797181875).
  ps -u "$1" -o pid=,args= | awk 'index($0, "/gc-run/scratchpad/") && !index($0, "/app/cli.js") && $2 !~ /(^|\/)docker$/ {
    for (i = 2; i <= NF; i++) if ($i ~ /(^|\/)(watch-repo\.py|ghgateway\.py|lead-tools\.py|lead-tools-start\.sh|gc-board-web\.py)$/) next
    print }' | cut -c1-160
}

stop_watchers() {   # stop_watchers <user>: the watchers and the GitHub gateway outlive ground-control.service (KillMode=process).
  # TERM is the loop's documented pause (state files are written atomically; ground-control-lead, #leads post
  # 1797181337): watchers first, then the gateway. Exact PIDs, listed and confirmed first, never by pattern.
  local u=$1 pids w g left ok t
  pids=$(ps -u "$u" -o pid=,args= | awk '$2 ~ /(^|\/)python3?(\.[0-9]+)?$/ {for (i = 3; i <= NF; i++) if ($i ~ /\/(watch-repo|ghgateway)\.py$/) {print $1; break}}' | paste -sd, -)
  [ -n "$pids" ] || { echo "no watcher or gateway processes of $u's"; return 0; }
  ps -o pid=,ppid=,args= -p "$pids" | cut -c1-160
  read -r -p "stop these processes of $u's (watchers first, then the gateway)? [y/N] " ok
  [ "$ok" = y ] || { echo "not stopped (in a cutover rick's units are already off: move-loop.sh rollback starts them again)"; exit 1; }
  w=$(ps -o pid=,args= -p "$pids" | awk '$2 ~ /(^|\/)python3?(\.[0-9]+)?$/ {for (i = 3; i <= NF; i++) if ($i ~ /\/watch-repo\.py$/) {print $1; break}}' | paste -sd, -)
  g=$(ps -o pid=,args= -p "$pids" | awk '$2 ~ /(^|\/)python3?(\.[0-9]+)?$/ {for (i = 3; i <= NF; i++) if ($i ~ /\/ghgateway\.py$/) {print $1; break}}' | paste -sd, -)
  if [ -n "$w" ]; then kill -TERM ${w//,/ } 2>/dev/null || true; for t in $(seq 1 30); do ps -p "$w" >/dev/null 2>&1 || break; sleep 1; done; fi
  if [ -n "$g" ]; then kill -TERM ${g//,/ } 2>/dev/null || true; for t in $(seq 1 30); do ps -p "$g" >/dev/null 2>&1 || break; sleep 1; done; fi   # 2 s was too short (2026-12-13 18:01Z)
  left=$( { ps -o pid= -p "$pids" || true; } | tr -d ' ' | paste -sd' ' -)
  [ -z "$left" ] || { echo "still running: $left (not killed harder; tell lab-lead)"; exit 1; }
  echo "stopped ($u): watchers $w, gateway ${g:-none}"
}

case $mode in
prepare)
  # 1. ground-control's October files (2026-10-11: .claude, .claude-token, .claude.json, .codex), set aside unopened
  #    and kept (deleted only on Rick's yes), so the new logins start clean and the reviewer finds no old config.toml.
  aside=$GH/october-20261011
  if [ ! -d "$aside" ]; then
    install -d -m 700 -o $G -g $G "$aside"
    for f in .claude .claude-token .claude.json .codex; do [ -e "$GH/$f" ] && mv "$GH/$f" "$aside/"; done
    echo "set aside (not opened): $(ls -A "$aside" | tr '\n' ' ')-> $aside"
  fi
  # 2. Login helpers: Rick signs in once per user (ground-control: Claude for the architect, Codex for the reviewer;
  #    ground-control-lead: Claude).
  for u in $G $L; do
    h=/home/$u; for d in "$h/.local" "$h/.local/bin"; do [ -d "$d" ] || install -d -m 700 -o "$u" -g "$u" "$d"; done
    install -m 755 -o "$u" -g "$u" "$here/claude-login" "$h/.local/bin/claude-login"
  done
  install -m 755 -o $G -g $G "$here/codex-login" "$GH/.local/bin/codex-login"
  # ground-control-lead's node (claude, and the searxng tool): the version rick's leads use.
  nodever=$(basename "$(ls -d $R/.nvm/versions/node/v* | sort -V | tail -1)")
  copy_one ".nvm/versions/node/$nodever" $L ".nvm/versions/node/$nodever"
  # 3. The leads' read group (members: ground-control-lead, shirelto-lead; not rick).
  getent group $READ >/dev/null || groupadd --gid $READ_GID $READ
  usermod -aG $READ $L; usermod -aG $READ shirelto-lead
  # 4. The big copy, in the background: the loop and the lead keep running; cutover copies only what changed since.
  if systemctl is-active -q move-loop-precopy.service; then echo "background copy already running"; exit 0; fi
  touch $LOG; chmod 644 $LOG   # paths, times and sizes only: lab-lead reads it to follow the copy
  systemd-run --unit move-loop-precopy --collect -p StandardOutput=append:$LOG -p StandardError=append:$LOG \
    bash "$here/move-loop.sh" precopy >/dev/null
  echo "background copy started (about 90G on the same disk); progress: sudo bash $0 status" ;;
precopy)   # started by prepare (systemd-run); copies data only, never keys, stops nothing
  echo "$(date -u +%FT%TZ) precopy start"
  loop_data | copy_list
  echo "$(date -u +%FT%TZ) precopy done" ;;
status)
  echo "background copy: $(systemctl is-active move-loop-precopy.service 2>/dev/null || true)"
  [ -f $LOG ] && tail -n 12 $LOG
  du -sh $GH $LH 2>/dev/null ;;
cutover)
  systemctl is-active -q move-loop-precopy.service && { echo "the background copy is still running: wait for it (status)"; exit 1; }
  [ -f $GH/.claude/.credentials.json ] || { echo "no Claude login for $G yet: run claude-login as $G first"; exit 1; }
  [ -f $GH/.codex/auth.json ] || { echo "no Codex login for $G yet: run codex-login as $G first"; exit 1; }
  [ -f $LH/.claude/.credentials.json ] || { echo "no Claude login for $L yet: run claude-login as $L first"; exit 1; }
  # 1. Stop rick's loop and lead (the same Slack bots, ports and GitHub app must never run twice), and keep them off.
  #    One unit at a time, so a unit rick does not have cannot keep the others running.
  for u in $LOOP_UNITS $LEAD_UNITS; do as rick stop "$u" 2>/dev/null || true; as rick disable "$u" 2>/dev/null || true; done
  for u in $LOOP_UNITS $LEAD_UNITS; do echo "as rick: $u $(as rick is-active "$u" 2>/dev/null || true)"; done
  # No run may be cut in half: wait (up to an hour) until none of rick's run processes is alive. The timer is off, so
  # only a watcher can start a new one meanwhile.
  for t in $(seq 1 120); do
    busy=$(run_busy rick); [ -z "$busy" ] && break
    [ "$t" = 1 ] && { echo "a run is active; waiting for it to end (checking every 30 s, up to an hour):"; echo "$busy"; }
    [ "$t" = 120 ] && { echo "still active after an hour; nothing stopped beyond rick's units: rerun cutover later, or rollback"; exit 1; }
    sleep 30
  done
  echo "no run active"
  stop_watchers rick
  # 2. Final copy (only what changed since prepare), then the keys.
  loop_data | copy_list
  loop_keys | copy_list
  # The run root's two kinds of file the loop reads back with an absolute path (ground-control-lead, post 1797181337):
  # launch-*.json ("copy") and run.json (.scripts, .launch) in builder-issue-*-run and draft-issue-*-run folders.
  RR=$GH/gc-run/scratchpad
  n=0
  for f in "$RR"/shirelto/*/builder-issue-*-run/launch-*.json "$RR"/shirelto/*/builder-issue-*-run/run.json \
           "$RR"/shirelto/*/draft-issue-*-run/launch-*.json "$RR"/shirelto/*/draft-issue-*-run/run.json; do
    [ -f "$f" ] && grep -qF "$R/gc-run/scratchpad" "$f" && sed -i "s|$R/gc-run/scratchpad|$RR|g" "$f" && n=$((n + 1))
  done
  echo "run root: rewrote the old path in $n launch/run files"
  # 3. ground-control-lead's conversation: Claude Code keys the folder on the working directory (renamed in the copy
  #    list); rewrite the old folder inside (text files only). Its memory's other /home/rick paths it fixes itself.
  P=$LH/.claude/projects/-home-ground-control-lead-gc-work
  { grep -rlIF "$R/gc-work" "$P" || true; } | xargs -r sed -i "s|$R/gc-work|$LH/gc-work|g"
  python3 - "$R/.claude/settings.json" "$LH/.claude/settings.json" "$R" "$LH" <<'PY'
import json, sys
src, dst, old, new = sys.argv[1:]
d = json.load(open(src))
s = d.get("statusLine")
print("settings.json: statusLine", json.dumps(s) if s else "none")
open(dst, "w").write(json.dumps(d, indent=2).replace(old + "/gc-work", new + "/gc-work").replace(old + "/.claude/", new + "/.claude/") + "\n")
PY
  # ~/.claude.json: only the first-start answers and this folder's project entry, as for shirelto-lead (move-lead.sh).
  python3 - "$R/.claude.json" "$LH/.claude.json" "$R/gc-work" "$LH/gc-work" <<'PY'
import json, sys
src, dst, old, new = sys.argv[1:]
d = json.load(open(src))
pre = ("has", "lastOnboarding", "lastReleaseNotes", "seen", "tips", "autoModeEnvSetup", "autoDefaultNotice",
       "remoteControlSurfaces", "groveChoice", "trainingConsent", "additionalModelOptionsAnswered", "lowerAutoWindow",
       "firstStart", "installMethod", "autoUpdates", "numStartups", "migrationVersion")
out = {k: v for k, v in d.items() if k.startswith(pre)}
p = dict(d.get("projects", {}).get(old) or {}); p.pop("mcpServers", None)
out["projects"] = {new: p}
try: base = json.load(open(dst))   # written by claude-login before the cutover: keep its account entry
except FileNotFoundError: base = {}
base.update(out)
open(dst, "w").write(json.dumps(base, indent=2) + "\n")
print("claude.json: kept", len(out), "keys; project entry", "found" if p else "MISSING", "; login entry", "kept" if base.get("oauthAccount") else "none")
PY
  chown -R $L:$L $LH/.claude $LH/.claude.json; chmod 700 $LH/.claude; chmod 600 $LH/.claude.json
  # 4. lead-tools' address and the shared drafts folder (read by lead-tools.service through EnvironmentFile=-).
  install -d -m 700 -o $G -g $G $GH/.config/ground-control/lead-tools
  printf 'GC_LEAD_TOOLS_ADDRESS=100.86.22.100\nGC_DRAFTS_FOLDER=%s/gc-work/drafts\n' "$LH" > $GH/.config/ground-control/lead-tools/host.env
  chown $G:$G $GH/.config/ground-control/lead-tools/host.env; chmod 600 $GH/.config/ground-control/lead-tools/host.env
  # 5. Grants. Run root: group gc-run-readers, setgid on folders (new files get the group; the units' UMask=0022 makes
  #    them group-readable), no group write. Traverse on the two folders above it. Files that were 0600 stay 0600.
  chgrp -R $READ "$RR"; chmod -R g-w "$RR"; find "$RR" -type d -exec chmod g+rxs {} +
  setfacl -m "g:$READ:x" $GH $GH/gc-run
  echo "run root: group $READ, setgid, r-x"
  # The leads' user managers (linger) started before they joined gc-run-readers: restart them so their sessions get the
  # group (ground-control-lead, #leads post 1797182417). shirelto-lead's enabled session restarts with it (agree the
  # moment with shirelto-lead first); ground-control-lead's is started by lab-lead after the cutover.
  for u in $L shirelto-lead; do id -nG "$u" | grep -qw $READ && systemctl restart "user@$(id -u "$u").service" && echo "restarted $u's user manager (group $READ)"; done
  share_acl $G r "$LH/gc-work/drafts"
  share_acl shirelto-lead rw "$LH/gc-work/drafts" $L
  # 6. The loop's units, from the run root's bin/ (the loop's own flat copy of tools/by-hand at main).
  install -d -o $G -g $G $GH/.config/systemd/user
  for u in ground-control.service ground-control.timer lead-tools.service gc-board-web.service; do
    install -m 644 -o $G -g $G "$RR/bin/$u" "$GH/.config/systemd/user/$u"
  done
  as $G daemon-reload
  as $G enable --now $NEW_LOOP_UNITS
  sleep 5
  echo "as $G: $(as $G is-active $NEW_LOOP_UNITS | tr '\n' ' ')"
  journalctl _UID="$(id -u $G)" _SYSTEMD_USER_UNIT=lead-tools.service -n 20 --no-pager -o cat 2>/dev/null | grep -o 'listening on [0-9.:]*' | tail -1 | sed 's/^/lead-tools: /' || true
  du -sh $GH $LH | sed 's/^/size: /'
  echo "next: lab-lead applies loop-command, designer-browser, watcher-webhook as $G and lead-github, dev-tools, lead-channel as $L" ;;
rollback)
  as $L stop $LEAD_UNITS 2>/dev/null || true; as $L disable $LEAD_UNITS 2>/dev/null || true
  as $G stop $NEW_LOOP_UNITS ground-control.service designer-browser.service loop-command.service 2>/dev/null || true
  as $G disable $NEW_LOOP_UNITS designer-browser.service loop-command.service 2>/dev/null || true
  stop_watchers $G
  as rick enable $LOOP_UNITS $LEAD_UNITS 2>/dev/null || true
  as rick start ground-control.timer lead-tools.service gc-board-web.service designer-browser.service loop-command.service $LEAD_UNITS
  echo "rollback: the loop and $L run as rick again" ;;
*) echo "usage: move-loop.sh prepare|status|cutover|rollback"; exit 1 ;;
esac
