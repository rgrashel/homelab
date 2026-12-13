#!/usr/bin/env bash
# Runs ON each host in HOSTS via apply.sh (as lab-lead): installs/removes the packages packages/<host>.list names,
# through the root-owned checking helper from stacks/lab-user. Upgrades are not done here: `sudo homelab-packages plan`
# then `sudo homelab-packages upgrade` on the host (warn #leads first on greenland/australia: engines).
set -euo pipefail
cd "$(dirname "$0")"
H="${HOMELAB_HOST:-$(hostname -s)}"
L="$PWD/packages/$H.list"
[ -f "$L" ] || { echo "host-packages: no list for $H"; exit 0; }
sudo -n /usr/local/sbin/homelab-packages apply "$L"
