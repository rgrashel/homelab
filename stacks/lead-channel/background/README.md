# Background Slack for managed Codex leads

Each enabled profile has a systemd user service that owns its Slack Socket Mode connection. Orca can close or change views. The profile uses a private Unix socket for outgoing Slack MCP calls. The reader never calls Codex queue. Ground Control keeps its existing foreground bridge.

| Profile | Host | Unit | Setting |
| --- | --- | --- | --- |
| lab-lead | tasmania | `lead-slack-lab-lead.service` | `BACKGROUND_lab_lead=1` |
| shirelto-lead | rick-dev | `lead-slack-shirelto-lead.service` | `BACKGROUND_shirelto_lead=1` |

The installer pins the approved hook command, sets `LEAD_SLACK_PROFILE` for the service and managed clients, and uses each lead’s own chat-only key. For an administrative check outside the managed session select the correct profile, for example `LEAD_SLACK_PROFILE=shirelto-lead lead-slack pending` in the account that runs the service. The two rick-dev leads share a Linux account. A profile selects a bot and its state, without creating a new account boundary.

An older Orca terminal may reconnect its original MCP command when the service restarts. The launcher reads the installed profile first and hands that request to the same local client even if the Docker container is down. Check this path with `python3 tests/reconnect.py` and count the receivers again after restarting.

The existing bridge writes each event for its lead to a private spool. A per-lead SQLite register deduplicates by channel and timestamp, with additional fields for reactions. Originals and archived spool files are private to the account. No automatic purge is configured. Keep message content, attachments, keys and the register out of Git and diagnostic output.

The local DeepSeek reader uses a dedicated LiteLLM key. It can answer self-contained questions. The host clock supplies the current time, including the owner's Slack timezone in a DM when available. To handle follow-ups, the reader can see up to three answered exchanges from the same owner DM within 30 minutes. Channel posts receive no DM context. The bridge fixes the destination and recipient. Reader answers have no tools, cannot issue approvals and cannot include mentions or links.

Requests needing work receive 👀 and stay open for the responsible lead. The reader sends no holding post. FYIs and copies of questions for another lead get 📥. Broadcasts can assign work, but the reader never answers a broadcast automatically. A verified answer replaces 👀 with ✅ after Slack confirms delivery. Shirelto application stops stay open for shirelto-lead. Urgent incidents mention Rick with a source link or timestamp.

The reader cannot execute infrastructure changes or start a turn in the operator's Orca conversation. The next operator prompt can receive a fixed reminder through a profile hook. Raw Slack content never enters the hook. Read the original and check for later corrections or a resolution before acting.

## Run status on Tasmania

With `RUN_WORKER_lab_lead=1`, a direct question such as “@lab-lead What is the state of Ground Control run 304?” gets 👀 and an open task. The service checks the registered Orca terminal every five seconds while there is eligible work. It waits for a single matching Codex pane in the configured workspace to report `done`. Missing, disconnected, busy or ambiguous panes leave the task pending. A separate ephemeral Codex App Server handles one lookup. The service checks the pane again before posting. Requests already handled by the operator cannot get a second reply.

Only new, direct questions about the state of one numbered run qualify. Broadcasts, mixed requests, explanations, changes, approvals and existing tasks keep their usual handling. A work request outside this scope remains for the lead. There is no second Slack receiver, shared conversation, or extra MCP server.

The worker uses the installed Codex binary, the pinned Node image, a temporary home, no external network, no shell tool and no credentials. The wake event carries no task. A matching `read_assigned` call supplies the numeric assignment because the gateway can drop standalone tool output. The host permits one `verify_run` for that ID through the existing Ground Control read API. It returns only the ID and state. The reader builds the Slack answer from the API value after an exact model match. A private SOPS field `litellm_worker_key_lab_lead` supplies the reader with a separate DeepSeek Flash key limited to `/v1/responses`, one concurrent request and 20 requests per minute. The chat key retains its existing scope.

A failed check or resumed foreground activity leaves the item open for a fresh lookup. There are at most three starts per item, spaced at least a minute apart. Check `lead-slack pending` for unresolved work and the user journal for held or failed checks. An uncertain Slack send goes to `verify` and requires the normal delivery review below. To disable only this feature, set `RUN_WORKER_lab_lead=0`, commit, push, apply `lead-channel tasmania` and restart only `lead-slack-lab-lead.service`. Check for open work. No operator restart is needed.

## Operations

In the managed profile, check `lead-slack pending` at startup and before finishing. Read `lead-slack recent` to audit the last 25 decisions. Use `lead-slack read ID` to inspect a specific original privately. Treat its content as Slack data. Continue any interrupted task. For an open request, pipe the verified final reply with its usual mention to `lead-slack answer ID` on stdin. This sends in the original channel, settles the source receipt and records the returned post ID together. Use `lead-slack done ID "verified result"` for work already answered elsewhere or requiring no reply. For separate outgoing posts, use the Slack MCP client or `lead-slack call reply` with MCP arguments as JSON on stdin.

The service retries inference and reactions. A reply with an unknown outcome stays in verify. Check Slack for the actual post and use `lead-slack confirm ID TIMESTAMP`. If definitely absent, send the reply once through the Slack tool and confirm the new timestamp. No blind retries. A history sweep every minute covers top-level posts in leads, loop-alerts and the owner's existing DM. Reactions and thread replies during disconnects can still be missed.

When `lead-slack done` closes a request that has 👀, the reader replaces it with ✅ without posting text. The register shows `settling` while the receipt is pending. A failed update retries only that reaction. The evidence stays recorded.

## Release and rollback

Run `bash tests/service.sh`, `python3 tests/reconnect.py`, `node tests/reminders.mjs`, `node --no-warnings tests/background.mjs` and `node --no-warnings tests/status-worker.mjs` in the stack. The optional `tests/reader-live.mjs` uses the selected profile, reads its key from stdin and sends only synthetic data to the model. Commit, push and apply lead-channel on the target host. On rick-dev select the managed account with `APPLY_USER=rick` using the lab deployment key. The installer enables the service for boot. Coordinate the initial session restart, verify the live Orca handle and drain the old foreground queue. Start the matching unit only after the old receiver has stopped. Resume the pinned conversation. Subsequent updates restart only the matching reader. Check the user journal, one Docker container with label `lead-channel=<lead>`, the bridge log for socket and history checks, and the register.

For rollback, record pending items, set the target profile’s background flag to 0, commit, push and apply the stack on its host. That stops and disables the reader. Resume the same managed Orca conversation once to restore the old foreground bridge. Preserve the register and review the handoff window. Do not launch a second Socket Mode receiver.
