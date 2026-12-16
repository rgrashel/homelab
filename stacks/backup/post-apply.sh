#!/usr/bin/env bash
# After apply (tasmania): Kopia server settings that live in the repository, kept here so they are reviewable.
#  - one login per machine: root@<host>, password client_<host> from secrets.sops.yaml (backup-agent uses it)
#  - global policy: what every snapshot keeps, and compression
set -euo pipefail
cd "$(dirname "$0")"
for i in $(seq 1 60); do docker exec backup-kopia kopia repository status >/dev/null 2>&1 && break; sleep 2; done
for h in tasmania australia greenland australia-dev rick-dev; do
  # Hosts added after 2026-12-16 keep their password in clients/<host>.sops.yaml (Rick-only key, like this file),
  # so lab-lead can add a host without being able to read the others.
  if [ -f "clients/$h.sops.yaml" ]; then p=$(sops decrypt --extract '["client"]' "clients/$h.sops.yaml")
  else p=$(sops decrypt --extract "[\"client_${h//-/_}\"]" secrets.sops.yaml); fi
  if docker exec backup-kopia kopia server users info "root@$h" >/dev/null 2>&1; then op=set; else op=add; fi
  docker exec -i backup-kopia sh -c "read -r P; kopia server users $op root@$h --user-password=\"\$P\" >/dev/null" <<<"$p"
done
docker exec backup-kopia kopia policy set --global \
  --keep-latest=10 --keep-hourly=0 --keep-daily=14 --keep-weekly=8 --keep-monthly=12 --keep-annual=3 \
  --compression=zstd >/dev/null
# New logins take effect after a refresh.
docker exec backup-kopia sh -c 'kopia server refresh --address=https://127.0.0.1:51515 --server-cert-fingerprint=$(openssl x509 -in /app/tls/cert.pem -noout -fingerprint -sha256 | cut -d= -f2 | tr -d :) --server-control-username=control --server-control-password="$CONTROL_PASSWORD"' >/dev/null
echo "kopia: users $(docker exec backup-kopia kopia server users list | wc -l), global policy set"
