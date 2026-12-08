# Builder image for darkfid and the Linux and Windows app builds.
# Used by contrib/release/build.sh; the source tree is mounted at /src.
FROM docker.io/library/ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive
# Build deps from contrib/dependency_setup.sh, plus the Windows cross
# toolchain from bin/app/README.md. The MSVC headers that cargo-xwin
# downloads need clang 19 or newer; Ubuntu 24.04 defaults to 18.
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates curl wget git make cmake gcc g++ pkg-config file \
        libasound2-dev libclang-dev libfontconfig1-dev liblzma-dev libssl-dev \
        libsqlcipher-dev libsqlite3-dev \
        clang-19 lld-19 llvm-19 ninja-build nasm gcc-mingw-w64-x86-64 nsis zip \
    && rm -rf /var/lib/apt/lists/*

ENV RUSTUP_HOME=/usr/local/rustup \
    PATH=/usr/lib/llvm-19/bin:/usr/local/cargo/bin:$PATH
RUN curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs \
        | CARGO_HOME=/usr/local/cargo sh -s -- -y --no-modify-path \
            --profile minimal --default-toolchain stable \
    && rustup target add wasm32-unknown-unknown x86_64-pc-windows-msvc \
    && rustup component add llvm-tools \
    && CARGO_HOME=/usr/local/cargo cargo install --locked --root /usr/local cargo-xwin \
    && rm -rf /usr/local/cargo/registry \
    && chmod -R a+rX /usr/local/rustup /usr/local/cargo

RUN wget -q -O /usr/local/bin/appimagetool \
        https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage \
    && chmod +x /usr/local/bin/appimagetool
ENV APPIMAGE_EXTRACT_AND_RUN=1

# Writable caches. build.sh mounts a named volume here, which starts out
# with these permissions, so builds run as the calling user can use it.
RUN mkdir -p /cache/cargo /cache/home && chmod -R 1777 /cache
ENV CARGO_HOME=/cache/cargo HOME=/cache/home XWIN_CACHE_DIR=/cache/home/xwin
