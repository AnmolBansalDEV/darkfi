# syntax=docker/dockerfile:1
#
# darkirc (DarkFi's p2p IRC daemon) container image.
#
# Build (from the repo root):
#   docker build . -t darkfi/darkirc -f ./contrib/docker/darkirc.Dockerfile \
#     --build-arg COMMITISH=$(git rev-parse --short HEAD)
#
# Run (history and keys persisted in the `darkirc-data` volume), then point
# an IRC client at 127.0.0.1:6667:
#   docker run -d --name darkirc \
#     -v darkirc-data:/home/darkfi/.local/share/darkfi \
#     -p 127.0.0.1:6667:6667 \
#     darkfi/darkirc
#   Or use ./contrib/docker/nodes.compose.yml.
#
# Config: the image ships the stock bin/darkirc/darkirc_config.toml with one
# change: the IRC server listens on 0.0.0.0 so it is reachable through `-p`.
# Anyone who can reach that port can read and send as you, so always publish
# it on 127.0.0.1 as above. JSON-RPC stays on 127.0.0.1 inside the container,
# and P2P is outbound-only over Tor, like a default host install. To change
# anything, mount your own config over /etc/darkfi/darkirc_config.toml. For a
# public node, see contrib/deploy.

ARG DEBIAN_VER=trixie

# ---------------------------------------------------------------------------
# 1. Build darkirc (plus zkas and the event graph circuits it embeds)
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
# darkirc embeds the commit hash, which its build.rs reads from git. The build
# context has no .git, so it comes in as a build arg instead (see Use above).
ARG COMMITISH=unknown
ENV COMMITISH=${COMMITISH}

# Lower if rustc gets OOM-killed (e.g. --build-arg CARGO_BUILD_JOBS=2).
ARG CARGO_BUILD_JOBS
RUN --mount=type=cache,target=/root/.cargo/registry \
    --mount=type=cache,target=/root/.cargo/git \
    --mount=type=cache,target=/opt/darkfi/target \
    if [ -n "${CARGO_BUILD_JOBS}" ]; then export CARGO_BUILD_JOBS; else unset CARGO_BUILD_JOBS; fi \
    && make darkirc \
    && install -Dm755 darkirc /out/darkirc

# Derive the container config from the stock one. Fail the build if the
# stock IRC listen line changes, so this can't drift silently.
RUN set -e; cfg=bin/darkirc/darkirc_config.toml; \
    line='#irc_listen = "tcp://127.0.0.1:6667"'; \
    n=$(grep -cxF "$line" "$cfg" || true); \
    if [ "$n" != 1 ]; then echo "expected one '$line' in $cfg, found $n" >&2; exit 1; fi; \
    sed -i 's|^#irc_listen = "tcp://127.0.0.1:6667"$|irc_listen = "tcp://0.0.0.0:6667"|' "$cfg"; \
    install -Dm644 "$cfg" /out/darkirc_config.toml

# ---------------------------------------------------------------------------
# 2. Runtime image
# ---------------------------------------------------------------------------
FROM debian:${DEBIAN_VER}-slim

RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates tini libsqlite3-0 \
    && rm -rf /var/lib/apt/lists/*

RUN useradd --system --create-home --home-dir /home/darkfi --uid 10001 darkfi \
    && install -d -o darkfi -g darkfi /home/darkfi/.local/share/darkfi

COPY --from=builder /out/darkirc /usr/local/bin/darkirc
COPY --from=builder /out/darkirc_config.toml /etc/darkfi/darkirc_config.toml

# Fail the build if a shared library is missing at runtime.
RUN ! ldd /usr/local/bin/darkirc | grep -q 'not found'

USER darkfi
ENV HOME=/home/darkfi
WORKDIR /home/darkfi

# Message history, keys and p2p hostlists.
VOLUME ["/home/darkfi/.local/share/darkfi"]

# IRC server. Publish on 127.0.0.1 only.
EXPOSE 6667

ENTRYPOINT ["/usr/bin/tini", "--", "darkirc", "--config", "/etc/darkfi/darkirc_config.toml"]
