# ci-docker (australia): rootless Docker engines for the PR runners

Prototype approved by Rick in #leads on 2026-12-19 (blast-radius review: lab-lead reports, "Blast radius - Docker for
PR runners (0992)"). One rootless engine per PR runner, as unprivileged user `cidockN`; never the deploy runners'
`local-docker` engine. Prototype = engine 1 only, used by no runner yet.

Contract for jobs (shirelto's CI mode):
- `DOCKER_HOST=unix:///srv/ci-docker/N/docker.sock`; give Floci the same path (`SHIRELTO_DEV_DOCKER_SOCKET`).
- Anything the engine bind-mounts must be under `/srv/ci-docker/N/ws`, which the runner sees at the same path.
- Publish ports on `192.168.16.1` (the engine's default), not 127.0.0.1: the app and tests run in the runner container.
- Images come through the Docker Hub cache (:5006, mirror) and the MCR cache (`australia.tail6fa71e.ts.net:5008/playwright:v1.66.1-noble`).
- `ci-docker-wipe N` (root) removes containers, networks, volumes and build cache; pulled images stay.
