#!/usr/bin/env bash
# Runs as ground-control (homelab-gc-check-tools.service). Provides actionlint and shellcheck on v2's PATH, terraform kept OFF v2's
# PATH (see below), and removes what this stack no longer provides.
set -euo pipefail
TF=1.16.4   # = stacks/ci-runner/Dockerfile TERRAFORM_VERSION (the runners' pin); SHA-256 from the same file
TF_SHA256=dc94af0eef1147718ad7c8daea792ed199e3e0492eec180d0adafa2a65a879df
AL=1.7.12   # = stacks/loop-tools ACTIONLINT (the runners' pin); actionlint_1.7.12_linux_amd64.tar.gz
AL_SHA256=8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8
SC=0.11.0   # = stacks/dev-tools SHELLCHECK and the ci-runner image; shellcheck-v0.11.0.linux.x86_64.tar.xz
SC_SHA256=8c3be12b05d5c177a04c29e3c78ce89ac86f1595681cab149b65b97c4e227198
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
# actionlint on v2's PATH (2026-12-20, ground-control-lead + shirelto-lead in #leads): v2's github-actionlint check
# passed silently without it (CheckRule: `command -v actionlint || exit 0`). Both mains measured clean with 1.7.12
# (-shellcheck= -pyflakes=) before install. shellcheck added the same day for actionlint's run: checks, after both mains
# measured clean with it (v2 1ccdedec, shirelto 2fea90aa; go from both leads).
ALBIN=$HOME/.local/bin/actionlint
if [ "$("$ALBIN" -version 2>/dev/null | head -1)" != "$AL" ]; then
  a=$(mktemp -d)
  curl -fsSL -o "$a/al.tgz" "https://github.com/rhysd/actionlint/releases/download/v$AL/actionlint_${AL}_linux_amd64.tar.gz"
  echo "$AL_SHA256  $a/al.tgz" | sha256sum -c --quiet
  tar -xzf "$a/al.tgz" -C "$a" actionlint
  install -d "${ALBIN%/*}"; install -m 0755 "$a/actionlint" "$ALBIN.new" && mv -f "$ALBIN.new" "$ALBIN"
  rm -rf "$a"
fi
SCBIN=$HOME/.local/bin/shellcheck
if [ "$("$SCBIN" --version 2>/dev/null | sed -n 's/^version: //p')" != "$SC" ]; then
  c=$(mktemp -d)
  curl -fsSL -o "$c/sc.tar.xz" "https://github.com/koalaman/shellcheck/releases/download/v$SC/shellcheck-v$SC.linux.x86_64.tar.xz"
  echo "$SC_SHA256  $c/sc.tar.xz" | sha256sum -c --quiet
  tar -xJf "$c/sc.tar.xz" -C "$c"
  install -m 0755 "$c/shellcheck-v$SC/shellcheck" "$SCBIN.new" && mv -f "$SCBIN.new" "$SCBIN"
  rm -rf "$c"
fi
# with-mysql on v2's PATH (2026-12-20, ground-control-lead in #leads): builders run shirelto's database tests against a
# throwaway MySQL 8.0.42 from /opt/mysql-8.0.42 (homelab-gc-mysql.service, root). The link is in ~/.local/bin, which the
# builders' sandbox shows read-only; /opt is outside $HOME, so it is visible too.
ln -sfn /opt/mysql-8.0.42/bin/with-mysql "$HOME/.local/bin/with-mysql"
echo "check-tools: with-mysql -> /opt/mysql-8.0.42 (on PATH)"
echo "check-tools: shellcheck $("$SCBIN" --version | sed -n 's/^version: //p') (on PATH)"
echo "check-tools: actionlint $("$ALBIN" -version | head -1) (on PATH)"
echo "check-tools: terraform $("$TFBIN" version | head -1) (off PATH); no docker, no playwright browsers"
