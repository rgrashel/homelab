# ci-docker (australia): rootless Docker engines for the PR runners

Prototype approved by Rick in #leads on 2026-12-19 (blast-radius review: lab-lead reports, "Blast radius - Docker for
PR runners (0992)"). One rootless engine per PR runner, as unprivileged user `cidockN`; never the deploy runners'
`local-docker` engine. Engines 1-4 are wired into runners ci-1..4 (stack ci-runner, label `ci-docker`) since
2026-12-19; no existing job changes (DOCKER_HOST stays unset unless a job opts in).

Contract for jobs (`runs-on: ci-docker`; the runner provides these variables):
- `DOCKER_HOST=$CI_DOCKER_HOST` (the job sets it); give Floci the same path (`SHIRELTO_DEV_DOCKER_SOCKET`).
- Anything the engine bind-mounts must be under `$CI_DOCKER_WS` (`/srv/ci-docker/N/ws`), same path on host and runner.
- Publish ports on `$CI_DOCKER_BIND_HOST` (192.168.16.1, the engine's default), not 127.0.0.1: the app and tests run
  in the runner container. Take ports from `$CI_DOCKER_PORTS` (MySQL, SMTP, Mailpit UI, S3, API, UI, agent runner;
  `4N306 4N025 4N825 4N333 4N080 4N174 4N081`) so runners never race for one (shirelto: SHIRELTO_DEV_CANONICAL_PORTS).
- Images come through the Docker Hub cache (:5006, mirror) and the MCR cache (`australia.tail6fa71e.ts.net:5008/playwright:v1.66.1-noble`).
- Playwright-Java: set `PLAYWRIGHT_NODEJS_PATH` to the runner's node (the bundled driver needs libatomic, absent in the image).
- Every job starts and ends with an empty engine and workspace (`ci-docker-job-wipe.sh` runner hook, as the runner, 2 s);
  pulled images stay. `ci-docker-wipe N` (root, on australia) does the same by hand.
