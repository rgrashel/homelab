# homelab

Configuration for the home lab servers (australia, greenland, tasmania). Every host change is a file here,
committed, then applied by a script. No hand edits on the hosts.

| Path | What |
|---|---|
| `apply.sh <stack>` | validate and apply a stack on the host it runs on (refuses uncommitted changes) |
| `stacks/monitoring/` | Prometheus + Grafana + node-exporter + Loki + Alloy on tasmania; scrapes all three hosts over Tailscale |
| `hosts/tasmania/install-docker.sh` | Docker Engine from Docker's apt repo |

Secrets live in `stacks/*/secrets/` (git-ignored, mode 600) and never in git.

Started 2026-11-09 by australia-lead at Rick's request. History before that: australia's ~/monitoring.
