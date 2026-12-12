#!/usr/bin/env bash
# Show Rick the Unsloth Studio first-boot login (run by Rick on tasmania: ~/homelab/stacks/unsloth-studio/show-login.sh).
# Studio deletes this file once the password has been changed; after that use Studio's own login.
set -euo pipefail
cd "$(dirname "$0")/../.."
echo "https://unsloth.lab.shirelto.com"
echo "username: unsloth"
ssh -F hosts/tasmania/ssh_config greenland docker exec unsloth-studio cat /opt/unsloth-studio/auth/.bootstrap_password \
  || echo "no first-boot password left: it was already changed"
