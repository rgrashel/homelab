#!/usr/bin/env bash
# entrypoint.sh [register <token>]   With "register": registers this runner with the repository once and keeps its
# identity in the config volume. Without arguments: runs the registered runner; if it is not registered, says so and waits.
# The runner's name comes from RUNNER_NAME (default australia); its label is always "australia", which is what the
# workflow's runs-on names, so every runner with that label takes jobs. The repository comes from RUNNER_URL.
set -u
CFG=/home/runner/config
NAME=${RUNNER_NAME:-australia}
URL=${RUNNER_URL:-https://github.com/shirelto/ground-control}
cd /home/runner/actions-runner || exit 1
if [ "${1:-}" = "register" ]; then
  [ -n "${2:-}" ] || { echo "usage: register <token>"; exit 2; }
  ./config.sh --unattended --replace --url "$URL" --token "$2" \
      --name "$NAME" --labels australia --work _work || exit 1
  cp .runner .credentials .credentials_rsaparams "$CFG"/ && echo "registered as $NAME; identity saved"
  exit 0
fi
if [ ! -f "$CFG/.runner" ]; then
  echo "runner $NAME is not registered yet; run register.sh in ~/.homelab/stacks/ci-runner on australia"; sleep 3600; exit 1
fi
cp "$CFG"/.runner "$CFG"/.credentials "$CFG"/.credentials_rsaparams . || exit 1
exec ./run.sh
