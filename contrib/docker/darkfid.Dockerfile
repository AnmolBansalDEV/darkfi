# syntax=docker/dockerfile:1
#
# DarkFi node (darkfid) container image.
#
# Build (from the repo root):
#   docker build . -t darkfi/darkfid -f ./contrib/docker/darkfid.Dockerfile
#
# Run (testnet; chain data persisted in the `darkfid-data` volume):
#   docker run -d --name darkfid \
#     -v darkfid-data:/home/darkfi/.local/share/darkfi \
#     -p 127.0.0.1:18345:18345 \
#     darkfi/darkfid
#
#   Other networks: append `--network mainnet` (RPC port 8345) or
#   `--network localnet` (RPC port 28345) and publish that port instead.
#   Or use ./contrib/docker/nodes.compose.yml.
#
# Config: the image ships the stock bin/darkfid/darkfid_config.toml with one
# change: the main JSON-RPC listens on 0.0.0.0 so it is reachable through
# `-p`. That RPC has no authentication, so always publish it on 127.0.0.1 as
# above. Other containers on the same Docker network can also reach it; run
# the node on its own network if that matters. The management RPC (p2p/dnet
# methods) stays on 127.0.0.1 inside the container, and P2P is outbound-only,
# like a default host install. To change anything, mount your own config over
# /etc/darkfi/darkfid_config.toml. For a public node, see contrib/deploy.
#
# Disk: the build leaves ~2.5 GB of BuildKit cache mounts (cargo registry +
# target/) plus ~2 GB of builder layers, so rebuilds are incremental.
# `docker rmi` does not free them; `docker builder prune` does.

ARG DEBIAN_VER=trixie

# ---------------------------------------------------------------------------
# 1. Build darkfid (plus zkas and the wasm contracts it embeds)
# ---------------------------------------------------------------------------
FROM debian:${DEBIAN_VER}-slim AS builder

RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl git make cmake gcc g++ pkg-config \
      clang libclang-dev libssl-dev liblzma-dev libsqlite3-dev \
    && rm -rf /var/lib/apt/lists/*

# Toolchain channel comes from rust-toolchain.toml (stable).
RUN curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs \
      | sh -s -- -y --profile minimal --default-toolchain stable \
      --target wasm32-unknown-unknown
ENV PATH="/root/.cargo/bin:${PATH}"

WORKDIR /opt/darkfi
COPY . .

# Lower if rustc gets OOM-killed (e.g. --build-arg CARGO_BUILD_JOBS=2).
ARG CARGO_BUILD_JOBS
RUN --mount=type=cache,target=/root/.cargo/registry \
    --mount=type=cache,target=/root/.cargo/git \
    --mount=type=cache,target=/opt/darkfi/target \
    if [ -n "${CARGO_BUILD_JOBS}" ]; then export CARGO_BUILD_JOBS; else unset CARGO_BUILD_JOBS; fi \
    && make darkfid \
    && install -Dm755 darkfid /out/darkfid

# Derive the container config from the stock one. Fail the build if the
# stock RPC listen lines change, so this can't drift silently.
RUN set -e; cfg=bin/darkfid/darkfid_config.toml; \
    for port in 8345 18345 28345; do \
      line="rpc_listen = [\"tcp://127.0.0.1:${port}\"]"; \
      n=$(grep -cxF "$line" "$cfg" || true); \
      if [ "$n" != 1 ]; then echo "expected one '$line' in $cfg, found $n" >&2; exit 1; fi; \
      sed -i "s|^rpc_listen = \[\"tcp://127.0.0.1:${port}\"\]\$|rpc_listen = [\"tcp://0.0.0.0:${port}\"]|" "$cfg"; \
    done; \
    install -Dm644 "$cfg" /out/darkfid_config.toml

# ---------------------------------------------------------------------------
# 2. Runtime image
# ---------------------------------------------------------------------------
FROM debian:${DEBIAN_VER}-slim

RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates tini libsqlite3-0 libstdc++6 \
    && rm -rf /var/lib/apt/lists/*

RUN useradd --system --create-home --home-dir /home/darkfi --uid 10001 darkfi \
    && install -d -o darkfi -g darkfi /home/darkfi/.local/share/darkfi

COPY --from=builder /out/darkfid /usr/local/bin/darkfid
COPY --from=builder /out/darkfid_config.toml /etc/darkfi/darkfid_config.toml

# Fail the build if a shared library is missing at runtime.
RUN ! ldd /usr/local/bin/darkfid | grep -q 'not found'

USER darkfi
ENV HOME=/home/darkfi
WORKDIR /home/darkfi

# Chain database and p2p hostlists (paths come from the config's ~/.local/share).
VOLUME ["/home/darkfi/.local/share/darkfi"]

# Main JSON-RPC: mainnet / testnet / localnet. Publish on 127.0.0.1 only.
EXPOSE 8345 18345 28345

ENTRYPOINT ["/usr/bin/tini", "--", "darkfid", "--config", "/etc/darkfi/darkfid_config.toml"]
CMD ["--network", "testnet"]
