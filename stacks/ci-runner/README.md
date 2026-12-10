# CI runners for the shirelto org (homelab stack `ci-runner`, host australia)

Since 2026-11-10 this lives in the homelab repo and is applied with `./apply.sh ci-runner` (deployed to
`~/.homelab/stacks/ci-runner` on australia). Run build.sh / register.sh there. The old `~/ci-runner` folder is retired.

Six GitHub Actions runners in containers on australia: ci-1..ci-4 (label `ci`, pull requests and CI) and deploy-1,
deploy-2 (label `deploy`); compose.yaml has the details. Each runs one job at a time. None has access to the host's
files except the deploy runners' local-docker and local-state folders: each has its own volumes (identity, work
folder, Java tool cache, Maven cache, Terraform provider cache, npm/Playwright cache). No capabilities, 24
processors, 14 GB each, and a 4 GB in-memory folder `/home/runner/mysql-mem` where `ci-mysql-start` keeps the job's
MySQL data (2026-12-10; in memory the migrations' DDL no longer waits on disk flushes).

- Build the image: `bash build.sh`
- Register once per runner: `bash register.sh` (the first), `bash register.sh runner2` or `bash register.sh runner3`,
  with an org runner registration token on standard input (GitHub: organizations/shirelto/settings/actions/runners/new)
- Changing a running runner's volumes recreates it, which kills the job it is running: `docker compose up -d
  --no-deps --force-recreate <service>` one at a time, when `docker exec <container> pgrep -f Runner.Worker` finds nothing.
- Start / stop both: `docker compose up -d` / `docker compose down`
- Logs: `docker logs -f ci-runner` or `docker logs -f ci-runner-2`

The workflow uses these runners when the repository variable `CI_RUNS_ON` is `australia`. Delete the variable and CI
runs on GitHub's machine again, with no commit.
