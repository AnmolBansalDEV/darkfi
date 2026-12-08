# Builds fully static (musl) binaries that run on any x86_64 Linux, with no
# shared libraries needed.
#
# Use (from the repo root):
#   docker build . --shm-size=196m -f contrib/docker/static.Dockerfile -o static-bins \
#     --build-arg COMMITISH=$(git rev-parse --short HEAD)
# Optional: --build-arg BINS="darkirc lilith" to pick which binaries to build.
# The binaries end up in ./static-bins.
#
# Known issue: musl builds of anything that pulls in wasmer or randomx (darkfid,
# and darkirc via the darkfi crate) currently fail. On musl both ask bindgen for
# its "static" feature while bindgen's defaults enable "runtime", and clang-sys
# refuses both at once. That needs a dependency feature fix, not a Dockerfile one.

ARG ALPINE_VER=3.25
# Alpine has no static SQLCipher package, so it is built from source. 4.6.1 is
# what Debian 13 and Alpine 3.25 ship; 4.7+ moved to a new build system.
ARG SQLCIPHER_VER=4.6.1
ARG BINS="darkirc lilith taud"

FROM docker.io/library/alpine:${ALPINE_VER} AS builder

ARG SQLCIPHER_VER

RUN apk add --no-cache bash curl file git make gcc musl-dev openssl-dev \
      openssl-libs-static tcl-dev zlib-static

RUN curl -fsSL -o sqlcipher.tar.gz \
        https://github.com/sqlcipher/sqlcipher/archive/refs/tags/v${SQLCIPHER_VER}.tar.gz \
    && tar xf sqlcipher.tar.gz && rm sqlcipher.tar.gz \
    && cd sqlcipher-${SQLCIPHER_VER} \
    && ./configure --prefix=/usr/local --disable-shared --enable-static \
        --enable-cross-thread-connections --enable-releasemode \
    && make -j"$(nproc)" && make install \
    && cd .. && rm -rf sqlcipher-${SQLCIPHER_VER}

RUN curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs \
      | sh -s -- -y --profile minimal --default-toolchain none
ENV PATH="/root/.cargo/bin:${PATH}"

WORKDIR /opt/darkfi
COPY rust-toolchain.toml ./
RUN rustup toolchain install && rustup target add wasm32-unknown-unknown

FROM builder AS rust_builder

ARG BINS
COPY . .
# darkirc embeds the commit hash, which its build.rs reads from git. The build
# context has no .git, so it comes in as a build arg instead (see Use above).
ARG COMMITISH=unknown
ENV COMMITISH=${COMMITISH}
# Enable only the static-linking RUSTFLAGS line of the Makefile. Uncommenting
# every RUSTFLAGS line would let the later target_cpu=native one win, which
# gives neither static nor portable binaries.
RUN sed -i 's,^#RUSTFLAGS = -C target-feature=+crt-static,RUSTFLAGS = -C target-feature=+crt-static,' Makefile \
    && grep -q '^RUSTFLAGS = -C target-feature=+crt-static' Makefile
RUN make ${BINS} \
    && mkdir compiled-bins \
    && for b in ${BINS}; do cp -a "$b" compiled-bins/; done \
    && for b in compiled-bins/*; do \
         file -L "$b" | grep -Eq 'statically linked|static-pie linked' \
           || { file -L "$b"; echo "$b is not static" >&2; exit 1; }; \
       done

FROM scratch
COPY --from=rust_builder /opt/darkfi/compiled-bins/* ./
