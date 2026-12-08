#!/usr/bin/env bash
# Build one of the Linux daemons (darkfid, darkirc, lilith, ...) and pack it
# with its default config.
# Usage: build-daemon.sh <name>
# Output: target/dist/<name>-<version>-linux-<arch>.tar.gz
. "$(dirname "$0")/common.sh"

BIN="${1:?usage: build-daemon.sh <name>}"
make "$BIN"

NAME="${BIN}-${VERSION}-linux-$(uname -m)"
STAGE="$DIST/$NAME"
rm -rf "$STAGE" && mkdir -p "$STAGE"
cp "$BIN" "$STAGE/"
cp LICENSE.md "$STAGE/"
cp bin/"$BIN"/*_config.toml "$STAGE/" 2>/dev/null || true

tar -C "$DIST" -czf "$DIST/$NAME.tar.gz" "$NAME"
rm -rf "$STAGE"
checksum "$DIST/$NAME.tar.gz"
echo "Built $DIST/$NAME.tar.gz"
