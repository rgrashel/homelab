#!/usr/bin/env bash
# Rick runs this on tasmania as rick (only his age key decrypts the backup passwords) to add a machine to the
# nightly backup: the machine's login on the Kopia server, then the backup agent on the machine.
#   ssh -t rick@tasmania /home/lab-lead/homelab/stacks/backup-agent/add-host.sh <host>
set -euo pipefail
h="${1:?usage: add-host.sh <host>}"
cd "$(dirname "$0")/../.."
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0='*'   # the repo is lab-lead's
./apply.sh backup tasmania
./apply.sh backup-agent "$h"
