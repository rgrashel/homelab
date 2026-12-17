# it-proto step 3 (Rick 2026-12-17): the throwaway runner runs shirelto's dev-up against a throwaway privileged
# Docker-in-Docker sidecar (Rick chose option 2) and takes a Playwright screenshot of the login page.
# Adds to step 2 what dev-up's preflight and helpers call (src/build/dev.sh): the Docker CLI + compose plugin, python3,
# openssl, iproute2 (ss), socat; and Playwright 1.64.1 (src/smoke's pin) with Chromium.
FROM homelab/it-proto:step2
USER root
RUN apt-get update && apt-get install -y --no-install-recommends python3 openssl iproute2 socat \
    && rm -rf /var/lib/apt/lists/*
COPY --from=docker:29-cli /usr/local/bin/docker /usr/local/bin/docker
COPY --from=docker:29-cli /usr/local/libexec/docker/cli-plugins/docker-compose /usr/local/libexec/docker/cli-plugins/docker-compose
ENV PLAYWRIGHT_BROWSERS_PATH=/opt/pw-browsers
RUN npm install --global --no-fund --no-audit playwright@1.64.1 && playwright install --with-deps chromium \
    && rm -rf /var/lib/apt/lists/* && npm cache clean --force && chmod -R a+rX /opt/pw-browsers
COPY entrypoint.sh shot.cjs /opt/it/
ENTRYPOINT ["/opt/it/entrypoint.sh"]
