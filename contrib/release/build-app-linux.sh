#!/usr/bin/env bash
# Build the app for Linux: a tarball, plus an AppImage if appimagetool is on PATH.
# Output: target/dist/darkfi-app-<version>-linux-<arch>.{tar.gz,AppImage}
. "$(dirname "$0")/common.sh"

make -C bin/app linux

NAME="darkfi-app-${VERSION}-linux-$(uname -m)"
STAGE="$DIST/$NAME"
rm -rf "$STAGE" && mkdir -p "$STAGE"
cp bin/app/darkfi-app.linux "$STAGE/darkfi-app"
cp -r bin/app/assets "$STAGE/"
cp LICENSE.md "$STAGE/"
tar -C "$DIST" -czf "$DIST/$NAME.tar.gz" "$NAME"
rm -rf "$STAGE"
checksum "$DIST/$NAME.tar.gz"

if command -v appimagetool >/dev/null; then
	(cd bin/app/release/linux && ./make-appimage.sh)
	mv bin/app/release/linux/DarkFi-*.AppImage "$DIST/$NAME.AppImage"
	checksum "$DIST/$NAME.AppImage"
fi
ls -l "$DIST"
