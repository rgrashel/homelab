#!/usr/bin/env bash
# Decrypt the lead keys into secrets/<name> (mode 600) only for rick-dev applied as rick, where the leads read them.
# Every other host and user gets none (tasmania only runs the daily expiry check). Called by apply.sh.
set -euo pipefail
cd "$(dirname "$0")"
: "${HOMELAB_HOST:?}"
rm -rf secrets
[ "$HOMELAB_HOST" = rick-dev ] && [ "${APPLY_USER:-}" = rick ] || exit 0
[ -f secrets.sops.yaml ] || exit 0
install -d -m 700 secrets
umask 077
for n in $(python3 -I -c 'import yaml,sys; print(" ".join(k for k in yaml.safe_load(open(sys.argv[1])) if k != "sops"))' secrets.sops.yaml); do
  [[ $n =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || { echo "bad key name in secrets.sops.yaml" >&2; exit 1; }
  sops decrypt --extract "[\"$n\"]" secrets.sops.yaml > "secrets/$n"
done
