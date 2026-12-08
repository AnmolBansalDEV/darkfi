#!/usr/bin/env bash
# Cross-build the Windows app on Linux with cargo-xwin, then zip it and
# make the NSIS installer. See bin/app/README.md for the host packages.
# Output: target/dist/darkfi-app-<version>-win64.{zip,-installer.exe}
. "$(dirname "$0")/common.sh"

make -C bin/app win64-msvc

(cd bin/app/release/win && ./package.sh)
mv bin/app/release/win/darkfi-*.zip "$DIST/darkfi-app-${VERSION}-win64.zip"
mv bin/app/release/win/darkfi-win64-*-installer.exe "$DIST/darkfi-app-${VERSION}-win64-installer.exe"
checksum "$DIST/darkfi-app-${VERSION}-win64.zip"
checksum "$DIST/darkfi-app-${VERSION}-win64-installer.exe"
