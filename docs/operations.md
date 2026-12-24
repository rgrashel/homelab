# Operations and recovery

[Home](../README.md) · [Stacks](stacks.md) · [Condition report](review-2026-12-22.md) · [Standards](../STANDARDS.md)

Use the stack files to establish intent. Check processes, units, routes and recent results to establish what actually runs. When they differ, record the date and both sources before changing anything.

## People, accounts and session ownership

| Responsibility | Owner and location | Boundary |
|---|---|---|
| Hosts, network, capacity, monitoring, keys, managed access | lab-lead, Codex Astra in Orca on Tasmania | Maintain this repository and the lead profiles. Keep application work with its lead. |
| Shirelto application and checkout | shirelto-lead, Codex Astra in Orca on rick-dev | The lead manages Git updates in the active workspace, verifies local files and files agreed briefs. |
| Development loop and issue processing | ground-control-lead, Claude Code in Orca on rick-dev | Coordinate active work before interrupting runners, the gateway or automation. The v2 daemon runs separately as ground-control on Greenland. |
| Approval and identity | Rick | Personal logins stay personal. Follow the [standards](../STANDARDS.md) for destructive changes, shared key storage and engine swaps. |

**Session path.** A user’s systemd `lead-session@<lead>.service` launches the configured engine in Orca. The [Tasmania](../stacks/lead-channel/env/tasmania.env) and [rick-dev](../stacks/lead-channel/env/rick-dev.env) profiles select the user, project, engine and conversation. Orca uses ports 6769 and 6768 respectively. The two project leads share the Linux account `rick` on rick-dev. Profile separation does not isolate files at the operating-system level. The [old VM profile](../stacks/lead-channel/env/australia-dev.env) has an empty lead list.

**Troubleshooting a lead.** Check the right user’s Orca and session units, the terminal handle and the resumed conversation. Check the bridge and inbox logs under that user’s `~/.local/state/lead-channel/` without exposing message contents or credentials. Read the [Slack rules](../stacks/lead-channel/slack-channel.mjs) for receipts and handoffs. Coordinate a restart with that lead in #leads, preserve the conversation and working files, then verify message delivery and tool discovery. Avoid launching a second copy of the same bot.

**Tools.** The [lead installer](../stacks/lead-channel/install.sh) builds client settings. LiteLLM provides the filtered official GitHub MCP server under the GitHub App, separate Ground Control `lead_tools`, and read-only Grafana access. Shirelto’s Git reads use the [repository-scoped App helper](../stacks/lead-channel/files/git-credential-lead-read) in the managed profile. Writes go through GitHub MCP. Normal shells outside the profile can have different credentials. Check the effective helper without requesting or printing a token. The [build settings](../stacks/dev-tools/caches.env) point to Australia’s shared caches.

### Attaching files to a Ground Control brief

In the managed Shirelto or Ground Control shell on rick-dev, pass the approved local files to [gc2-upload](../stacks/gc2-lead-token/gc2-upload). Quote paths containing spaces.

```sh
gc2-upload "desktop.png" "phone.png"
```

Check each returned filename and byte count. Pass the matching `uploads[].upload_id` values to Ground Control’s `open_brief` in `attachment_ids`. Uploading alone opens no issue. If delivery is uncertain, check for an existing upload before sending the same files again.

The command uses curl to post only to Ground Control’s `/mcp/uploads` endpoint over HTTPS. Curl loads the [existing lab service credential](../stacks/gc2-lead-token/install.sh) directly. Keep credentials out of prompts, command arguments, logs and shell variables. The command runs with the caller’s permissions. Both profiles share the existing account access, including the wider privileges of the service credential.

### Managed Codex Slack delivery

Lab-lead on Tasmania and Shirelto on rick-dev each have a [background reader](../stacks/lead-channel/background/README.md) that records messages outside the active Orca conversation. In the managed profile check `lead-slack pending` for unresolved work and `lead-slack recent` for corrections and decisions. A pending request gets 👀. Send the verified answer with `lead-slack answer ID` using standard input. A copied FYI gets 📥. Shirelto review stops and linked urgent escalations stay open for follow-through.

## Tracing a failure

| Symptom | Follow these dependencies |
|---|---|
| Several sites fail together | Check the client’s Tailscale connection, [split DNS](../stacks/lab/dnsmasq/lab.conf), the lab node, wildcard certificate and [Caddy](../stacks/lab/caddy/Caddyfile). Check Tasmania’s disk and containers before restarting individual backends. |
| One site fails | Compare the route, backend listener, current host and intended state. A 401 from Kopia is an authentication challenge. Unsloth can return 502 while deliberately parked. |
| Model requests queue or stall | Inspect [LiteLLM](../stacks/litellm/config/config.yaml) for the chosen model, then the [engine proxy](../stacks/engine-proxy/install.sh) and selected boot unit. Compare generation rate, first-token latency, queue, power and temperatures for the same window. |
| A brief fails or the board stops moving | Follow the gateway’s `lead_tools` URL to [v2](../stacks/ground-control-v2/README.md) on Greenland. Check its service, updater, pause state and worker settings with the owning lead. The v1 files on australia-dev do not identify the live route. |
| CI queues or a local deployment fails | Check runner registration and busy state, [runner roles](../stacks/ci-runner/compose.yaml), [package caches](../stacks/package-proxy/compose.yaml), [registry](../stacks/local-registry/compose.yaml) and [local Docker](../stacks/local-docker/install.sh). Only deployment runners use the rootless localdeploy socket. |
| A graph is empty | Compare Prometheus `up` with the [target list](../stacks/monitoring/prometheus/prometheus.yml). Check the metric name against the active engine. Grafana’s [generator](../stacks/monitoring/grafana/make-dashboards.py) owns generated dashboards. Check Alloy and Loki separately for logs. |

**Model routing.** The default DeepSeek route uses Australia’s [Flare](../stacks/flare-engine/install.sh) engine. The Greenland-specific route uses [EXL3](../stacks/ds41-greenland/README.md). Each host exposes its engine at port 30000 through its own forwarding mechanism. Several older installers can change boot ownership. Verify enabled user units and the running container before touching any of them. Use the [download](../stacks/model-dl/README.md) and [import](../stacks/model-import/README.md) procedures for model files. Inter-host model transfers use removable media.

**Monitoring.** Tasmania collects Prometheus metrics with 90-day retention and [Loki logs](../stacks/monitoring/loki/loki.yaml) with 30-day retention. [Alloy](../stacks/alloy/HOSTS) covers the physical machines. Node metrics cover those three and rick-dev. DCGM and engine metrics cover Australia and Greenland. A healthy scrape does not establish that the application works. Check the [brief latency watcher](../stacks/brief-check-watch/) and [expiry timer](../stacks/lead-keys/install.sh) separately.

## Repository map

| Location | How to use it |
|---|---|
| [Host files](../hosts/) | Tasmania holds the [admin SSH map](../hosts/tasmania/ssh_config.lab-lead), bootstrap scripts and historical storage migrations. Australia’s scripts cover VM disk setup and moves. A past migration script is not a recurring maintenance task. |
| [Stack files](../stacks/) | Start with the [directory](stacks.md). Read `HOSTS`, the per-host settings, `compose.yaml` or `install.sh`, and any secret renderer or post-apply hook. Source files are inputs. Generated `.env` and `secrets/` are local outputs. |
| [Tools](../tools/) | [Headless browser](../tools/browser/browse) for UI checks, [Tailscale client](../tools/tailscale/ts-api.sh) for tailnet administration and [lead key intake](../tools/lead-keys/set-lead-key.sh) for approved key storage. The [older reader setup](../tools/github/set-leads-app.sh) describes a different GitHub App from the active gateway. |
| [Encryption policy](../.sops.yaml) | Check recipients by source path. The control user’s age identity lives under `~/.config/sops/age/`. Some recovery inputs are Rick-only. Never commit decrypted values or assume one identity can open every stack. |

## Changing the lab

1. On Tasmania as lab-lead, identify the stack, its `HOSTS`, the installer’s per-host branches, the intended Linux account and any upstream inputs. Inspect current versions, active jobs and the [applicable standards](../STANDARDS.md). Check dependencies outside the stack too. For example, lead-channel reads settings from dev-tools and LiteLLM.
2. Edit tracked sources in `~/homelab`. Review the diff and test the smallest relevant case. Commit and push main to the local origin. Check the [mirror hook](../stacks/homelab-mirror/post-receive) and compare the remote main commit when continuity matters. Mirroring runs asynchronously.
3. For a host change use `./apply.sh <stack> <host>` from that checkout. Omitting the host targets every listed machine. Remote user-specific installs use `APPLY_USER` only when that stack calls for it. Example owners for lead-channel are lab-lead locally and rick remotely on rick-dev. Docs alone require no host apply.
4. [The script](../apply.sh) checks the selected stack, hosts and itself for uncommitted files. It renders applicable secrets on Tasmania. Remote copies go to the target account’s `~/.homelab/stacks/<stack>` via rsync with deletion of extra files. Keep persistent data outside that tree. Compose removes orphan containers. Host installers can restart services, change boot behavior or disable retired units.
5. Verify the intended service, its consumer and a meaningful operation. Record host, account, revision, evidence and UTC time. To back out a configuration change, review a revert commit and apply it to the same target after checking compatibility. Data migrations and persistent volumes need separate recovery decisions.

Coordinate LiteLLM changes with ground-control-lead before interrupting builds. Change runners one at a time while idle. A stack-wide apply can recreate several at once. The [v2 updater](../stacks/ground-control-v2/systemd/) manages application releases independently of the homelab Git revision. Never run a blanket apply to reconcile the directory.

## Data protection and recovery

**Coverage warning.** [The December review](review-2026-12-22.md) found a gap between Tasmania’s configured home paths and the active lab-lead account. Confirm the current paths and a recent restore before relying on the backup for that account.

| Layer | What protects it | Important limits |
|---|---|---|
| Configuration | Local bare repo on Tasmania and [private GitHub mirror](https://github.com/rgrashel/homelab) | Both track Git content. A mirrored deletion can propagate. Neither captures untracked work, rendered files or the running database. |
| Secrets and keys | SOPS-encrypted source, separate age identities, [lead key metadata](../stacks/lead-keys/keys.yaml) and [expiry checks](../stacks/lead-keys/install.sh) | Confirm the correct recovery identity is available independently. Never expose private values in the guide, terminal output or logs. Use [approved key handling](../STANDARDS.md#lead-keys). |
| Nightly sources | [Five host manifests](../stacks/backup-agent/env/) feed [Kopia](../stacks/backup-agent/agent.sh) at 03:30Z with up to 30 minutes of random delay | Selected paths with exclusions and a single-filesystem policy. Missing paths can be skipped successfully. VM images are outside the file snapshots. |
| Application state | [LiteLLM PostgreSQL dump](../stacks/backup-agent/prepare/tasmania/10-postgres-dumps.sh) on Tasmania and [v2 SQLite copy](../stacks/backup-agent/prepare/greenland/10-gc2-state.sh) on Greenland | Both use each host’s `/srv/backup/stage`. Verify the actual staged file and its age. A directory snapshot alone cannot prove freshness. |
| Repository and offsite | [Kopia storage](../stacks/backup/env/tasmania.env) at `/srv/backup/kopia` on Tasmania. [B2 sync](../stacks/backup/systemd/homelab-backup-offsite.service) at 06:00Z | The mirror propagates deletions. [Retention](../stacks/backup/post-apply.sh) requests 10 latest, 14 daily, 8 weekly, 12 monthly and 3 annual snapshots. The [Tasmania exclusions](../stacks/backup-agent/env/tasmania.env) include Prometheus data and raw PostgreSQL volumes. |

### Host-level snapshot scope

The [per-host files](../stacks/backup-agent/env/) define the exact includes and ignores. The following summarizes them at the December review.

| Host | Sources | What to check before relying on them |
|---|---|---|
| [tasmania](../stacks/backup-agent/env/tasmania.env) | Staging, Docker volumes, selected former account directories and /etc | Verify the active lab-lead account separately. Prometheus history is excluded. |
| [australia](../stacks/backup-agent/env/australia.env) | Rick’s and mailsync’s homes, /etc and /opt | Neither the VM disk pool nor local deployment state under /srv is a listed source. |
| [greenland](../stacks/backup-agent/env/greenland.env) | Staging, Rick’s home and /etc | Verify the staged v2 database. Model storage under /data is outside these paths. |
| [australia-dev](../stacks/backup-agent/env/australia-dev.env) | Rick’s home and /etc | Check ownership of remaining Ground Control data. Its dedicated home is absent. |
| [rick-dev](../stacks/backup-agent/env/rick-dev.env) | Rick’s home, two project lead homes and /etc | The ignore list skips `.local` and build caches. Verify any essential user state placed there. |

### Recovery sequence

1. Identify the affected service and recovery point. Preserve the current state. Compare the configured source with the latest successful snapshot, including exclusions and database preparation. Check the last offsite result independently.
2. Start with an isolated recovery location. If Tasmania is unavailable, recover the repository, access to the correct age identity and access to Kopia independently. The [host bootstrap scripts](../hosts/tasmania/) cover individual tasks such as installing Docker and SOPS. Review them against the current host and account before use.
3. Restore selected files to a separate destination first. Compare contents, ownership and permissions. Validate a database dump or SQLite copy offline. Keep a recovered scheduler, runner or Slack bot disconnected until its original instance is accounted for.
4. Plan cutover with the service owner. Avoid duplicate Tailscale identities, writers and updaters. Validate service data, routing and the next backup before closing the incident. The [monitoring](../stacks/monitoring/restore.sh) and [LiteLLM](../stacks/litellm/restore.sh) restore scripts expect the older Greenland layout. They do not restore current Kopia snapshots.

This is a recovery checklist. The December review inspected metadata without performing a restore or failover.
