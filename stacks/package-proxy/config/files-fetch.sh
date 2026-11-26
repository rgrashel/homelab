#!/bin/sh
# Download each pinned file once into /srv/files/<path> and check its sha256; any mismatch fails (so the stack fails).
set -eu
grep -vE '^\s*(#|$)' "$1" | while read -r url sum path; do
  f=/srv/files/$path
  if [ -f "$f" ] && echo "$sum  $f" | sha256sum -c -s; then continue; fi
  mkdir -p "$(dirname "$f")"
  wget -q -O "$f.part" "$url"
  echo "$sum  $f.part" | sha256sum -c -s || { echo "sha256 mismatch for $url" >&2; rm -f "$f.part"; exit 1; }
  chmod 644 "$f.part"; mv "$f.part" "$f"; echo "fetched $path"
done
