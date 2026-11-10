#!/usr/bin/env bash
# register.sh [runner|runner2|runner3]   Reads a registration token from standard input and registers the named runner
# service (default: runner). The token is not printed.
cd "$(dirname "$0")" || exit 1
SVC=${1:-runner}
case "$SVC" in runner|runner2|runner3) ;; *) echo "usage: register.sh [runner|runner2|runner3]"; exit 2;; esac
read -r TOKEN
TOKEN=$(printf '%s' "$TOKEN" | tr -d '\r\n ')
[ -n "$TOKEN" ] || { echo "no token on standard input"; exit 2; }
docker compose run --rm --no-deps "$SVC" register "$TOKEN" 2>&1 | grep -v -i "token"
docker compose up -d --force-recreate "$SVC" && sleep 6 && docker compose logs --tail 5 "$SVC"
