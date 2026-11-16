#!/usr/bin/env bash
# Runs ON the host (apply.sh): installs the distro packages listed in ./packages (comments and blank lines ignored).
set -euo pipefail
cd "$(dirname "$0")"
need=""; for p in $(sed 's/#.*//' packages); do dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"; done
if [ -n "$need" ]; then
  sudo apt-get update -qq
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends $need >/dev/null
  echo "dev-tools: installed$need"
fi
echo "dev-tools: $(for p in $(sed 's/#.*//' packages); do printf '%s %s; ' "$p" "$(dpkg-query -W -f='${Version}' "$p")"; done)"

# MySQL client option file for shirelto-lead: read-only login to local's MySQL over the tailnet (2026-11-16).
# Used only as: mysql --defaults-extra-file=~/.config/shirelto-local-readonly/my.cnf
if [ -s secrets/database_readonly_password ]; then
  d=~/.config/shirelto-local-readonly; install -d -m 700 "$d"
  t=$(mktemp); chmod 600 "$t"
  printf '[client]\nuser=shirelto-readonly\npassword=%s\nhost=env-router-local.tail6fa71e.ts.net\nport=3306\n' "$(cat secrets/database_readonly_password)" > "$t"
  if cmp -s "$t" "$d/my.cnf"; then rm -f "$t"; else install -m 600 "$t" "$d/my.cnf"; rm -f "$t"; echo "dev-tools: updated $d/my.cnf"; fi
fi

# Subnet routes: reach dev's VPC (10.1.0.0/16, advertised by env-router-dev) over the tailnet, for shirelto-lead's
# read-only sign-in to dev's Aurora on 3306 (Rick: read-only DB access in every environment "over the tailnet", 2026-11-15).
# The tailnet policy already allows it (grants * -> *). Also accepts tasmania's BMC /32 route; harmless here.
if [ "$(tailscale debug prefs | python3 -c 'import json,sys; print(json.load(sys.stdin)["RouteAll"])')" != True ]; then
  sudo tailscale set --accept-routes; echo "dev-tools: tailscale now accepts subnet routes"
fi
