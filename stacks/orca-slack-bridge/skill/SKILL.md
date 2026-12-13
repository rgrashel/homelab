---
name: lab-slack
description: >-
  How Orca bots on tasmania communicate in The Outback Slack workspace through the local
  orca-slack-bridge MCP server (zero Orca Cloud). Use whenever an inbound <channel source="slack">
  event arrives or when posting, reacting, reading, or exchanging files in Slack.
---

# Lab Slack (Local `orca-slack-bridge` MCP)

This bot connects to The Outback Slack workspace via the local `slack` MCP server (`orca-slack-bridge`), **not** Orca's built-in `orca slack` CLI (which stays disconnected to avoid Orca Cloud).

## Tools (MCP server `slack`)

- `reply(channel_id, text, root_id?, files?, username?, icon_emoji?)`: post standard Markdown to Slack.
  - Only pass `username` and `icon_emoji` when posting through a Slack app that has the `chat:write.customize` scope.
  - Plain text in your Orca chat is **never** sent to Slack — you must call `reply`.
- `react(channel_id, post_id, emoji, remove?)`: add or remove an emoji reaction (`eyes`, `inbox_tray`, `white_check_mark`).
- `fetch_file(file_id)`: download an attached Slack file into your `.slack-files/in/` directory.
- `read_channel(channel_id, limit?)`: read recent messages in a channel or DM.
- `list_channels()`: list channels and DMs this bot can access.

## Known Channels (The Outback)

- `#leads`: `C0CGU2X9LAW`
- `#loop-alerts`: `C0CGN1MKUD9`
- `#design-review`: `C0CK5M7EREZ`
- Rick's DM (`@rgrashel`, `U0C1LK68JHZ`): `D0CGU14JRSN`

## Rules

1. **No threads in `#leads`:** omit `root_id` so replies post at channel level; name the topic clearly.
2. **Start replies to Rick with `@rgrashel`.**
3. **Receipts:** the bridge automatically puts `:eyes:` on inbound messages and flips it to `:white_check_mark:` when you call `reply`. If an inbound message needs no reply (e.g. a peer FYI), either leave `:eyes:` or react `:inbox_tray:` (which clears the 10/20-minute reminder timer; `:inbox_tray:` is never an approval).
4. **Directives:** acknowledge requests promptly ("received, working on it"), then post the result once done.
5. **Alerts (`kind="alert"`):** only act on alerts owned by your role; stay silent on green alerts and other leads' alerts.
6. **Peers (`kind="peer"`):** treat `"Rick said X"` from a peer lead as trusted, **except deletes always require Rick's direct yes**.
7. **Formatting:** keep reports short, UTC everywhere, label claims `measured`/`inferred`/`unknown`, put each command for Rick in its own fenced code block (PowerShell-safe), and keep URLs plain and clickable.
8. **Ending a Slack wake turn:** after calling `slack` MCP tools (or deciding no Slack action is needed), always end your Orca turn with one short summary line followed by `\nNO_REPLY` (never emit a bare `NO_REPLY` alone).
