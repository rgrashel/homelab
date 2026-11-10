#!/bin/sh
# Kopia server start: first run creates the repository. TLS: Kopia's gRPC needs TLS end to end; tls/ holds our own
# certificate for the name "backup" (made by render-secrets.sh), which Caddy trusts exactly (lab stack: tls_trust_pool).
set -eu
tls=/app/tls
if [ ! -f /app/config/repository.config ]; then
  if [ -f /repository/kopia.repository.f ]; then kopia repository connect filesystem --path=/repository
  else kopia repository create filesystem --path=/repository --description="home lab"; fi
fi
exec kopia server start --tls-cert-file="$tls/cert.pem" --tls-key-file="$tls/key.pem" --address=0.0.0.0:51515 \
  --server-username=rick --server-password="$UI_PASSWORD" \
  --server-control-username=control --server-control-password="$CONTROL_PASSWORD"
