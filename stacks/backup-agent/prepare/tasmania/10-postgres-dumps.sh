#!/usr/bin/env bash
# Before tasmania's nightly Kopia snapshot: dump the PostgreSQL databases (a file copy of a running database is not
# safe) into /srv/backup/stage/<stack>/, which the snapshot includes. Their raw data volumes are skipped (IGNORE).
set -euo pipefail
stage=/srv/backup/stage
dump() {  # dump <stack> <container> <user> <db>
  install -d -m 700 "$stage/$1"
  docker exec "$2" pg_dump -U "$3" -d "$4" -Fc > "$stage/$1/$4.pgdump.tmp"
  mv "$stage/$1/$4.pgdump.tmp" "$stage/$1/$4.pgdump"
}
dump mattermost mattermost-postgres mmuser mattermost
dump litellm litellm-postgres litellm litellm
