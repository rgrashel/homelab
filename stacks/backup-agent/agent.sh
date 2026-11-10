#!/bin/sh
# Runs inside the Kopia container (homelab-backup.service): connect to the lab's repository server once, then
# snapshot each configured path (host / is mounted read-only at /host). Retention and compression come from the
# server's global policy. Exits non-zero if any path failed, so systemd and monitoring see it.
set -u
if ! kopia repository status >/dev/null 2>&1; then
  kopia repository connect server --url=https://backup.lab.shirelto.com:443 \
    --override-username=root --override-hostname="$HOMELAB_HOST" >/dev/null || exit 1
fi
rc=0
for p in $PATHS; do
  src=/host$p
  [ -e "$src" ] || { echo "skip $p (missing)"; continue; }
  kopia policy set "$src" --one-file-system=true >/dev/null
  echo "$IGNORE" | tr '|' '\n' | while read -r pat; do [ -n "$pat" ] && kopia policy set "$src" --add-ignore="$pat" >/dev/null; done
  if kopia snapshot create "$src" --description="homelab-backup" >/tmp/out 2>&1; then echo "ok   $p: $(tail -1 /tmp/out)"
  else rc=1; echo "FAIL $p:"; tail -5 /tmp/out; fi
done
exit $rc
