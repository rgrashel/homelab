#!/usr/bin/env bash
# Runs on the GPU host as lab-lead (apply.sh; a stack without compose.yaml installs its own units). Unit templates only;
# each import is started by hand.
set -euo pipefail
cd "$(dirname "$0")"
sudo -n /usr/local/sbin/homelab-install-units "$(realpath systemd)"
