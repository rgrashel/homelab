# DeepSeek Harness (dsh) web UI with its token redirector. node:24.22.1-bookworm-slim by digest; dsh pinned.
FROM node@sha256:be8204d4bd327363357f532187b752ff62759c31bedf98e9e18fc08c9cbd605c
RUN apt-get update && apt-get install -y --no-install-recommends tini git ca-certificates curl python3 \
 && rm -rf /var/lib/apt/lists/*
RUN npm install -g @deepseek-ai/dsh@0.2.2-rc.5 && npm cache clean --force
COPY profile /opt/dsh/profile
COPY redirector.js entrypoint.sh models-sync.mjs /opt/dsh/
RUN chmod -R a+rX /opt/dsh && chmod 755 /opt/dsh/entrypoint.sh && install -d -o node -g node /home/node/.dsh /home/node/Documents /home/node/General
USER node
ENV DSH_HOME=/home/node/.dsh DSH_TELEMETRY_DISABLED=1
WORKDIR /home/node
ENTRYPOINT ["tini", "--", "/opt/dsh/entrypoint.sh"]
