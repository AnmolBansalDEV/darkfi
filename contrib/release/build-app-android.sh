#!/usr/bin/env bash
# Build the Android APK with the app's own build container.
# Output: target/dist/darkfi-app-<version>-android.apk
. "$(dirname "$0")/common.sh"

podman build -t apk bin/app
make -C bin/app android

cp bin/app/darkfi-app.apk "$DIST/darkfi-app-${VERSION}-android.apk"
checksum "$DIST/darkfi-app-${VERSION}-android.apk"
