#!/usr/bin/env bash
# Rick runs this on tasmania as rick to finish adding a machine to the nightly backup. Its password
# (backup/clients/<host>.sops.yaml) opens only with Rick's key, so lab-lead installs the agent (apply.sh) and this does
# the two steps that need the password, writing nothing in the repo (it is lab-lead's):
#   1. the machine's login on the Kopia server (same as backup/post-apply.sh, for one host)
#   2. the password into /etc/homelab-backup/client.env on the machine (sudo there may ask for Rick's password)
#   ssh -t rick@tasmania /home/lab-lead/homelab/stacks/backup-agent/add-host.sh <host>
set -euo pipefail
h="${1:?usage: add-host.sh <host>}"
cd "$(dirname "$0")/../.."
SSH="ssh -F hosts/tasmania/ssh_config"
# Hosts added since 2026-12-16 have their own file; older ones (australia, greenland, tasmania) are client_<host> in
# backup/secrets.sops.yaml. Both open only with Rick's key.
if [ -f "stacks/backup/clients/$h.sops.yaml" ]; then p=$(sops decrypt --extract '["client"]' "stacks/backup/clients/$h.sops.yaml")
else p=$(sops decrypt --extract "[\"client_${h//-/_}\"]" stacks/backup/secrets.sops.yaml); fi
[ -n "$p" ] || { echo "add-host.sh: no password found for $h" >&2; exit 1; }
if docker exec backup-kopia kopia server users info "root@$h" >/dev/null 2>&1; then op=set; else op=add; fi
docker exec -i backup-kopia sh -c "read -r P; kopia server users $op root@$h --user-password=\"\$P\" >/dev/null" <<<"$p"
docker exec backup-kopia sh -c 'kopia server refresh --address=https://127.0.0.1:51515 --server-cert-fingerprint=$(openssl x509 -in /app/tls/cert.pem -noout -fingerprint -sha256 | cut -d= -f2 | tr -d :) --server-control-username=control --server-control-password="$CONTROL_PASSWORD"' >/dev/null
echo "1/2 backup server: login root@$h ${op}ed"
printf 'KOPIA_PASSWORD=%s\n' "$p" | $SSH "$h" 'umask 077; cat > ~/.homelab-backup-client.env'
$SSH -t "$h" 'sudo install -d -m 700 /etc/homelab-backup && sudo install -o root -g root -m 600 ~/.homelab-backup-client.env /etc/homelab-backup/client.env; rc=$?; rm -f ~/.homelab-backup-client.env; exit $rc'
echo "2/2 $h: password installed. Done; tell lab-lead."
