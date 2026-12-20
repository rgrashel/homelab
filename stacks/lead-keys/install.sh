#!/usr/bin/env bash
# Stack lead-keys (Rick 2026-12-20). See keys.yaml.
#   rick-dev, as rick: put each key in ~/.config/lead-keys/<name> (folder 700, files 600). A certificate never
#                      replaces one on rick-dev that expires later (it is skipped and reported). Nothing is deleted.
#   tasmania, as lab-lead: the daily expiry check (user timer lead-keys-check, 15:00 UTC) that tells the owner
#                      lead in #leads at 14, 3, 2 and 1 days left and after expiry.
set -euo pipefail
cd "$(dirname "$0")"
: "${HOMELAB_HOST:?}"
case "$HOMELAB_HOST" in
rick-dev)
  [ "$(id -un)" = rick ] || { echo "apply lead-keys on rick-dev as rick: APPLY_USER=rick ./apply.sh lead-keys rick-dev" >&2; exit 1; }
  dst=$HOME/.config/lead-keys; install -d -m 700 "$dst"; chmod 700 "$dst"
  end() { date -u -d "$(openssl x509 -noout -enddate -in "$1" | cut -d= -f2)" +%s; }
  for f in files/*; do n=${f#files/}; [ "$n" = '*' ] || [ "$n" = .gitkeep ] && continue
    if [ -f "$dst/$n" ] && [ "$(end "$dst/$n")" -gt "$(end "$f")" ]; then
      echo "SKIPPED $n: the one on rick-dev expires later ($(date -u -d @"$(end "$dst/$n")" +%F)) than the stored one ($(date -u -d @"$(end "$f")" +%F)); store the newer file" >&2
      continue
    fi
    cmp -s "$f" "$dst/$n" 2>/dev/null || { install -m 600 "$f" "$dst/$n"; echo "updated $n (certificate, expires $(date -u -d @"$(end "$f")" +%F))"; }
  done
  if [ -d secrets ]; then
    for f in secrets/*; do n=${f#secrets/}; [ "$n" = '*' ] && continue
      cmp -s "$f" "$dst/$n" 2>/dev/null || { install -m 600 "$f" "$dst/$n"; echo "updated $n (secret)"; }
    done
    rm -rf secrets   # the copy in ~/.config/lead-keys is the only one on this machine
  fi
  echo "lead keys in $dst: $(ls "$dst" | tr '\n' ' ')"
  ;;
tasmania)
  [ "$(id -un)" = lab-lead ] || { echo "apply lead-keys on tasmania as lab-lead" >&2; exit 1; }
  t=$(mktemp); python3 -I lead_keys.py rules "$t" >/dev/null
  cmp -s "$t" ../monitoring/prometheus/lead-keys.rules.yml || { rm -f "$t"; echo "stale: monitoring/prometheus/lead-keys.rules.yml (run python3 -I lead_keys.py rules ../monitoring/prometheus/lead-keys.rules.yml)" >&2; exit 1; }
  rm -f "$t"
  u=$HOME/.config/systemd/user; install -d "$u"
  cat > "$u/lead-keys-check.service" <<UNIT
[Unit]
Description=Lead keys: tell the owner lead in #leads when a key is about to expire (stack lead-keys)
[Service]
Type=oneshot
ExecStart=/usr/bin/python3 -I $PWD/lead_keys.py check --post
UNIT
  cat > "$u/lead-keys-check.timer" <<UNIT
[Unit]
Description=Daily lead key expiry check (stack lead-keys)
[Timer]
OnCalendar=*-*-* 15:00:00 UTC
Persistent=true
[Install]
WantedBy=timers.target
UNIT
  systemctl --user daemon-reload
  systemctl --user enable --now lead-keys-check.timer >/dev/null
  python3 -I lead_keys.py list
  ;;
*) echo "lead-keys: nothing to do on $HOMELAB_HOST" ;;
esac
