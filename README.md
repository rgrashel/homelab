# Homelab

Three physical servers and two development VMs run the lab. **Tasmania** controls deployments, routes requests and holds backups. **Australia** hosts both VMs, CI, local deployments and the default inference engine. **Greenland** runs Ground Control v2 and a separately addressable inference engine.

| Start here | What you’ll find |
|---|---|
| [Condition report · 2026-12-22](docs/review-2026-12-22.md) | Measured capacity, backup gaps, failed units and proposed fixes in priority order |
| [Stack directory](docs/stacks.md) | Every stack by function, with its targets, purpose, cautions and links to code |
| [Operations and recovery](docs/operations.md) | Who owns each system, how to trace requests, how changes ship and what can be recovered |
| [Lab standards](STANDARDS.md) | Rick’s operating rules, permissions and exceptions |

## How the lab fits together

```mermaid
flowchart TD
    User["Tailnet clients"] --> Edge["Tasmania · DNS and Caddy"]
    Edge --> GW["Tasmania · LiteLLM and MCP"]
    Edge --> Obs["Tasmania · Grafana, Prometheus and Loki"]
    Edge --> GC["Greenland · Ground Control v2"]
    GW -->|default DeepSeek| AU["Australia · Flare"]
    GW -->|direct model| GL["Greenland · EXL3"]
    GW -->|lead_tools| GC
    GC -->|model requests| GW
    subgraph Host["Australia · VM host and build infrastructure"]
        Dev["rick-dev · Orca and project leads"]
        Old["australia-dev · development and earlier loop tools"]
        CI["CI and deployment runners"] --> Local["Local registry and rootless Docker"]
        Cache["Package caches"]
    end
    Dev --> GW
    Dev --> Cache
    CI --> Cache
    Lead["Tasmania · lab-lead in Orca"] --> GW
    All["Five backup agents"] --> Kopia["Tasmania · Kopia on separate storage"]
    Kopia --> Mirror["Backblaze B2"]
```

The arrows show dependencies. Australia hosts both development VMs, so VM separation does not protect them from a host outage. Losing Tasmania affects name resolution, routing, monitoring and backup access together. A running engine on Greenland does not automatically take over the default route.

## Where to look

| Need | Live view on the tailnet | Configuration |
|---|---|---|
| Find an application | [Home](https://home.lab.shirelto.com/) | [Portal](stacks/lab/site/index.html) · [HTTPS routes](stacks/lab/caddy/Caddyfile) |
| Check machines and logs | [Overview](https://grafana.lab.shirelto.com/d/overview) · [Systems](https://grafana.lab.shirelto.com/d/systems) · [Explore](https://grafana.lab.shirelto.com/explore) | [Collection](stacks/monitoring/prometheus/prometheus.yml) · [Dashboards](stacks/monitoring/grafana/make-dashboards.py) |
| Trace a model or MCP request | [Gateway](https://llm.lab.shirelto.com/ui) · [Engine dashboard](https://grafana.lab.shirelto.com/d/engine) | [Routes](stacks/litellm/config/config.yaml) |
| Check automation | [Ground Control](https://gc2.lab.shirelto.com/) | [Worker settings](stacks/ground-control-v2/config/env) · [Runners](stacks/ci-runner/README.md) |
| Check recovery or key expiry | [Kopia](https://backup.lab.shirelto.com/) · [Lead keys](https://grafana.lab.shirelto.com/d/lead-keys) | [Backup paths](stacks/backup-agent/env/) · [Key inventory](stacks/lead-keys/keys.yaml) |
| Search or chat | [Search](https://search.lab.shirelto.com/) · [Hermes](https://hermes.lab.shirelto.com/) | [SearXNG](stacks/searxng/) · [Hermes](stacks/hermes/) |

## Maintaining the guide

The canonical repository is `/srv/homelab.git` on Tasmania. Lab-lead works in `~/homelab`. The [private GitHub mirror](https://github.com/rgrashel/homelab) is for browsing. [Apply](apply.sh) deploys committed configuration. Read [the change procedure](docs/operations.md#changing-the-lab) before using it.

Keep the directory and the relevant service notes in the same change as a new stack, target or ownership change. After staging new files, run the [documentation check](tools/check-docs.py) from the repository on Tasmania as lab-lead with Python 3. It checks the catalog against tracked stack files and validates local links. Keep dated measurements in reports so older observations remain distinguishable from current configuration.
