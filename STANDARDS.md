# Home lab standards

These rules govern how lab infrastructure is changed and operated, and how lab work is reported to Rick. Each rule gives its date and source, with Rick's own words where we have them. All times are UTC.

Lead-to-lead Slack rules are not repeated here. They live in the bridge instructions in `stacks/lead-channel/slack-channel.mjs`: receipts 👀/📥, "FYI:" posts, no thread replies, @rgrashel at the start of a reply, acknowledging requests, and the 10/20-minute reminders.

## Changing infrastructure

<a id="no-hand-patching"></a>

### No hand patching
2026-11-06, Rick: "What is all of this manual file patching???" and "we have to try to not be manually duct-tape-and-rubber-banding solutions together." Also: "solved in the same way across all environments if absolutely possible … no one-off solutions for local until we have exhausted all possible options".
- Find the root cause first. Use the standard, vendor-documented way second.
- Use one mechanism for every host and environment. Prefer network-level fixes over per-host ones.
- Host configuration exists only as files in this repo, applied with `./apply.sh <stack>`. apply.sh refuses uncommitted changes.
- No hand edits on a host without Rick's explicit ask. Say plainly when something is hand-made.
- Known exception: australia's `sim-*` stack still runs from `~/agents/stack/sim`, which is outside the repo (checked 2026-11-27).

<a id="exceptions"></a>

### Exceptions are allowed, and marked
2026-11-10, Rick: "most guidelines and rules... have exceptions here and there. have to balance maintainability and ease-of-use and other things also."
- State the trade-off in one line and recommend the balanced option.
- Mark the exception in the repo with a comment that gives why and when it can be removed (example: `hosts/tasmania/accept-dev-channels.sh`).

<a id="version-pins"></a>

### Check version pins before an apply
2026-11-26: the dev-tools stack pinned Claude Code 2.1.328 while australia-dev ran 2.1.331. Applying it downgraded the host for 22 s.
- Before applying a stack that pins a version, compare the pin with what the host runs.

<a id="check-diff"></a>

### Check the diff before every commit
2026-11-19, Rick: "you should prototype instead of guessing". The trigger was an edit that had failed but was committed and applied anyway.
- Never commit or apply after a failed edit. Read `git diff` first.

## Secrets and destructive actions

<a id="sops"></a>

### Never print secrets; sops key names safely
Rick's standing rule: never print secrets. 2026-11-16: `sops decrypt file | cut -d: -f1` printed a private key, because the lines of a multi-line YAML block have no colon.
- Never pipe decrypted sops into cut, grep or other text tools.
- To see key names, read the encrypted file's top-level keys:

  ```
  grep -E '^[a-z_]+:' secrets.sops.yaml
  ```

  Or parse the decrypted file with python yaml.
- To get a value, use `--extract '["name"]'` into a variable.
- Rick enters tokens and passwords himself with the stacks' `set-*.sh` scripts (hidden input).

<a id="no-pattern-kill"></a>

### Never kill or delete by pattern
2026-11-11, Rick: "Never kill or delete anything by pattern unless you do a grep or sed to see what will be deleted. Always get a list that matches a pattern... and then verify the list." The trigger: `pkill -f` with a pattern containing `||` matched every one of rick's processes on australia, including the engine.
- First list the matches: `pgrep -a`, `ls`/`find` without `-delete`, `docker ps --filter`, `git branch --list`.
- Read the list, then act on exactly those IDs or paths.
- This covers processes, files, containers, volumes and branches.

<a id="deletes"></a>

### Deletes need Rick's yes
Rick's standing rule, in place since September.
- Deleting data, images, volumes, VMs or old copies needs his explicit yes, given directly or relayed by a lead who quotes him.
- Look at the target before deleting it.
- "No partition table and no signature" is not "empty": probe for data first. Source: australia, 2026-11-26.

## CI runners

<a id="runner-labels"></a>

### New labels before workflows use them
2026-11-19: shirelto #992 moved main-only jobs to a label that no runner had yet, and main sat queued. Rick: "these issues used to be picked up within a minute... We are going BACKWARDS."
- Register or relabel the runners first, confirm they listen, and only then let the workflow change merge.
- Keep runner names plain. Since 2026-11-19 the runners are `ci-1`..`ci-4` (label `ci`) and `deploy-1`, `deploy-2` (label `deploy`).

<a id="pr-vs-deploy"></a>

### PR jobs never run on deploy runners
Ruling 0992, a shirelto ruling. Its exact date is not checked here; it is in force as of 2026-11-27.
- Pull-request jobs never go to `deploy` runners. PR and deploy work never share a runner.
- PR runners have no Docker. Only the deploy runners reach the rootless local-docker engine.

<a id="runner-recreate"></a>

### Recreate runners one at a time, when idle
Source: 2026-11-07 and later operations.
- Recreating a runner kills its running job. Before each one, check that it is idle:

  ```
  docker exec <container> pgrep -f Runner.Worker
  ```

- Do one runner at a time. A plain `apply` recreates every runner whose config changed.

## Deploys and checks

<a id="post-deploy-checks"></a>

### Post-deploy checks are not gates
2026-11-08, Rick: "I don't want this. At worst, it ends up being a defect. A defect shouldn't make main red. It should just cause a defect report to be created."
- Deploy gates are only what proves the deploy itself: the apply and the page test.
- Anything that inspects the running system afterwards is observation. Its failure is a defect brief, and it runs outside the gating check runs.

## LiteLLM and engines

<a id="litellm-restart"></a>

### Warn before a LiteLLM apply
2026-11-26: a LiteLLM apply killed five builder attempts. ground-control-lead: "The A/B isn't worth killing live runs."
- Every LiteLLM config apply restarts the container, and requests in flight get a 502.
- Never apply while builders run without telling ground-control-lead in #leads first, so it can pause the loop.
- Batch changes for a quiet moment. Key changes through `/key/update` need no restart.

<a id="lead-grafana"></a>

### Every lead has Grafana and all logs
2026-12-20, Rick: "leads need access to all logs in order to troubleshoot ... make sure that this is made known and available to existing leads and any new leads."
- Each lead session has the `grafana` MCP tools (read-only Loki, Prometheus, dashboards) through LiteLLM with its own `<lead>-mcp` key. stacks/lead-channel/install.sh adds them wherever that key exists.
- A new lead gets the tools when its key is named `<name>-lead-mcp`: run `stacks/litellm/grant-lead-mcp.sh`, then apply lead-channel and restart its session.
- Grafana in a browser: https://grafana.lab.shirelto.com, no login (tailnet Viewer). Every lead's Slack instructions say so.
- Test a new lead with one real log query before calling it done.

<a id="lead-keys"></a>

### Lead keys live in one store
2026-12-20, Rick: "Key management for leads is infrastructure" and "yes, build it" (design agreed with shirelto-lead).
- Keys the leads share are listed in stacks/lead-keys/keys.yaml (owner, users, expiry). Secrets are stored encrypted in stacks/lead-keys/secrets.sops.yaml; certificates are plain files in stacks/lead-keys/files/.
- Leads read them on rick-dev in `~/.config/lead-keys/<name>` (user rick, mode 600). Nobody signs in.
- They are backed up with the homelab repo (GitHub mirror, nightly Kopia/B2). Rick's age key, kept on tasmania and in his password manager, opens the store by itself.
- To add or renew a key: lab-lead runs `tools/lead-keys/set-lead-key.sh <name> <file | - | host:path>` (it reads a file and never prints the key), then commits and applies. A key is only stored after Rick's yes for it in #leads.
- An apply never replaces a certificate on rick-dev with one that expires sooner. It never deletes a key.
- Expiry dates are on Grafana "Lead keys". A daily check tells the owner lead in #leads at 14, 3, 2 and 1 days left and after expiry.
- Shirelto's own app secrets stay in AWS Secrets Manager. This store is only for the leads' keys.

<a id="engine-swaps"></a>

### Engine swaps need Rick's go
2026-10-01, Rick: "Wait, don't run a long test again. I thought you had those results already."
- Each engine swap or long benchmark needs its own go-ahead. Earlier approval covers only that run.
- Answer quick questions from results already measured.

## Time

<a id="utc"></a>

### UTC everywhere
2026-09-27, Rick.
- Every server's own time zone is UTC. Check `timedatectl` when setting up or auditing a host.
- Scheduled jobs are written in UTC.
- Every recorded time (logs, records, issues, notes) is UTC with a `Z`. Converting to local time is the display's job.

## Working style for lab work

<a id="background"></a>

### Long work runs in the background
2026-11-04: a foreground probe left Rick asking "are you awake?"
- Anything that takes more than a few seconds runs in the background, so the lead stays reachable.

<a id="end-to-end"></a>

### Test end to end before "ready"
2026-09-14, Rick: "You should be able to test this before you hand it to me."
- For any agent, harness or integration, run at least one plain request and one tool-using request end to end, then say what was tested.

<a id="prototype"></a>

### Prototype, don't guess
2026-11-19, Rick: "No we are not changing anything else until you get to the bottom of this. And you should prototype instead of guessing."
- Before recommending a tuning change, reproduce it: same image and limits, one variable at a time, several repetitions. Then recommend with the numbers.

<a id="claims"></a>

### Calibrated claims; name the source
2026-10-04 (a review of my wording) and 2026-10-10, Rick: "Where did you source that idea from... and where did you see it worked from prior evidence?"
- Label each claim as measured, inferred or unknown, and name the comparison point.
- A green build is not proof of correctness.
- For a proposal, give its source and test its assumptions with the smallest check first.
- An unmerged, untested upstream diff is a lead, not a deployment option.

<a id="health-report"></a>

### Status answers include the engine
2026-10-15, Rick.
- A health or performance answer about a server includes engine throughput, time to first token and queueing, read from existing metrics, alongside power and temperatures.

## Reporting to Rick

<a id="short-reports"></a>

### Short, and Rick's actions first
2026-09-27, Rick: "Okay, that was a wall of text." 2026-11-13: "You're burying me here. Help me."
- Lead with what Rick must do, if anything. 2026-12-13, Rick (Orca handoff): do not open messages with "nothing needs you".
- Keep to about 5 lines and at most one yes/no question, never a menu.
- Batch progress updates. Give detail only on request.

<a id="commands"></a>

### Commands in code blocks; links clickable
2026-11-11, Rick: "Please put commands in a code block." 2026-11-26: "Clickable links only please."
- Every command for Rick goes in its own fenced block, with the `cd` included.
- 2026-12-13, Rick (Orca handoff): immediately before each command, say in plain words what it is for.
- URLs are plain or Markdown links, never inside a code block.

<a id="guidance-inline"></a>

### Guidance inline
2026-11-11, Rick: "do as much as you can inline to help me".
- Step lists are complete and self-contained.
- Each UI step starts with a direct URL and gives exact field values and paste-ready content.
- Look up facts myself before asking Rick to pick.

<a id="powershell"></a>

### PowerShell-safe commands
2026-09-26: a quoted `crontab -l | sed … | crontab -` wiped Rick's crontab when run from PowerShell.
- Commands for Rick contain no nested quotes and no sed or awk scripts.
- Never pipe into a writer whose failure leaves empty input.
- Put the content in a file and give one quote-free command.
