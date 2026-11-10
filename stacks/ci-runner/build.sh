#!/usr/bin/env bash
# build.sh   Builds the runner image from this folder.
cd "$(dirname "$0")" && docker build -t ci-runner:local .
