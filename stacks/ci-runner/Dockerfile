# The GitHub Actions runners for the shirelto org, on australia. Built by build.sh (homelab stack ci-runner).
# Ubuntu 26.04 (Python 3.14) since 2026-11-16: one Python version for CI and the loop host (B3, Rick via ground-control-lead).
FROM ubuntu:26.04
ARG RUNNER_VERSION=2.337.0
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends       ca-certificates curl git python3 nodejs tar gzip unzip openssl     && rm -rf /var/lib/apt/lists/*     && useradd -m -u 1001 runner
WORKDIR /home/runner/actions-runner
RUN curl -fsSL -o /tmp/runner.tgz https://github.com/actions/runner/releases/download/v${RUNNER_VERSION}/actions-runner-linux-x64-${RUNNER_VERSION}.tar.gz     && tar -xzf /tmp/runner.tgz && rm /tmp/runner.tgz     && ./bin/installdependencies.sh && rm -rf /var/lib/apt/lists/*     && mkdir -p /home/runner/config /home/runner/toolcache /home/runner/.m2 /home/runner/actions-runner/_work /home/runner/.terraform.d/plugin-cache     && chown -R runner:runner /home/runner
# Docker CLI (client only) for shirelto's "Deploy to local" (docker load / tag against the rootless local engine, which
# DOCKER_HOST points at). Static client from download.docker.com, pinned to the engines' version. 2026-11-11.
ARG DOCKER_CLI_VERSION=29.9.1
RUN curl -fsSL https://download.docker.com/linux/static/stable/x86_64/docker-${DOCKER_CLI_VERSION}.tgz \
    | tar -xz -C /usr/local/bin --strip-components=1 docker/docker && docker --version
COPY --chown=runner:runner entrypoint.sh /home/runner/entrypoint.sh
USER runner
ENV RUNNER_TOOL_CACHE=/home/runner/toolcache AGENT_TOOLSDIRECTORY=/home/runner/toolcache
ENTRYPOINT ["bash", "/home/runner/entrypoint.sh"]
