#!/usr/bin/env bash
# wipe.sh N   Remove everything a job left on PR engine N: containers, networks, volumes, build cache, and the
# job's files in /srv/ci-docker/N/ws. Pulled images
# stay (the next job reuses them); only dangling images go. Run as root (apply / runner hook later).
set -euo pipefail
N=${1:?usage: wipe.sh N}; U=cidock$N; export DOCKER_HOST=unix:///srv/ci-docker/$N/docker.sock
d() { sudo -u "$U" DOCKER_HOST=$DOCKER_HOST docker "$@"; }
ids=$(d ps -aq); [ -z "$ids" ] || d rm -f $ids >/dev/null
d network prune -f >/dev/null
d volume prune -af >/dev/null
d builder prune -af >/dev/null 2>&1 || true
d image prune -f >/dev/null   # dangling only: pulled images stay for the next job (disk watched separately)
find "/srv/ci-docker/$N/ws" -mindepth 1 -delete   # that exact folder only
echo "engine $N wiped: $(d ps -aq | wc -l) containers, $(d volume ls -q | wc -l) volumes, $(d images -q | wc -l) images kept"
