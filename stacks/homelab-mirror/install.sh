#!/usr/bin/env bash
# Private GitHub mirror of this repo (Rick 2026-12-16): git@github.com:rgrashel/homelab, written by a deploy key that can
# reach only that repo (~lab-lead/.ssh/homelab-github-deploy, created on tasmania; public half added by Rick). The source
# of truth stays /srv/homelab.git; GitHub is for Rick to browse. Installs the post-receive hook and GitHub's host key
# (ED25519 SHA256:+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU, GitHub's published fingerprint).
set -euo pipefail
cd "$(dirname "$0")"
[ "$(id -un)" = lab-lead ] || { echo "apply as lab-lead"; exit 1; }
install -m 644 github_known_hosts /srv/homelab.git/github_known_hosts
install -m 775 post-receive /srv/homelab.git/hooks/post-receive
echo "homelab-mirror: hook installed; last: $(tail -1 /srv/homelab.git/mirror.log 2>/dev/null || echo none yet)"
