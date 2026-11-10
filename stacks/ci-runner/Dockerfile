# The GitHub Actions runner for rgrashel/ground-control, on australia. Built by build.sh (homelab stack ci-runner).
FROM ubuntu:24.04
ARG RUNNER_VERSION=2.337.0
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends       ca-certificates curl git python3 nodejs tar gzip unzip openssl     && rm -rf /var/lib/apt/lists/*     && useradd -m -u 1001 runner
WORKDIR /home/runner/actions-runner
RUN curl -fsSL -o /tmp/runner.tgz https://github.com/actions/runner/releases/download/v${RUNNER_VERSION}/actions-runner-linux-x64-${RUNNER_VERSION}.tar.gz     && tar -xzf /tmp/runner.tgz && rm /tmp/runner.tgz     && ./bin/installdependencies.sh && rm -rf /var/lib/apt/lists/*     && mkdir -p /home/runner/config /home/runner/toolcache /home/runner/.m2 /home/runner/actions-runner/_work /home/runner/.terraform.d/plugin-cache     && chown -R runner:runner /home/runner
COPY --chown=runner:runner entrypoint.sh /home/runner/entrypoint.sh
USER runner
ENV RUNNER_TOOL_CACHE=/home/runner/toolcache AGENT_TOOLSDIRECTORY=/home/runner/toolcache
ENTRYPOINT ["bash", "/home/runner/entrypoint.sh"]
