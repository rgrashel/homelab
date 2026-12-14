#!/usr/bin/env bash
# secrets/ (git-ignored, mode 600): ground-control-v2's lead-tools token, the one that opens only /mcp and /api/leads/*
# (the admin token stays on tasmania; stacks/ground-control-v2).
set -euo pipefail
cd "$(dirname "$0")"
install -d -m 700 secrets
umask 077
sops decrypt --extract '["lead_tools_token"]' ../ground-control-v2/secrets.sops.yaml > secrets/lead-tools.token
