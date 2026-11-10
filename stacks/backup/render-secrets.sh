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
# Kopia's TLS certificate for the name "backup" (self-signed, 10 years; made once). Caddy (lab stack) trusts exactly
# this certificate, so the Caddy -> Kopia hop is verified.
if [ ! -f tls/cert.pem ]; then
  install -d -m 755 tls
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 3650 -subj /CN=backup \
    -addext subjectAltName=DNS:backup -addext basicConstraints=critical,CA:TRUE \
    -addext keyUsage=critical,digitalSignature,keyCertSign -addext extendedKeyUsage=serverAuth \
    -keyout tls/key.pem -out tls/cert.pem 2>/dev/null
  chmod 600 tls/key.pem; chmod 644 tls/cert.pem
fi
