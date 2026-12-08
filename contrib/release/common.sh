# shellcheck shell=bash
# Shared settings for the release scripts. Source it, don't run it.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

# Tag name in CI, otherwise whatever git describe says.
# shellcheck disable=SC2034 # used by the scripts that source this file
VERSION="${RELEASE_VERSION:-$(git describe --tags --match 'v[0-9]*' --always --dirty)}"
DIST="$ROOT/target/dist"
mkdir -p "$DIST"

# Write <file>.sha256 next to a finished artifact.
checksum() {
	(cd "$(dirname "$1")" && sha256sum "$(basename "$1")" > "$(basename "$1").sha256")
}
