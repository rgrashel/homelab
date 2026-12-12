# syntax=docker/dockerfile:1
# Flare (NVIDIA/hyperflare-inference, Rust server) + Local Inference Lab's hyperflare-recipes (ignition export) for
# Inkling 2 Small on greenland's 4x RTX PRO 6000 (SM120). Build-only image: export and serve run from it later.
# Rick 2026-12-12 ~02:2xZ agreed the plan (LIL Inkling-2-Small-NVFP4-CSF + Flare recipe inkling2); 03:1xZ "anything else
# you can download and compile on greenland in preparation?". Steps from hfr docs/model-preparation.md and hfi
# docs/model-preparation.md + Dockerfile (rust 1.94.1, apt deps); CUDA 13.2 to match torch 2.14.1+cu132.
FROM nvidia/cuda:13.2.1-devel-ubuntu24.04
ARG HFI_REV=1204b6d1e03941487feb877e937a622cb47aea5b
ARG HFR_REV=d14ddc9c90bb98e4367119d809f8cb51c58a265e
ARG RUST_VERSION=1.94.1
ARG UV_VERSION=0.13.14
# Builds share greenland with the serving engine: cap compile parallelism (128 cores).
ARG JOBS=32
ENV DEBIAN_FRONTEND=noninteractive RUSTUP_HOME=/opt/rustup CARGO_HOME=/opt/cargo PATH=/opt/cargo/bin:$PATH \
    UV_PYTHON_INSTALL_DIR=/opt/uv-python UV_LINK_MODE=copy UV_CACHE_DIR=/tmp/uv-cache \
    CARGO_BUILD_JOBS=$JOBS MAX_JOBS=$JOBS CUDA_HOME=/usr/local/cuda
RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential cmake ninja-build nasm pkg-config protobuf-compiler libssl-dev python3-dev liburing-dev \
      git curl ca-certificates \
    && rm -rf /var/lib/apt/lists/*
RUN curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain $RUST_VERSION \
    && curl -LsSf https://astral.sh/uv/$UV_VERSION/install.sh | env UV_INSTALL_DIR=/usr/local/bin UV_NO_MODIFY_PATH=1 sh
WORKDIR /opt
RUN git clone https://github.com/NVIDIA/hyperflare-inference.git hfi && git -C hfi checkout -q $HFI_REV
RUN cargo build --locked --release --manifest-path hfi/flare-cli/Cargo.toml --bin flare \
    && install -m755 hfi/flare-cli/target/release/flare /usr/local/bin/flare && rm -rf hfi/flare-cli/target
RUN git clone https://github.com/local-inference-lab/hyperflare-recipes.git hfr && git -C hfr checkout -q $HFR_REV
# uv sync pulls ignition/heliopause from hyperflare-inference main; link then pins them to HFI_REV (same as the flare binary).
RUN cd hfr && uv sync --extra test && python3 scripts/dev_env.py link --flare /opt/hfi --no-sync \
    && python3 scripts/dev_env.py status && rm -rf /tmp/uv-cache
ENV PATH=/opt/hfr/.venv/bin:$PATH
WORKDIR /opt/hfr
