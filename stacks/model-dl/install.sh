#!/usr/bin/env bash
# Runs on tasmania and greenland as lab-lead (apply.sh). Installs the download unit template only; each download is started by hand.
set -euo pipefail
cd "$(dirname "$0")"
sudo -n /usr/local/sbin/homelab-install-units "$(realpath systemd)"
