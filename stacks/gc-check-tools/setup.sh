#!/usr/bin/env bash
# Runs as ground-control (homelab-gc-check-tools.service). The paths below are what ground-control-v2 binds into its
# agent sandbox (dev-lead 2026-12-14); the two caches are bound read-only there, so they are filled here, before a check.
set -euo pipefail
TF=1.16.4   # = stacks/ci-runner/Dockerfile TERRAFORM_VERSION (the runners' pin); SHA-256 from the same file
TF_SHA256=dc94af0eef1147718ad7c8daea792ed199e3e0492eec180d0adafa2a65a879df
PW=1.64.1   # = shirelto/shirelto src/smoke/package.json @playwright/test
export PATH=$HOME/.npm-global/bin:/usr/bin:/bin
export PLAYWRIGHT_BROWSERS_PATH=$HOME/.cache/ms-playwright
# terraform is kept OFF v2's PATH (2026-12-14, shirelto-lead + ground-control-lead, option a): v2's terraform checks
# skip when it is absent and CI runs them against the runners' mirror. It stays installed in ~/.local/opt for a later (b).
TFBIN=$HOME/.local/opt/terraform/terraform
mkdir -p "${TFBIN%/*}" "$HOME/.terraform.d/plugin-cache" "$PLAYWRIGHT_BROWSERS_PATH"
[ -f "$HOME/.local/bin/terraform" ] && mv -f "$HOME/.local/bin/terraform" "$TFBIN"

if [ "$("$TFBIN" version -json 2>/dev/null | sed -n 's/.*"terraform_version": *"\([^"]*\)".*/\1/p')" != "$TF" ]; then
  t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
  curl -fsSL -o "$t/tf.zip" "https://releases.hashicorp.com/terraform/$TF/terraform_${TF}_linux_amd64.zip"
  echo "$TF_SHA256  $t/tf.zip" | sha256sum -c --quiet
  unzip -q -o "$t/tf.zip" terraform -d "$t"
  install -m 0755 "$t/terraform" "$TFBIN.new" && mv -f "$TFBIN.new" "$TFBIN"
fi

# Node comes from stacks/ground-control-v2 (tools.sh). playwright install skips browsers already present.
command -v npm >/dev/null || { echo "gc-check-tools: no npm in ~/.npm-global (apply ground-control-v2 first)"; exit 1; }
npm exec --yes --package="playwright@$PW" -- playwright install chromium 2>&1 | sed '/^ *|/d'
chrome=$(ls -d "$PLAYWRIGHT_BROWSERS_PATH"/chromium_headless_shell-*/chrome-*/chrome-headless-shell 2>/dev/null | sort | tail -1)
[ -x "$chrome" ] || { echo "gc-check-tools: Chromium headless shell missing after install"; exit 1; }
echo "check-tools: terraform $("$TFBIN" version | head -1) (off PATH) playwright $PW browsers: $(ls "$PLAYWRIGHT_BROWSERS_PATH" | tr '\n' ' ')"
