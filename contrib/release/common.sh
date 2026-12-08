# Shared settings for the release scripts. Source it, don't run it.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

# Tag name in CI, otherwise whatever git describe says.
VERSION="${RELEASE_VERSION:-$(git describe --tags --always --dirty)}"
DIST="$ROOT/target/dist"
mkdir -p "$DIST"

# Write <file>.sha256 next to a finished artifact.
checksum() {
	(cd "$(dirname "$1")" && sha256sum "$(basename "$1")" > "$(basename "$1").sha256")
}
