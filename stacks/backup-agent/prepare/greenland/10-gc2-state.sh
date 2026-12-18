#!/usr/bin/env bash
# Before greenland's nightly Kopia snapshot: a consistent copy of ground-control-v2's SQLite state (stack
# ground-control-v2; the daemon writes it while running, so a file copy is not safe) into
# /srv/backup/stage/ground-control-v2/, which the snapshot includes. Added 2026-12-18 with the v2 move (Rick: back it up).
set -euo pipefail
db=/home/ground-control/.local/share/ground-control-v2/state.db
out=/srv/backup/stage/ground-control-v2
[ -f "$db" ] || { echo "gc2-state: no $db, skipped"; exit 0; }
install -d -m 700 "$out"
python3 - "$db" "$out/state.db.tmp" <<'PY'
import sqlite3, sys
src = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True, timeout=60)
dst = sqlite3.connect(sys.argv[2])
src.backup(dst)
ok = dst.execute("pragma integrity_check").fetchone()[0]
dst.close()
sys.exit(0 if ok == "ok" else f"gc2-state: integrity_check {ok}")
PY
mv "$out/state.db.tmp" "$out/state.db"
