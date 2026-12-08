#!/usr/bin/env bash
# Build darkfid for Linux and pack it with its default config.
# Output: target/dist/darkfid-<version>-linux-<arch>.tar.gz
. "$(dirname "$0")/common.sh"

make darkfid

NAME="darkfid-${VERSION}-linux-$(uname -m)"
STAGE="$DIST/$NAME"
rm -rf "$STAGE" && mkdir -p "$STAGE"
cp darkfid "$STAGE/"
cp bin/darkfid/darkfid_config.toml LICENSE.md "$STAGE/"

tar -C "$DIST" -czf "$DIST/$NAME.tar.gz" "$NAME"
rm -rf "$STAGE"
checksum "$DIST/$NAME.tar.gz"
echo "Built $DIST/$NAME.tar.gz"
