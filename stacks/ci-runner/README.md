# CI runners for the shirelto org (homelab stack `ci-runner`, host australia)

Since 2026-11-10 this lives in the homelab repo and is applied with `./apply.sh ci-runner` (deployed to
`~/.homelab/stacks/ci-runner` on australia). Run build.sh / register.sh there. The old `~/ci-runner` folder is retired.

Three GitHub Actions runners in containers on australia, `australia`, `australia-2` and `australia-3`, all carrying
the label `australia`. Each runs one job at a time, so three jobs go side by side instead of queueing. None has
access to the host's files: only its own five volumes (its identity, its work folder, the Java tool cache, the
Maven cache, the Terraform provider cache at `/home/runner/.terraform.d/plugin-cache` for shirelto #621). No
capabilities, 24 processors, 12 GB each.

- Build the image: `bash build.sh`
- Register once per runner: `bash register.sh` (the first), `bash register.sh runner2` or `bash register.sh runner3`,
  with an org runner registration token on standard input (GitHub: organizations/shirelto/settings/actions/runners/new)
- Changing a running runner's volumes recreates it, which kills the job it is running: `docker compose up -d
  --no-deps --force-recreate <service>` one at a time, when `docker exec <container> pgrep -f Runner.Worker` finds nothing.
- Start / stop both: `docker compose up -d` / `docker compose down`
- Logs: `docker logs -f ci-runner` or `docker logs -f ci-runner-2`

The workflow uses these runners when the repository variable `CI_RUNS_ON` is `australia`. Delete the variable and CI
runs on GitHub's machine again, with no commit.
