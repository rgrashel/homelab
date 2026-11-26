# The GitHub Actions runners for the shirelto org, on australia. Built by build.sh (homelab stack ci-runner).
# Ubuntu 26.04 (Python 3.14) since 2026-11-16: one Python version for CI and the loop host (B3, Rick via ground-control-lead).
FROM ubuntu:26.04
ARG RUNNER_VERSION=2.337.0
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends       ca-certificates curl git python3 tar gzip unzip openssl xz-utils     && rm -rf /var/lib/apt/lists/*     && useradd -m -u 1001 runner
WORKDIR /home/runner/actions-runner
RUN curl -fsSL -o /tmp/runner.tgz https://github.com/actions/runner/releases/download/v${RUNNER_VERSION}/actions-runner-linux-x64-${RUNNER_VERSION}.tar.gz     && tar -xzf /tmp/runner.tgz && rm /tmp/runner.tgz     && ./bin/installdependencies.sh && rm -rf /var/lib/apt/lists/*     && mkdir -p /home/runner/config /home/runner/toolcache /home/runner/.m2 /home/runner/actions-runner/_work /home/runner/.terraform.d/plugin-cache     && chown -R runner:runner /home/runner
# Docker CLI (client only) for shirelto's "Deploy to local" (docker load / tag against the rootless local engine, which
# DOCKER_HOST points at). Static client from download.docker.com, pinned to the engines' version. 2026-11-11.
ARG DOCKER_CLI_VERSION=29.9.1
RUN curl -fsSL https://download.docker.com/linux/static/stable/x86_64/docker-${DOCKER_CLI_VERSION}.tgz \
    | tar -xz -C /usr/local/bin --strip-components=1 docker/docker && docker --version
# CI tools baked in, so jobs download nothing (2026-11-17, agreed in #leads with shirelto-lead and ground-control-lead;
# their workflows switch to these and fail at once, naming the tool, when one is missing). Versions are the ones pinned on
# both repos' main; change one here and in the repo together. SHA-256s checked against each project's own checksum file
# on 2026-11-17 (AWS CLI: no checksum file is published; its hash is the one first downloaded that day).
ARG TERRAFORM_VERSION=1.16.4
ARG TERRAFORM_SHA256=dc94af0eef1147718ad7c8daea792ed199e3e0492eec180d0adafa2a65a879df
ARG TFLINT_VERSION=0.64.0
ARG TFLINT_SHA256=cca9d13e2e1d7a2c627af60ff899a3c9b74212899416aeb96ec764d2ef954537
ARG TFLINT_AWS_VERSION=0.49.0
ARG TFLINT_AWS_SHA256=98a530130d33efd49408f3d0ab9198072192ede413cc2a2ce38295d0922eb1c6
ARG AWSCLI_VERSION=2.38.1
ARG AWSCLI_SHA256=b11ed416d91f4251da363a17706938eeaf0e520745754c104c0c1890dd8363c7
ARG CRANE_VERSION=0.20.2
ARG CRANE_SHA256=c14340087103ba9dadf61d45acd20675490fd0ccbd56ac7901fc1b502137f44b
ARG ACTIONLINT_VERSION=1.7.12
ARG ACTIONLINT_SHA256=8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8
# shellcheck (2026-11-26, shirelto #1277's workflow check and ground-control's check-pipeline.sh); same version as australia-dev (dev-tools).
ARG SHELLCHECK_VERSION=0.11.0
ARG SHELLCHECK_SHA256=8c3be12b05d5c177a04c29e3c78ce89ac86f1595681cab149b65b97c4e227198
RUN set -e; cd /tmp \
    && curl -fsSL -o tf.zip https://releases.hashicorp.com/terraform/${TERRAFORM_VERSION}/terraform_${TERRAFORM_VERSION}_linux_amd64.zip \
    && echo "${TERRAFORM_SHA256}  tf.zip" | sha256sum -c - && unzip -q -o tf.zip terraform -d /usr/local/bin \
    && curl -fsSL -o tflint.zip https://github.com/terraform-linters/tflint/releases/download/v${TFLINT_VERSION}/tflint_linux_amd64.zip \
    && echo "${TFLINT_SHA256}  tflint.zip" | sha256sum -c - && unzip -q -o tflint.zip tflint -d /usr/local/bin \
    && d=/opt/tflint/plugins/github.com/terraform-linters/tflint-ruleset-aws/${TFLINT_AWS_VERSION} && mkdir -p $d \
    && curl -fsSL -o ruleset.zip https://github.com/terraform-linters/tflint-ruleset-aws/releases/download/v${TFLINT_AWS_VERSION}/tflint-ruleset-aws_linux_amd64.zip \
    && echo "${TFLINT_AWS_SHA256}  ruleset.zip" | sha256sum -c - && unzip -q -o ruleset.zip tflint-ruleset-aws -d $d \
    && curl -fsSL -o awscli.zip https://awscli.amazonaws.com/awscli-exe-linux-x86_64-${AWSCLI_VERSION}.zip \
    && echo "${AWSCLI_SHA256}  awscli.zip" | sha256sum -c - && unzip -q awscli.zip && ./aws/install && rm -rf aws \
    && curl -fsSL -o crane.tgz https://github.com/google/go-containerregistry/releases/download/v${CRANE_VERSION}/go-containerregistry_Linux_x86_64.tar.gz \
    && echo "${CRANE_SHA256}  crane.tgz" | sha256sum -c - && tar -xzf crane.tgz -C /usr/local/bin crane \
    && curl -fsSL -o al.tgz https://github.com/rhysd/actionlint/releases/download/v${ACTIONLINT_VERSION}/actionlint_${ACTIONLINT_VERSION}_linux_amd64.tar.gz \
    && echo "${ACTIONLINT_SHA256}  al.tgz" | sha256sum -c - && tar -xzf al.tgz -C /usr/local/bin actionlint \
    && curl -fsSL -o sc.tar.xz https://github.com/koalaman/shellcheck/releases/download/v${SHELLCHECK_VERSION}/shellcheck-v${SHELLCHECK_VERSION}.linux.x86_64.tar.xz \
    && echo "${SHELLCHECK_SHA256}  sc.tar.xz" | sha256sum -c - && tar -xJf sc.tar.xz && install -m 755 shellcheck-v${SHELLCHECK_VERSION}/shellcheck /usr/local/bin/shellcheck && rm -rf shellcheck-v${SHELLCHECK_VERSION} sc.tar.xz \
    && rm -f /tmp/*.zip /tmp/*.tgz \
    && terraform version && tflint --version && aws --version && crane version && actionlint -version && shellcheck --version
# Node.js from nodejs.org (replaces Ubuntu's nodejs package, 2026-11-17): the version shirelto's front-end build pins,
# so Quinoa uses this one instead of downloading Node on a cold runner (shirelto-lead's zero-public-pulls ask).
# Change it here and in shirelto's pom together. SHA-256 from nodejs.org's SHASUMS256.txt, checked 2026-11-17.
ARG NODE_VERSION=22.23.4
ARG NODE_SHA256=1805bcd35e6815559bd2eb97db438d3fdb0eb3a5e6a977b7c1badca76337e9ce
RUN set -e; cd /tmp && curl -fsSL -o node.txz https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-x64.tar.xz \
    && echo "${NODE_SHA256}  node.txz" | sha256sum -c - && mkdir -p /opt/node && tar -xJf node.txz -C /opt/node --strip-components=1 \
    && rm node.txz && for b in node npm npx corepack; do ln -s /opt/node/bin/$b /usr/local/bin/$b; done \
    && node --version && npm --version
# Terraform providers both repos' lock files pin, as a local mirror (terraformrc): these never come from the registry
# again, and a version missing here fails at once. Any other provider still installs directly.
COPY terraformrc /opt/terraform/terraformrc
RUN set -e; t=$(mktemp -d) && cd $t && printf '%s\n' 'terraform {' '  required_providers {' \
      '    aws    = { source = "hashicorp/aws", version = "6.67.0" }' \
      '    random = { source = "hashicorp/random", version = "3.7.2" }' \
      '    docker = { source = "kreuzwerker/docker", version = "3.6.2" }' '  }' '}' > main.tf \
    && terraform providers mirror -platform=linux_amd64 /opt/terraform/mirror && cd / && rm -rf $t \
    && mkdir -p /home/runner/.cache && chown runner:runner /home/runner/.cache
# Package caches on australia (stack package-proxy, 2026-11-17): Maven through global settings (workflows pass
# -gs /opt/maven/settings.xml), the Maven wrapper's download and npm through the variables below. IMAGE_CACHE_*: the
# HTTPS pull-through caches for Docker Hub and mcr.microsoft.com; jobs swap the registry host and keep the digest.
COPY maven-settings.xml /opt/maven/settings.xml
COPY --chown=runner:runner entrypoint.sh /home/runner/entrypoint.sh
USER runner
# npm and Playwright caches live in the per-runner "cache" volume (compose), kept between jobs.
ENV RUNNER_TOOL_CACHE=/home/runner/toolcache AGENT_TOOLSDIRECTORY=/home/runner/toolcache \
    TF_CLI_CONFIG_FILE=/opt/terraform/terraformrc TFLINT_PLUGIN_DIR=/opt/tflint/plugins \
    npm_config_cache=/home/runner/.cache/npm PLAYWRIGHT_BROWSERS_PATH=/home/runner/.cache/ms-playwright \
    npm_config_registry=http://100.86.175.2:4873/ MVNW_REPOURL=http://100.86.175.2:5007/central \
    MAVEN_GLOBAL_SETTINGS=/opt/maven/settings.xml \
    IMAGE_CACHE_DOCKERHUB=australia.tail6fa71e.ts.net:5006 IMAGE_CACHE_MCR=australia.tail6fa71e.ts.net:5008
ENTRYPOINT ["bash", "/home/runner/entrypoint.sh"]
