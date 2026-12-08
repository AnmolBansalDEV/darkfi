#!/usr/bin/env bash
# Turn a daemon's default config into a public-node config.
#
# Usage: render-config.sh <darkirc|darkfid> <default_config.toml> <ipv4> [ipv6]
# Prints the new config on stdout.
#
# Each edit replaces one exact line of the shipped default config, and the
# script fails if that line is missing, so upstream changes to the defaults
# break loudly here instead of producing a half-public node.
set -euo pipefail

BIN="$1" SRC="$2" IP4="$3" IP6="${4:-}"
INBOUND_SLOTS="${INBOUND_SLOTS:-64}"
NETWORK="${NETWORK:-testnet}" # darkfid only

# ext <port>: external_addrs list for this host
ext() {
	local list="\"tcp+tls://$IP4:$1\""
	[ -n "$IP6" ] && list="$list, \"tcp+tls://[$IP6]:$1\""
	echo "[$list]"
}

# edit <section|-> <old line> <new line>: replace exactly one line. With a
# section name, only lines inside [network_config."<section>"...] count.
edit() {
	local section="$1" old="$2" new="$3" tmp
	tmp="$(mktemp)"
	awk -v sec="$section" -v old="$old" -v new="$new" '
		/^\[network_config\."/ { split($0, a, "\""); cur = a[2] }
		(sec == "-" || cur == sec) && $0 == old { print new; n++; next }
		{ print }
		END { if (n != 1) { printf "expected 1 match, found %d: %s\n", n, old > "/dev/stderr"; exit 3 } }
	' "$CONF" > "$tmp"
	mv "$tmp" "$CONF"
}

CONF="$(mktemp)"
trap 'rm -f "$CONF"' EXIT
cp "$SRC" "$CONF"

case "$BIN" in
darkirc)
	edit - 'active_profiles = ["tor"]' 'active_profiles = ["tcp+tls"]'
	edit - '#inbound_connections = 8' "inbound_connections = $INBOUND_SLOTS"
	edit - '#inbound = ["tcp+tls://0.0.0.0:9600", "tcp+tls://[::]:9600"]' \
		'inbound = ["tcp+tls://0.0.0.0:9600", "tcp+tls://[::]:9600"]'
	edit - '#external_addrs = ["tcp+tls://my.resolveable.address:9600"]' \
		"external_addrs = $(ext 9600)"
	;;
darkfid)
	[ "$NETWORK" = testnet ] || { echo "only NETWORK=testnet is supported for now" >&2; exit 2; }
	edit "$NETWORK" '#inbound_connections = 0' "inbound_connections = $INBOUND_SLOTS"
	edit "$NETWORK" '#inbound = ["tcp+tls://0.0.0.0:18340", "tcp+tls://[::]:18340"]' \
		'inbound = ["tcp+tls://0.0.0.0:18340", "tcp+tls://[::]:18340"]'
	edit "$NETWORK" '#external_addrs = ["tcp+tls://XXX.XXX.XXX.XXX:18340", "tcp+tls://[ipv6 address here]:18340"]' \
		"external_addrs = $(ext 18340)"
	;;
*) echo "unsupported daemon: $BIN" >&2; exit 2 ;;
esac

cat "$CONF"
