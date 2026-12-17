# it-proto: throwaway test container, step 1 (Rick 2026-12-17): dsh only, prompt in, result out, container gone.
FROM node:22-bookworm-slim
ARG DSH=0.2.2-rc.1
RUN npm install --global --no-fund --no-audit "@deepseek-ai/dsh@${DSH}" && npm cache clean --force
COPY dsh-patch.yml /opt/it/dsh-patch.yml
COPY entrypoint.sh /opt/it/entrypoint.sh
ENV DSH_HOME=/tmp/gc-dsh-home DSH_TELEMETRY_DISABLED=1 HOME=/tmp
WORKDIR /work
ENTRYPOINT ["/opt/it/entrypoint.sh"]
