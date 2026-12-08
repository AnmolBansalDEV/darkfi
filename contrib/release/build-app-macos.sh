#!/usr/bin/env bash
# Build the universal macOS app on a Mac and wrap it in a .dmg.
# Output: target/dist/darkfi-app-<version>-macos.dmg
. "$(dirname "$0")/common.sh"

make -C bin/app macos

(cd bin/app/release/macos && ./make-app.sh)
mv bin/app/release/macos/darkfi.dmg "$DIST/darkfi-app-${VERSION}-macos.dmg"
shasum -a 256 "$DIST/darkfi-app-${VERSION}-macos.dmg" > "$DIST/darkfi-app-${VERSION}-macos.dmg.sha256"
