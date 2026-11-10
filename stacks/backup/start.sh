#!/bin/sh
# Kopia server start: first run creates the repository and a self-signed TLS certificate (Kopia's gRPC needs TLS end
# to end; Caddy in front holds the lab certificate for clients and the browser).
set -eu
tls=/app/config/tls; mkdir -p "$tls"
gen=""; [ -f "$tls/cert.pem" ] || gen="--tls-generate-cert"
if [ ! -f /app/config/repository.config ]; then
  if [ -f /repository/kopia.repository.f ]; then kopia repository connect filesystem --path=/repository
  else kopia repository create filesystem --path=/repository --description="home lab"; fi
fi
exec kopia server start $gen --tls-cert-file="$tls/cert.pem" --tls-key-file="$tls/key.pem" --address=0.0.0.0:51515 \
  --server-username=rick --server-password="$UI_PASSWORD" \
  --server-control-username=control --server-control-password="$CONTROL_PASSWORD"
