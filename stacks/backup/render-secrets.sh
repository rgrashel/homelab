#!/usr/bin/env bash
# Render secrets.sops.yaml into secrets/kopia.env (git-ignored, mode 600). Called by apply.sh.
set -euo pipefail
cd "$(dirname "$0")"
install -d -m 700 secrets
g() { sops decrypt --extract "[\"$1\"]" "$2"; }
umask 077
{ printf 'KOPIA_PASSWORD=%s\n'   "$(g repository_password secrets.sops.yaml)"
  printf 'UI_PASSWORD=%s\n'      "$(g ui_password secrets.sops.yaml)"
  printf 'CONTROL_PASSWORD=%s\n' "$(g control_password secrets.sops.yaml)"
  printf 'B2_KEY_ID=%s\n'        "$(g b2_key_id ../offsite/secrets.sops.yaml)"
  printf 'B2_KEY=%s\n'           "$(g b2_application_key ../offsite/secrets.sops.yaml)"; } > secrets/kopia.env
