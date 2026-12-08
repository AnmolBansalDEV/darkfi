#!/usr/bin/env bash
# Build release artifacts in containers. The host needs only podman or docker,
# except app-macos, which runs natively on a Mac.
#
# Usage: contrib/release/build.sh <target>...
# Targets: darkfid darkirc lilith app-linux app-windows app-android app-macos all
# Output:  target/dist/, one file per artifact plus a .sha256 next to it.
#
# Env: CONTAINER=podman|docker  (default: podman if installed)
#      RELEASE_VERSION=v0.5.0   (default: git describe)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

ENGINE="${CONTAINER:-$(command -v podman >/dev/null && echo podman || echo docker)}"
BUILDER=darkfi-release-builder
APK_BUILDER=darkfi-apk-builder
CACHE=darkfi-release-cache

# Worktrees keep .git outside the tree, so resolve the version and the commit
# (darkirc embeds it, see bin/darkirc/build.rs) on the host.
export RELEASE_VERSION="${RELEASE_VERSION:-$(git describe --tags --match 'v[0-9]*' --always --dirty)}"
export COMMITISH="${COMMITISH:-$(git rev-parse --short HEAD)}"

# Run as the calling user, so build outputs in the tree stay owned by them.
if [ "$ENGINE" = podman ]; then AS_USER=(--userns=keep-id); else AS_USER=(--user "$(id -u):$(id -g)"); fi

run_builder() {
	"$ENGINE" run --rm "${AS_USER[@]}" -v "$ROOT:/src" -w /src -v "$CACHE:/cache" \
		-e RELEASE_VERSION -e COMMITISH "$BUILDER" "$@"
}

builder_image() {
	"$ENGINE" build -t "$BUILDER" -f contrib/release/builder.Dockerfile contrib/release
}

build_android() {
	# Fonts, video and zkas circuits are prepared in the builder image, then
	# the APK is built in the app's own Android image.
	run_builder make -C bin/app android-prep
	"$ENGINE" build -t "$APK_BUILDER" bin/app
	# The Android image keeps its toolchain under /usr/local/cargo, so it runs
	# as root. Rootless podman maps that root to the calling user; under docker,
	# hand the outputs back afterwards.
	local fix_owner=true
	[ "$ENGINE" = docker ] && fix_owner="chown -R $(id -u):$(id -g) target darkfi-app.apk"
	"$ENGINE" run --rm -v "$ROOT:/root/darkfi" -w /root/darkfi/bin/app -e COMMITISH "$APK_BUILDER" \
		sh -c "make android-build && $fix_owner"
	mkdir -p target/dist
	local apk="target/dist/darkfi-app-${RELEASE_VERSION}-android.apk"
	cp bin/app/darkfi-app.apk "$apk"
	(cd target/dist && sha256sum "$(basename "$apk")" > "$(basename "$apk").sha256")
}

build_target() {
	case "$1" in
	darkfid|darkirc|lilith) builder_image && run_builder contrib/release/build-daemon.sh "$1" ;;
	app-linux)   builder_image && run_builder contrib/release/build-app-linux.sh ;;
	app-windows) builder_image && run_builder contrib/release/build-app-windows.sh ;;
	app-android) builder_image && build_android ;;
	app-macos)
		[ "$(uname -s)" = Darwin ] || { echo "app-macos must run on a Mac" >&2; return 1; }
		contrib/release/build-app-macos.sh ;;
	*) echo "unknown target: $1" >&2; return 1 ;;
	esac
}

[ $# -gt 0 ] || { sed -n '2,11p' "$0"; exit 1; }
targets=("$@")
[ "$1" = all ] && targets=(darkfid darkirc lilith app-linux app-windows app-android)

for t in "${targets[@]}"; do
	echo "==> $t ($RELEASE_VERSION, $ENGINE)"
	build_target "$t"
done
ls -l target/dist
