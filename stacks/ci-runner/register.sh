#!/usr/bin/env bash
# register.sh [service...]   Reads ONE registration token from standard input and registers each named runner service
# (runner, runner2 ... runner6; default: runner). One token registers several runners within its hour. Not printed.
cd "$(dirname "$0")" || exit 1
[ $# -gt 0 ] || set -- runner
for SVC in "$@"; do case "$SVC" in runner|runner[2-6]) ;; *) echo "usage: register.sh [runner|runner2..runner6]..."; exit 2;; esac; done
read -r TOKEN
TOKEN=$(printf '%s' "$TOKEN" | tr -d '\r\n ')
[ -n "$TOKEN" ] || { echo "no token on standard input"; exit 2; }
for SVC in "$@"; do
  docker compose run --rm --no-deps "$SVC" register "$TOKEN" 2>&1 | grep -v -i "token"
  docker compose up -d --force-recreate "$SVC" && sleep 6 && docker compose logs --tail 3 "$SVC"
done
