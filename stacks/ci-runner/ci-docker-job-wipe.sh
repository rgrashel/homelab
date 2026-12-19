#!/bin/sh
# ci-docker-job-wipe.sh: runner job hook (ACTIONS_RUNNER_HOOK_JOB_STARTED and _COMPLETED) on ci-1..4, as the runner
# (uid 1001, group cidockN). Empties the runner's own rootless engine (stack ci-docker) and its workspace before and after
# every job, so no job sees another's containers, volumes or files. Pulled images stay (the preload).
# Never fails a job: every path exits 0. Without the CI_DOCKER_* variables it does nothing. Measured 2026-12-19 on
# australia after a full shirelto integration-test run: 2 s, 0 containers, 0 volumes, 0 workspace entries left.
[ -n "${CI_DOCKER_HOST:-}" ] && [ -n "${CI_DOCKER_WS:-}" ] || exit 0
export DOCKER_HOST="$CI_DOCKER_HOST"
c=$(docker ps -aq 2>/dev/null)
# Fast path for the usual job that never touches the engine: nothing to empty.
if [ -z "$c" ] && [ -z "$(find "$CI_DOCKER_WS" -mindepth 1 -print -quit 2>/dev/null)" ] \
   && [ -z "$(docker volume ls -q 2>/dev/null)" ]; then exit 0; fi
[ -n "$c" ] && docker rm -f -v $c >/dev/null 2>&1
docker network prune -f >/dev/null 2>&1
docker volume prune -af >/dev/null 2>&1
docker builder prune -af >/dev/null 2>&1
docker image prune -f >/dev/null 2>&1
# The runner deletes what it owns; a throwaway container (root in it = cidockN on the host) what the job's containers wrote.
for pass in 1 2; do
  chmod -R u+rwX "$CI_DOCKER_WS" 2>/dev/null; find "$CI_DOCKER_WS" -mindepth 1 -delete 2>/dev/null
  docker run --rm --network none -v "$CI_DOCKER_WS:/ws" alpine:3.22 \
    sh -c 'chmod -R u+rwX /ws 2>/dev/null; find /ws -mindepth 1 -delete 2>/dev/null' >/dev/null 2>&1
done
echo "ci-docker: engine and workspace emptied ($(find "$CI_DOCKER_WS" -mindepth 1 2>/dev/null | wc -l) workspace entries left)"
exit 0
