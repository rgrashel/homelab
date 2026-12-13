#!/usr/bin/env bash
# Runs ON australia-dev (apply.sh): gh and git act on GitHub as ground-control-app, not as Rick (Rick 2026-11-11).
#   ~/.local/bin/gh            wrapper: the real /usr/bin/gh with the app's token (~/.local/bin is first on PATH)
#   ~/.local/bin/gh-app-token  the app's installation token for org shirelto, cached in ~/.cache/lead-github
#   git                        GitHub logins through the wrapper (credential helper), so fetch/pull/clone use the app
#   Rick's gh login            logged out (he does not use gh here, 2026-11-11), so nothing falls back to his account
# The loop is unaffected: it uses its own git settings (git-as.sh) and github.mjs.
set -euo pipefail
cd "$(dirname "$0")"
install -d "$HOME/.local/bin" "$HOME/.local/state"   # the gh wrapper logs its calls there
install -m 755 gh-app-token "$HOME/.local/bin/gh-app-token"
install -m 755 gh "$HOME/.local/bin/gh"
for h in https://github.com https://gist.github.com; do
  git config --global --unset-all "credential.$h.helper" 2>/dev/null || true
  git config --global --add "credential.$h.helper" ""
  git config --global --add "credential.$h.helper" "!$HOME/.local/bin/gh auth git-credential"
done
"$HOME/.local/bin/gh-app-token" >/dev/null && echo "app token: ok"
if /usr/bin/gh auth status --hostname github.com >/dev/null 2>&1 && [ -z "${GH_TOKEN:-}" ]; then
  /usr/bin/gh auth logout --hostname github.com >/dev/null 2>&1 && echo "Rick's gh login on this host: logged out"
fi
echo "gh as: $("$HOME/.local/bin/gh" api /installation/repositories -q '[.repositories[].full_name]|join(",")' 2>&1 | head -c 200)"
