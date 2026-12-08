#!/usr/bin/env bash
# Nightly builds for cron: fetch the branch, and if it moved since the last
# nightly, build every target with contrib/release/build.sh and keep the
# result in a dated directory with checksums.
#
# Example crontab line (03:00 UTC every day; cron mails the output on failure
# if MAILTO is set):
#   0 3 * * *  /srv/darkfi-nightly/nightly.sh >> /srv/darkfi-nightly/nightly.log 2>&1
#
# Copy this script out of the repo to install it, so the cron job never runs
# from a tree it is about to update. It keeps its own clean clone.
#
# Env (all optional):
#   NIGHTLY_DIR  where everything lives (default: ~/darkfi-nightly)
#   REPO_URL     default: https://git.dark.fi/darkrenaissance/darkfi
#   BRANCH       default: master
#   TARGETS      default: darkfid darkirc lilith app-linux app-windows app-android
#                (app-macos needs a Mac: run this there with TARGETS=app-macos)
#   KEEP         how many nightlies to keep (default: 3)
#   PUBLISH      command run after a build, with the build directory as $1,
#                e.g. 'rsync -a --delete "$1"/ web:/var/www/nightly/latest/'
#   FORCE=1      build even if the branch did not move
#
# Layout: $NIGHTLY_DIR/src (clone), builds/<version>/ (files, SHA256SUMS,
# BUILD-INFO), latest -> builds/<newest>, last-commit.
set -euo pipefail

NIGHTLY_DIR="${NIGHTLY_DIR:-$HOME/darkfi-nightly}"
REPO_URL="${REPO_URL:-https://git.dark.fi/darkrenaissance/darkfi}"
BRANCH="${BRANCH:-master}"
TARGETS="${TARGETS:-darkfid darkirc lilith app-linux app-windows app-android}"
KEEP="${KEEP:-3}"

SRC="$NIGHTLY_DIR/src"
BUILDS="$NIGHTLY_DIR/builds"
mkdir -p "$BUILDS"

log() { echo "$(date -u '+%F %T') $*"; }

# One build at a time: if last night's build is still running, skip.
exec 9>"$NIGHTLY_DIR/.lock"
if ! flock -n 9; then
	log "previous nightly still running, skipping"
	exit 0
fi

if [ ! -d "$SRC/.git" ]; then
	log "cloning $REPO_URL"
	git clone --quiet --branch "$BRANCH" "$REPO_URL" "$SRC"
fi
cd "$SRC"
git fetch --quiet origin "$BRANCH"
# This clone belongs to the nightly job; local edits here are not expected.
git checkout --quiet --detach "origin/$BRANCH"

COMMIT="$(git rev-parse --short=9 HEAD)"
if [ "${FORCE:-0}" != 1 ] && [ "$(cat "$NIGHTLY_DIR/last-commit" 2>/dev/null)" = "$COMMIT" ]; then
	log "$BRANCH is still at $COMMIT, nothing to build"
	exit 0
fi

VERSION="nightly-$(date -u +%Y%m%d)-$COMMIT"
OUT="$BUILDS/$VERSION"
log "building $VERSION: $TARGETS"

rm -rf target/dist
ok=() failed=()
for t in $TARGETS; do
	if RELEASE_VERSION="$VERSION" "${BUILD_SH:-contrib/release/build.sh}" "$t"; then
		ok+=("$t")
	else
		failed+=("$t")
		log "$t failed"
	fi
done

mkdir -p "$OUT"
if [ -d target/dist ]; then
	find target/dist -maxdepth 1 -type f ! -name '*.sha256' -exec mv -t "$OUT" {} +
fi
(
	cd "$OUT"
	files=(*)
	[ -e "${files[0]}" ] && sha256sum -- "${files[@]}" > SHA256SUMS
	{
		echo "commit:  $(git -C "$SRC" rev-parse HEAD)"
		echo "branch:  $BRANCH"
		echo "built:   $(date -u '+%F %T UTC')"
		echo "ok:      ${ok[*]:-none}"
		echo "failed:  ${failed[*]:-none}"
		echo "signed:  no"
	} > BUILD-INFO
)
echo "$COMMIT" > "$NIGHTLY_DIR/last-commit"

# Point latest at the new build without a moment where it is missing.
ln -sfn "builds/$VERSION" "$NIGHTLY_DIR/latest.tmp"
mv -T "$NIGHTLY_DIR/latest.tmp" "$NIGHTLY_DIR/latest"

# Keep the newest $KEEP nightlies.
find "$BUILDS" -mindepth 1 -maxdepth 1 -type d -name 'nightly-*' -printf '%T@ %p\n' \
	| sort -rn | tail -n +"$((KEEP + 1))" | cut -d' ' -f2- \
	| while read -r old; do rm -rf -- "$old"; done

if [ -n "${PUBLISH:-}" ]; then
	log "publishing"
	sh -c "$PUBLISH" nightly "$OUT"
fi

log "done: ok=${ok[*]:-none} failed=${failed[*]:-none}"
[ "${#failed[@]}" -eq 0 ]
