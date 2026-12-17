# it-proto step 2 (Rick 2026-12-17): the throwaway runner checks out a branch and builds it, to time the build.
# Toolchain = shirelto's CI: JDK 25 (pom maven.compiler.release), Node 22.23.4 (pom/application.properties pin, same
# tarball and SHA-256 as stacks/ci-runner), Maven and npm through the package-proxy caches on australia.
# unzip: without it the Maven wrapper fetches the .tar.gz and fails the pinned zip SHA-256 (2026-12-17).
FROM eclipse-temurin:25-jdk-noble
RUN apt-get update && apt-get install -y --no-install-recommends git xz-utils unzip curl ca-certificates \
    && rm -rf /var/lib/apt/lists/*
ARG NODE_VERSION=22.23.4
ARG NODE_SHA256=1805bcd35e6815559bd2eb97db438d3fdb0eb3a5e6a977b7c1badca76337e9ce
RUN set -e; cd /tmp && curl -fsSL -o node.txz https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-x64.tar.xz \
    && echo "${NODE_SHA256}  node.txz" | sha256sum -c - && mkdir -p /opt/node && tar -xJf node.txz -C /opt/node --strip-components=1 \
    && rm node.txz
ENV PATH=/opt/node/bin:$PATH
ARG DSH=0.2.2-rc.1
RUN npm install --global --no-fund --no-audit "@deepseek-ai/dsh@${DSH}" && npm cache clean --force
COPY maven-settings.xml /opt/maven/settings.xml
COPY entrypoint.sh /opt/it/entrypoint.sh
ENV HOME=/tmp npm_config_registry=http://100.86.175.2:4873/ MVNW_REPOURL=http://100.86.175.2:5007/central \
    MAVEN_GLOBAL_SETTINGS=/opt/maven/settings.xml DSH_TELEMETRY_DISABLED=1
WORKDIR /work
ENTRYPOINT ["/opt/it/entrypoint.sh"]
