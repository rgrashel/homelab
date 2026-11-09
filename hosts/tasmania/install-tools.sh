#!/usr/bin/env bash
# Tools the homelab repo needs on the control node: age (Ubuntu package) and sops (pinned release, checksum verified).
# Idempotent.
set -euo pipefail
SOPS_VERSION=v3.13.3
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q age rsync >/dev/null
if [ "$(sops --version 2>/dev/null | awk 'NR==1{print "v"$2}')" != "$SOPS_VERSION" ]; then
  t=$(mktemp -d); cd "$t"
  base=https://github.com/getsops/sops/releases/download/$SOPS_VERSION
  curl -fsSLO "$base/sops-$SOPS_VERSION.linux.amd64"
  curl -fsSLO "$base/sops-$SOPS_VERSION.checksums.txt"
  grep " sops-$SOPS_VERSION.linux.amd64\$" "sops-$SOPS_VERSION.checksums.txt" | sha256sum -c -
  sudo install -m 0755 "sops-$SOPS_VERSION.linux.amd64" /usr/local/bin/sops
  cd /; rm -rf "$t"
fi
age --version; sops --version | head -1
