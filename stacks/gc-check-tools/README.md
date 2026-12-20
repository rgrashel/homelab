# gc-check-tools (tasmania)

What ground-control-v2's agent checks need beyond Java/Node, for the user ground-control (uid 2001), built 2026-12-14
for the v1 -> v2 cutover (dev-lead's pre-cutover list in #leads). Apply: `./apply.sh gc-check-tools` (after
`host-packages` for uidmap/slirp4netns, and after `ground-control-v2`, whose tools.sh installs the Node used here).

| What | Where (what v2 sets in its sandbox) |
|---|---|
| actionlint 1.7.12 (= runners' pin, SHA-256 checked), added 2026-12-20: v2's workflow check passed silently without it | `/home/ground-control/.local/bin/actionlint`, ON v2's PATH |
| shellcheck 0.11.0 (= dev-tools/runner pin, SHA-256 checked), added 2026-12-20 for actionlint's `run:` checks; both mains measured clean first | `/home/ground-control/.local/bin/shellcheck`, ON v2's PATH |
| terraform 1.16.4 (= ci-runner pin, SHA-256 checked) | `/home/ground-control/.local/opt/terraform/terraform`, deliberately OFF v2's PATH since 2026-12-14 (option a: v2 skips its terraform checks, CI runs them) |
| Terraform provider cache (empty dir, filled by runs) | `TF_PLUGIN_CACHE_DIR=/home/ground-control/.terraform.d/plugin-cache` |

- Removed on Rick's yes 2026-12-14: the rootless Docker engine (homelab-gc-dockerd.service, now disabled, stopped and
  no longer shipped; its old unit file stays inert in /etc/systemd/system because homelab-install-units cannot delete
  files) and the Playwright browsers. Nothing used them: the only containers ever started were this stack's own
  verify runs, and v2's agent sandbox masks the docker socket. setup.sh deletes the leftover data on each apply.
- Not provided: the runners' provider mirror (`stacks/ci-runner/terraformrc`); providers come from the registry into
  the plugin cache.
- Verify again: `sudo -n systemctl start homelab-gc-check-tools-verify.service`, then
  `sudo -n journalctl -u homelab-gc-check-tools-verify.service -o cat | grep -E '^(PASS|FAIL|verify:)'`.
