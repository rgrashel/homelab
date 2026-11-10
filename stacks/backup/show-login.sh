#!/usr/bin/env bash
# For Rick: prints the Kopia UI login and the REPOSITORY PASSWORD (save that one in your password manager: without it
# no backup can ever be read).   ssh -t rick@100.111.97.35 ~/homelab/stacks/backup/show-login.sh
set -euo pipefail
cd "$(dirname "$0")"
echo "UI:                  https://backup.lab.shirelto.com   user: rick"
echo "UI password:         $(sops decrypt --extract '["ui_password"]' secrets.sops.yaml)"
echo "Repository password: $(sops decrypt --extract '["repository_password"]' secrets.sops.yaml)"
