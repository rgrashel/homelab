#!/usr/bin/env bash
# Runs as ground-control (homelab-gc-check-tools.service). Provides terraform, kept OFF v2's PATH (see below), and
# removes what this stack no longer provides.
set -euo pipefail
TF=1.16.4   # = stacks/ci-runner/Dockerfile TERRAFORM_VERSION (the runners' pin); SHA-256 from the same file
TF_SHA256=dc94af0eef1147718ad7c8daea792ed199e3e0492eec180d0adafa2a65a879df
export PATH=/usr/bin:/bin

# Removed on Rick's yes 2026-12-14 ~15:55Z: the rootless Docker engine and the Playwright browsers. Nothing used them
# (measured: the only containers ever started on ground-control's dockerd were this stack's own verify runs, and v2's
# agent sandbox masks the docker socket). Docker's image store holds files owned by ground-control's sub-UIDs, so it is
# removed inside a user namespace that maps them. Idempotent.
rm -rf "$HOME/.cache/ms-playwright" "$HOME/.config/docker"
# overlayfs leaves mode-000 work/work dirs, so open the modes first (chmod as the namespace's root), then delete.
[ ! -e "$HOME/.local/share/docker" ] || unshare --map-root-user --map-auto \
  sh -c 'chmod -R u+rwX "$1" 2>/dev/null; rm -rf "$1"' sh "$HOME/.local/share/docker"

# terraform is kept OFF v2's PATH (2026-12-14, shirelto-lead + ground-control-lead, option a): v2's terraform checks
# skip when it is absent and CI runs them against the runners' mirror. It stays installed in ~/.local/opt for a later (b).
TFBIN=$HOME/.local/opt/terraform/terraform
mkdir -p "${TFBIN%/*}" "$HOME/.terraform.d/plugin-cache"
[ -f "$HOME/.local/bin/terraform" ] && mv -f "$HOME/.local/bin/terraform" "$TFBIN"

if [ "$("$TFBIN" version -json 2>/dev/null | sed -n 's/.*"terraform_version": *"\([^"]*\)".*/\1/p')" != "$TF" ]; then
  t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
  curl -fsSL -o "$t/tf.zip" "https://releases.hashicorp.com/terraform/$TF/terraform_${TF}_linux_amd64.zip"
  echo "$TF_SHA256  $t/tf.zip" | sha256sum -c --quiet
  unzip -q -o "$t/tf.zip" terraform -d "$t"
  install -m 0755 "$t/terraform" "$TFBIN.new" && mv -f "$TFBIN.new" "$TFBIN"
fi
echo "check-tools: terraform $("$TFBIN" version | head -1) (off PATH); no docker, no playwright browsers"
