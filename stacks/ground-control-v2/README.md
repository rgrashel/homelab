# ground-control-v2

The Java rewrite of the ground-control loop (repo `shirelto/ground-control-v2`, dev-lead), on greenland (moved from tasmania 2026-12-18 for CPU; see install.sh) as the
`ground-control` user (stack `ground-control-user`, uid 2001: no docker group, locked password, one sudo rule to restart
this service). Web/API: http://100.105.211.44:8392 and https://gc2.lab.shirelto.com (lab Caddy).

| Unit | What |
|---|---|
| `homelab-ground-control-v2.service` | the daemon (`~ground-control/.local/share/ground-control-v2/current`) |
| `homelab-ground-control-v2-updater.timer/.service` | every 60 s: `deploy-release.sh` (pinned copy of the repo's `deploy/deploy-release.sh` at 348d9f4, blob 72dd793; #80 drain/undrain + #86 hold clock from the oldest undeployed release + #127 landing hold: defers without draining while busy for up to 30 min, then drains new pickups and keeps the hold across ticks until running work finishes (in-memory, cleared by the restart; pause state untouched); reuses a built release) |
| `homelab-ground-control-v2-tools.service` | Node 22.23.4, Codex, Claude Code into `~ground-control/.npm-global` and `~/.local`; run on each apply |
| `homelab-ground-control-v2-check.service` | started by hand: one small call per role through LiteLLM (tests the logins) |

Secrets (render-secrets.sh → `secrets/`, given to the units as systemd credentials, never readable by the user's files):
GitHub App 5088658 key (from `stacks/litellm` sops), LiteLLM virtual key alias `ground-control-v2` (minted 2026-12-14
by lab-lead), lead-tools token (/mcp and /api/leads/* only), admin token (/api/control/*, resume, the updater; split from
lead-tools 2026-12-14 so lead-tools can be handed to a lead and revoked alone). Claude (architect) and ChatGPT (reviewer) run on Rick's own logins in
`~ground-control/.claude` and `~/.codex` (LiteLLM passes subscription OAuth through); Rick logs in once.

**Exception to "changes only through apply" (marked per STANDARDS):** the daemon's code updates itself from `main` of
its repo when CI is green (dev-lead's release path, with drain and rollback). The stack pins the updater script, the
settings and the secrets; code releases are the repo's. `GC_TARGET_SHA` in `config/env` pins a SHA (first deploy).

The [worker configuration](config/env) enables both `shirelto/ground-control-v2` and `shirelto/shirelto` on v2.
The active host is Greenland. Tasmania remains in [HOSTS](HOSTS) so the [installer](install.sh) can disable the
old daemon and updater there. Keep one updater active. LiteLLM routes `lead_tools` to Greenland.
See the [lab operations guide](../../docs/operations.md) for the service dependencies and backup path.
