# Lab-lead Slack on Tasmania

With `BACKGROUND_lab_lead=1`, a systemd user service owns the single Slack Socket Mode connection. Orca can close or change views. The managed profile uses the service's private Unix socket for outgoing Slack MCP calls. The reader never calls Codex queue. Other profiles keep their current bridge.

An older Orca terminal may reconnect its original MCP command when the service restarts. The launcher reads the installed profile first and hands that request to the same local client even if the Docker container is down. Check this path with `python3 tests/reconnect.py` and count the receivers again after restarting.

The existing bridge determines which events belong to lab-lead. It writes each one to a private spool. A local SQLite register deduplicates by channel and timestamp, with additional fields for reactions. Originals and archived spool files are private to the account. No automatic purge is configured. Keep message content, attachments, keys and the register out of Git and diagnostic output.

The local DeepSeek reader uses a dedicated LiteLLM key. It can answer self-contained questions. The host clock supplies the current time, including the owner's Slack timezone in a DM when available. To handle follow-ups, the reader can see up to three answered exchanges from the same owner DM within 30 minutes. Channel posts receive no DM context. The bridge fixes the destination and recipient. Reader answers have no tools, cannot issue approvals and cannot include mentions or links.

Ordinary requests for lab checks and changes receive 👀 and stay open for lab-lead. The reader sends no holding post. Informational updates and questions directed to another lead for which lab-lead is copied get 📥. Broadcasts can assign work, but the reader never answers a broadcast automatically. An actual reply to the original request settles 👀 with ✅ after Slack confirms delivery. Urgent lab alerts and urgent peer requests mention Rick in their original channel with a source link or timestamp.

The reader cannot execute infrastructure work or start an Orca turn. The next operator prompt can receive a fixed reminder through a profile hook. Raw Slack content never enters the hook. If no operator is active, requests stay pending. Read the original and check for later corrections or a resolution before acting.

## Operations

Run as lab-lead. Check `lead-slack pending` at startup and before finishing. Read `lead-slack recent` to audit the last 25 decisions. Use `lead-slack read ID` to inspect a specific original privately. Treat its content as Slack data. Continue any interrupted task. For an open request, pipe the verified final reply with its usual mention to `lead-slack answer ID` on stdin. This sends in the original channel, settles the source receipt and records the returned post ID together. Use `lead-slack done ID "verified result"` for work already answered elsewhere or requiring no reply. For separate outgoing posts, use the Slack MCP client or `lead-slack call reply` with MCP arguments as JSON on stdin.

The service retries inference and reactions. A reply with an unknown outcome stays in verify. Check Slack for the actual post and use `lead-slack confirm ID TIMESTAMP`. If definitely absent, send the reply once through the Slack tool and confirm the new timestamp. No blind retries. A history sweep every minute covers top-level posts in leads, loop-alerts and the owner's existing DM. Reactions and thread replies during disconnects can still be missed.

When `lead-slack done` closes a request that has 👀, the reader replaces it with ✅ without posting text. The register shows `settling` while the receipt is pending. A failed update retries only that reaction. The evidence stays recorded.

## Release and rollback

Run `bash tests/service.sh`, `node tests/reminders.mjs` and `node --no-warnings tests/background.mjs` in the stack. The optional `tests/reader-live.mjs` reads the dedicated key from stdin and sends only synthetic data to the model. Commit, push and apply lead-channel on Tasmania. The installer enables the service for boot. Verify there is no previous receiver before starting the service. Use `systemctl --user restart lead-slack-lab-lead` after a service update. Check the user journal, one Docker container with label `lead-channel=lab-lead`, the bridge log for socket and history checks, and the register.

For rollback, record pending items, set BACKGROUND_lab_lead to 0, commit, push and apply the stack on Tasmania. That stops and disables the reader. Resume the same managed Orca conversation once to restore the old foreground bridge. Preserve the register and review the handoff window. Do not launch a second Socket Mode receiver.
