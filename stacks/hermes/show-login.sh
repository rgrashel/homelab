#!/usr/bin/env bash
# Show Rick the Hermes dashboard login (run by Rick on tasmania: ~/homelab/stacks/hermes/show-login.sh).
set -euo pipefail
cd "$(dirname "$0")"
echo "https://hermes.lab.shirelto.com"
echo "username: $(sops decrypt --extract '["dashboard_username"]' secrets.sops.yaml)"
echo "password: $(sops decrypt --extract '["dashboard_password"]' secrets.sops.yaml)"
