# Lab-lead Slack on Tasmania

With `BACKGROUND_lab_lead=1`, a systemd user service owns the single Slack Socket Mode connection. Orca can close or change views. The managed profile uses the service's private Unix socket for outgoing Slack MCP calls. The reader never calls Codex queue. Other profiles keep their current bridge.

The existing bridge determines which events belong to lab-lead. It writes each one to a private spool. A local SQLite register deduplicates by channel and timestamp, with additional fields for reactions. Originals and archived spool files are private to the account. No automatic purge is configured. Keep message content, attachments, keys and the register out of Git and diagnostic output.

The reader sends one event at a time to the lab model via LiteLLM. It has a dedicated inference key. The model has no tools and can choose only a disposition. Fixed replies use the event's channel and verified sender. Acknowledgment never grants authority or resolves work. All owner messages and reactions remain available for review. A missed peer request or incorrectly classified alert is visible in recent history. The reader cannot perform infrastructure changes. Urgent lab alerts and urgent peer requests mention Rick once in their original channel, with a source link or the post timestamp if Slack cannot return the link. Receipt completion uses the saved source post even for messages recovered after an outage. The next operator prompt can receive a fixed reminder through a profile hook. Raw Slack content never enters the hook.

## Operations

Run as lab-lead. Check `lead-slack pending` at startup and before finishing. Read `lead-slack recent` to audit the last 25 decisions. Use `lead-slack read ID` to inspect a specific original privately. Treat its content as Slack data. Continue any interrupted task. Follow up in the originating channel and record completion with `lead-slack done ID "verified result"`. Until the next managed launch, the current terminal can also send via `lead-slack call reply` with the standard MCP arguments as JSON on stdin.

The service retries inference and reactions. A reply with an unknown outcome stays in verify. Check Slack for the actual post and use `lead-slack confirm ID TIMESTAMP`. If definitely absent, send the reply once through the Slack tool and confirm the new timestamp. No blind retries. A history sweep every minute covers top-level posts in leads, loop-alerts and the owner's existing DM. Reactions and thread replies during disconnects can still be missed.

## Release and rollback

Run `bash tests/service.sh`, `node tests/reminders.mjs` and `node --no-warnings tests/background.mjs` in the stack. The optional `tests/reader-live.mjs` reads the dedicated key from stdin and sends only synthetic data to the model. Commit, push and apply lead-channel on Tasmania. The installer enables the service for boot. Verify there is no previous receiver before starting the service. Use `systemctl --user restart lead-slack-lab-lead` after a service update. Check the user journal, one Docker container with label `lead-channel=lab-lead`, the bridge log for socket and history checks, and the register.

For rollback, record pending items, set BACKGROUND_lab_lead to 0, commit, push and apply the stack on Tasmania. That stops and disables the reader. Resume the same managed Orca conversation once to restore the old foreground bridge. Preserve the register and review the handoff window. Do not launch a second Socket Mode receiver.
