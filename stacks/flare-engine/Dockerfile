# NVIDIA's own flare v0.7.4 release binary (github.com/NVIDIA/hyperflare-inference releases, flare-linux-amd64.tgz, sha256
# pinned in install.sh) on a pinned Debian trixie-slim. Not Local Inference Lab's ghcr image (unsigned, moving tag). The binary
# needs only glibc >= 2.34 (readelf, 2026-12-21); CUDA comes from the NVIDIA container toolkit at run time.
FROM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979
COPY flare /usr/local/bin/flare
# flare resolves its home from the passwd entry: uid 2000 = lab-lead on australia, so state files stay lab-lead's.
RUN useradd -u 2000 -m -d /home/flare -s /usr/sbin/nologin flare
USER flare
ENTRYPOINT ["/usr/local/bin/flare"]
