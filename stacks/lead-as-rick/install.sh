#!/usr/bin/env bash
# Runs ON rick-dev as lab-lead (full sudo there, stack lab-user). Moves ground-control-lead back to running as rick in
# Rick's own Orca server, as the leads ran on australia-dev before 2026-12-13 (Rick 2026-12-17: "I want my leads not
# running in containers and I want them running on rick-dev as it was"; "Yes, move ground-control-lead to run as rick").
# Then: apply lead-channel as rick (APPLY_USER=rick, env/rick-dev.env USER_ground_control_lead=rick).
#   1. lab-lead may log in as rick (for that apply; lab-lead already has full sudo here, so no new access).
#   2. The old copies stop and stay off at boot: ground-control-lead's session, Orca server and rootless Docker, and
#      shirelto-lead's Orca server and rootless Docker (that lead is dev-lead in Rick's agy since 2026-12-17).
#      Their homes are kept until Rick says to delete them (backups cover them, stack backup-agent).
#   3. Once: the conversation and Claude memory copied to rick's key for /home/rick/ground-control-lead.
#   4. Tools: the GitHub App key and gh wrapper (stack lead-github's files, as ground-control-app, used only by the
#      lead's session via lead-channel BIN_<lead>; Rick's own gh and git logins are not touched), SearXNG, shellcheck.
set -euo pipefail
cd "$(dirname "$0")"
R=/home/rick G=/home/ground-control-lead L=ground-control-lead
OLD=$G/work NEW=$R/ground-control-lead
put() {   # put <mode> <dest>: stdin to dest, owned by rick, through a temp file
  local t; t=$(mktemp); cat > "$t"; sudo install -o rick -g rick -m "$1" "$t" "$2"; rm -f "$t"
}

# 1. lab-lead's key in rick's authorized_keys, from tasmania only.
sudo install -d -m 700 -o rick -g rick "$R/.ssh"
{ sudo cat "$R/.ssh/authorized_keys" 2>/dev/null | grep -vF "$(cut -d' ' -f2 lab-lead.pub)" || true
  printf 'from="100.111.97.35" %s\n' "$(cat lab-lead.pub)"; } | put 600 "$R/.ssh/authorized_keys"

# 2. Stop the per-lead copies. Exact unit names, listed first (never by pattern).
stop_user() {   # stop_user <user> <unit>...: stop and disable the named units that exist
  local u=$1; shift
  for unit in "$@"; do
    sudo systemctl --user -M "$u@" list-unit-files --no-legend "$unit" 2>/dev/null | grep -q . || continue   # (no "cat" with -M)
    sudo systemctl --user -M "$u@" disable --now "$unit" >/dev/null 2>&1 || true
    echo "$u: $unit $(sudo systemctl --user -M "$u@" is-active "$unit" 2>/dev/null || true), $(sudo systemctl --user -M "$u@" is-enabled "$unit" 2>/dev/null || true)"
  done
}
orca_scopes() {   # the Orca terminal host's units of <user>, by exact name
  sudo systemctl --user -M "$1@" list-units --all --no-legend --plain 'orca-daemon-*' 'orca_pty*' 2>/dev/null | awk '{print $1}'
}
if id "$L" >/dev/null 2>&1; then
  st=$(sudo systemctl --user -M "$L@" is-active "lead-session@$L.service" 2>/dev/null || true)
  if [ "$st" = active ]; then   # close its Orca terminal (ends the Claude session cleanly), then the unit
    sudo -u "$L" XDG_RUNTIME_DIR=/run/user/$(id -u "$L") LEAD_DIR="$OLD" "$G/.local/bin/lead-session-orca" stop "$L" || true
    sleep 3
  fi
  sudo systemctl --user -M "$L@" disable --now "lead-session@$L.service" >/dev/null 2>&1 || true   # a template instance: not in list-unit-files
  stop_user "$L" orca-agy-token-sync.path orca-agy-token-sync.service orca-server.service
  s=$(orca_scopes "$L"); [ -n "$s" ] && { echo "$L: stopping $s" | tr '\n' ' '; echo; sudo systemctl --user -M "$L@" stop $s; }
  stop_user "$L" docker.socket docker.service
fi
if id shirelto-lead >/dev/null 2>&1; then
  stop_user shirelto-lead orca-agy-token-sync.path orca-agy-token-sync.service orca-server.service
  s=$(orca_scopes shirelto-lead); [ -n "$s" ] && { echo "shirelto-lead: stopping $s" | tr '\n' ' '; echo; sudo systemctl --user -M shirelto-lead@ stop $s; }
  stop_user shirelto-lead docker.socket docker.service
fi

# 3. The lead's folder, conversation and memory (once; later runs leave rick's copy alone).
sudo test -d "$NEW" || sudo install -d -m 700 -o rick -g rick "$NEW"
P=$R/.claude/projects/-home-rick-ground-control-lead S=$G/.claude/projects/-home-ground-control-lead-work
if ! sudo test -e "$P" && sudo test -d "$S"; then
  sudo install -d -m 700 -o rick -g rick "$P"
  sudo cp -a "$S/." "$P/"
  { sudo grep -rlIF "$OLD" "$P" || true; } | xargs -r sudo sed -i "s|$OLD|$NEW|g"
  sudo chown -R rick:rick "$P"
  echo "copied: conversation $(sudo ls "$P" | grep -c jsonl) file(s), memory $(sudo ls "$P/memory" | wc -l) files -> $P"
fi

# 4. Tools.
sudo install -d -m 700 -o rick -g rick "$R/.config/github-apps" "$R/.config/ground-control-lead" "$R/.config/ground-control-lead/bin"
K=$R/.config/github-apps/ground-control-app.pem
sudo test -s "$K" || { sudo install -o rick -g rick -m 600 "$G/.config/github-apps/ground-control-app.pem" "$K"; echo "GitHub App key installed for rick"; }
for f in gh gh-app-token; do sudo install -o rick -g rick -m 755 "bin/$f" "$R/.config/ground-control-lead/bin/$f"; done
sudo test -x "$R/.config/ground-control-lead/bin/shellcheck" || sudo install -o rick -g rick -m 755 "$G/.local/bin/shellcheck" "$R/.config/ground-control-lead/bin/shellcheck"
sudo install -d -m 700 -o rick -g rick "$R/.claude/mcp"
sudo test -f "$R/.claude/mcp/searxng-search.mjs" || sudo install -o rick -g rick -m 644 "$G/.claude/mcp/searxng-search.mjs" "$R/.claude/mcp/searxng-search.mjs"
echo "lead-as-rick: done"
