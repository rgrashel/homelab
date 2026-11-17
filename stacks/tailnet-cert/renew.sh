#!/usr/bin/env bash
# Installed as /usr/local/sbin/homelab-tailnet-cert (stack tailnet-cert). Fetches or renews this machine's tailnet TLS
# certificate (Let's Encrypt, issued through Tailscale for <host>.tail6fa71e.ts.net) into /etc/homelab/tls, and restarts
# the containers that serve it when the certificate changed. tailscale cert only re-issues when the current one is near
# expiry, so running this daily is cheap.
set -euo pipefail
D=/etc/homelab/tls
fqdn=$(tailscale status --self --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["Self"]["DNSName"].rstrip("."))')
install -d -m 755 $D
before=$( { sha256sum < $D/tailnet.crt; } 2>/dev/null || echo none)
tailscale cert --cert-file $D/tailnet.crt.new --key-file $D/tailnet.key.new "$fqdn" >/dev/null
chmod 644 $D/tailnet.crt.new; chmod 600 $D/tailnet.key.new
mv -f $D/tailnet.key.new $D/tailnet.key; mv -f $D/tailnet.crt.new $D/tailnet.crt
after=$(sha256sum < $D/tailnet.crt)
echo "$fqdn $(openssl x509 -in $D/tailnet.crt -noout -enddate)"
if [ "$before" != "$after" ]; then
  # Containers that read /etc/homelab/tls (they load the certificate only at start).
  for c in dockerhub-proxy mcr-proxy; do
    if docker container inspect "$c" >/dev/null 2>&1; then docker restart "$c" >/dev/null && echo "restarted $c"; fi
  done
fi
