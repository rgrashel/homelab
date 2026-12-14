# gc-check-tools (tasmania)

What ground-control-v2's agent checks need beyond Java/Node, for the user ground-control (uid 2001), built 2026-12-14
for the v1 -> v2 cutover (dev-lead's pre-cutover list in #leads). Apply: `./apply.sh gc-check-tools` (after
`host-packages` for uidmap/slirp4netns, and after `ground-control-v2`, whose tools.sh installs the Node used here).

| What | Where (what v2 sets in its sandbox) |
|---|---|
| rootless dockerd (`homelab-gc-dockerd.service`, system unit, User=ground-control) | `DOCKER_HOST=unix:///run/user/2001/docker.sock` |
| terraform 1.16.4 (= ci-runner pin, SHA-256 checked) | `/home/ground-control/.local/opt/terraform/terraform`, deliberately OFF v2's PATH since 2026-12-14 (option a: v2 skips its terraform checks, CI runs them) |
| Terraform provider cache (empty dir, filled by runs) | `TF_PLUGIN_CACHE_DIR=/home/ground-control/.terraform.d/plugin-cache` |
| Playwright 1.64.1 Chromium (= shirelto src/smoke pin) | `PLAYWRIGHT_BROWSERS_PATH=/home/ground-control/.cache/ms-playwright` |

- Why a system unit: lab-lead's sudo has no `loginctl`, so ground-control has no linger and no user@2001. The unit
  creates `/run/user/2001` itself (RuntimeDirectory). If ground-control ever gets linger or a logind session, logind
  mounts a tmpfs over `/run/user/2001` and hides the socket: then move to a user unit like `stacks/lead-users`.
- cgroupfs driver (daemon.json): without user@2001 there is no systemd user manager, and the systemd driver failed
  every container start (no user-2001.slice, measured 2026-12-14). So `docker run --memory/--cpus` limits do not apply.
- Images and volumes live in `~ground-control/.local/share/docker`; containers get at most ground-control's rights.
- Not provided: the runners' provider mirror (`stacks/ci-runner/terraformrc`); providers come from the registry into
  the plugin cache.
- Verify again: `sudo -n systemctl start homelab-gc-check-tools-verify.service`, then
  `sudo -n journalctl -u homelab-gc-check-tools-verify.service -o cat | grep -E '^(PASS|FAIL|verify:)'`.
