#!/usr/bin/env bash
# Render this stack's secrets from secrets.sops.yaml into secrets/ (git-ignored, mode 600). Called by apply.sh.
set -euo pipefail
cd "$(dirname "$0")"
install -d -m 700 secrets
pw=$(sops decrypt --extract '["postgres_password"]' secrets.sops.yaml)
umask 077
printf 'POSTGRES_PASSWORD=%s\n' "$pw" > secrets/postgres.env
printf 'MM_SQLSETTINGS_DATASOURCE=postgres://mmuser:%s@postgres:5432/mattermost?sslmode=disable&connect_timeout=10\n' "$pw" > secrets/mattermost.env
