#!/usr/bin/env bash
# Runs on tasmania (the control node; it alone reaches both machines): copy one experiment's exported inputs from
# australia-dev ~/gc-work/experiments/export/<name>/ to greenland /data/experiments/inputs/<name>/ and check them
# against the folder's MANIFEST.sha256 on greenland (ground-control-lead's ab-run.sh inputs: bundle, mockups, caches,
# prompt). Streams through tasmania; nothing is kept here. An existing target is replaced only when the manifest differs.
#   stacks/experiment-runner/pull-inputs.sh x1175
set -euo pipefail
name=${1:?usage: pull-inputs.sh <experiment name>}
case $name in *[!A-Za-z0-9._-]*|'') echo "bad name: $name" >&2; exit 1;; esac
S="ssh -F $HOME/homelab/hosts/tasmania/ssh_config"
src="gc-work/experiments/export/$name" dst="/data/experiments/inputs/$name"
$S australia-dev "test -s ~/$src/MANIFEST.sha256" || { echo "no ~/$src/MANIFEST.sha256 on australia-dev" >&2; exit 1; }
if [ "$($S australia-dev "sha256sum < ~/$src/MANIFEST.sha256")" = "$($S greenland "sha256sum < $dst/MANIFEST.sha256 2>/dev/null" || true)" ] \
   && $S greenland "cd $dst && sha256sum --quiet -c MANIFEST.sha256"; then echo "pull-inputs: $name already on greenland, verified"; exit 0; fi
$S greenland "rm -rf $dst.part && mkdir -p $dst.part"
$S australia-dev "tar -C ~/$src -cf - ." | $S greenland "tar -C $dst.part -xf -"
$S greenland "cd $dst.part && sha256sum --quiet -c MANIFEST.sha256 && rm -rf $dst && mv $dst.part $dst && du -sh $dst"
echo "pull-inputs: $name copied to greenland:$dst and verified against its MANIFEST.sha256"
