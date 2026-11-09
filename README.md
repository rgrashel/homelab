# homelab

Configuration for the home lab servers (australia, greenland, tasmania). Every host change is a file here,
committed, then applied by a script. No hand edits on the hosts.

| Path | What |
|---|---|
| `apply.sh <stack> [host]` | validate and apply a stack to the hosts in `stacks/<stack>/HOSTS` (refuses uncommitted changes). Run on tasmania |
| `stacks/monitoring/` | Prometheus + Grafana + node-exporter + Loki on tasmania; scrapes all three hosts over Tailscale |
| `stacks/alloy/` | Alloy log shipper on every host, to Loki on tasmania |
| `hosts/tasmania/ssh_config`, `known_hosts` | how tasmania (control node) reaches australia and greenland; key ~/.ssh/id_ed25519_homelab |
| `hosts/tasmania/install-docker.sh` | Docker Engine from Docker's apt repo |

Secrets live in `stacks/*/secrets/` (git-ignored, mode 600) and never in git.

Started 2026-11-09 by australia-lead at Rick's request. History before that: australia's ~/monitoring.
