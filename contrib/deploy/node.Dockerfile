# Runtime image for one prebuilt daemon (darkirc or darkfid), built on each
# host by remote.sh from the binary that deploy.sh uploads next to it.
FROM docker.io/library/debian:bookworm-slim

# remote.sh only ever cleans up images carrying this label.
LABEL org.darkfi.deploy=node

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates libsqlite3-0 tini \
    && rm -rf /var/lib/apt/lists/*

ARG BIN
ENV BIN=${BIN}
COPY ${BIN} /usr/local/bin/${BIN}

# Data lives in a volume mounted at ~/.local/share/darkfi, so the default
# datastore paths in the config work unchanged.
RUN useradd --create-home --uid 10001 darkfi \
    && mkdir -p /home/darkfi/.local/share/darkfi \
    && chown -R darkfi:darkfi /home/darkfi
USER darkfi

ENTRYPOINT ["tini", "--", "sh", "-c", "exec /usr/local/bin/$BIN --config /etc/darkfi/config.toml"]
