# homelab

Configuration for the home lab servers (australia, greenland, tasmania). Every host change is a file here,
committed, then applied by a script. No hand edits on the hosts.

| Path | What |
|---|---|
| `apply.sh <stack> [host]` | validate and apply a stack to the hosts in `stacks/<stack>/HOSTS` (refuses uncommitted changes). Run on tasmania |
| `stacks/monitoring/` | Prometheus + Grafana + node-exporter + Loki on tasmania; scrapes all three hosts over Tailscale |
| `stacks/alloy/` | Alloy log shipper on every host, to Loki on tasmania |
| `hosts/tasmania/ssh_config`, `known_hosts` | how tasmania (control node) reaches australia and greenland; key ~/.ssh/id_ed25519_homelab |
| `tools/browser/browse` | headless browser for the lab lead (Playwright Chromium, run per use): screenshots, page text, click-through checks |
| `hosts/tasmania/install-docker.sh` | Docker Engine from Docker's apt repo |
| `hosts/tasmania/install-tools.sh` | age + sops (pinned, checksum-verified) |
| `stacks/monitoring/restore.sh` | restore from the old greenland copies (the per-stack nightly backups were retired 2026-12-13; Kopia, stacks/backup-agent, backs up this machine) |

Secrets are in git only encrypted with sops + age (`*.sops.yaml`, `*.sops`). The age private key is in
`~/.config/sops/age/keys.txt` on the control node and in Rick's password manager; apply.sh decrypts into
`stacks/*/secrets/` (git-ignored, mode 600).

## Moving the monitoring stack to another machine
1. On the new machine: `hosts/tasmania/install-docker.sh`, `hosts/tasmania/install-tools.sh`, Tailscale, then clone
   this repo to ~/homelab and put the age key in ~/.config/sops/age/keys.txt.
2. `sops decrypt --input-type binary --output-type binary hosts/tasmania/deploy-key.sops > ~/.ssh/id_ed25519_homelab` (mode 600).
3. On the old machine: `cd stacks/monitoring && docker compose down` (frees the "monitoring" tailnet identity).
4. On the new machine: `sudo stacks/monitoring/restore.sh` (lists nights), `sudo stacks/monitoring/restore.sh <night>`,
   then `./apply.sh monitoring`.
The stack comes back as monitoring.tail6fa71e.ts.net with its history; nothing on the other hosts changes.

Started 2026-11-09 by australia-lead at Rick's request. History before that: australia's ~/monitoring.
