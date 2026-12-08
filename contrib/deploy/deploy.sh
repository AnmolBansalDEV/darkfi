#!/usr/bin/env bash
# Deploy public DarkFi nodes to a list of VPSes over SSH.
#
# Usage: contrib/deploy/deploy.sh [-d dist_dir] [-j parallel] <hosts_file>
#
#   hosts_file  one VPS per line: <ip> <ssh_user> <daemons> [ssh_port]
#               e.g. "203.0.113.5 root darkirc,darkfid". See hosts.example.
#   -d          where the release tarballs are (default: target/dist, the
#               output of contrib/release/build.sh)
#   -j          how many hosts to deploy at once (default: 3). Rerunning the
#               script upgrades nodes this many at a time.
#
# Needs SSH key access to each host, as root or as a user with passwordless
# sudo. Extra ssh options can go in SSH_OPTS, e.g. SSH_OPTS="-i ~/.ssh/vps".
# Logs go to target/deploy-logs/<ip>.log.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HERE="$ROOT/contrib/deploy"
DIST="$ROOT/target/dist"
JOBS=3

while getopts "d:j:" opt; do
	case "$opt" in
	d) DIST="$OPTARG" ;;
	j) JOBS="$OPTARG" ;;
	*) sed -n '2,16p' "$0"; exit 1 ;;
	esac
done
shift $((OPTIND - 1))
HOSTS="${1:?usage: deploy.sh [-d dist_dir] [-j parallel] <hosts_file>}"

LOGS="$ROOT/target/deploy-logs"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$LOGS"

port_of() {
	case "$1" in
	darkirc) echo 9600 ;;
	darkfid) echo 18340 ;;
	*) echo "unsupported daemon: $1" >&2; return 1 ;;
	esac
}

# Unpack the newest release tarball of each daemon once, up front.
unpack() {
	local bin="$1" tarball
	[ -d "$WORK/$bin" ] && return
	tarball="$(ls -t "$DIST"/"$bin"-*-linux-x86_64.tar.gz 2>/dev/null | head -1)"
	[ -n "$tarball" ] || { echo "no $bin tarball in $DIST; run contrib/release/build.sh $bin" >&2; return 1; }
	(cd "$DIST" && sha256sum -c --quiet "$(basename "$tarball").sha256")
	mkdir -p "$WORK/$bin"
	tar -xzf "$tarball" -C "$WORK/$bin" --strip-components=1
	basename "$tarball" .tar.gz | sed "s/^$bin-//; s/-linux-x86_64$//" > "$WORK/$bin/VERSION"
	echo "using $(basename "$tarball")"
}

# A public node advertises its IP to the whole network, so refuse addresses
# nobody else can reach. ALLOW_PRIVATE=1 overrides this for local tests.
is_private_ipv4() {
	[[ "$1" =~ ^(10\.|127\.|0\.|169\.254\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.) ]]
}

# deploy_host <ip> <user> <daemons> <port>
deploy_host() {
	local ip="$1" user="$2" daemons="$3" sshport="$4"
	local ssh=(ssh -p "$sshport" -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=15)
	# shellcheck disable=SC2206 # SSH_OPTS is meant to split into words
	ssh+=(${SSH_OPTS:-} "$user@$ip")
	local sudo=""; [ "$user" = root ] || sudo="sudo -n"
	local stage="$WORK/hosts/$ip" upload="/tmp/darkfi-deploy" bins=()

	if ! [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
		echo "[$ip] not an IPv4 address; put the VPS's public IPv4 in the hosts file" >&2; return 1
	fi
	if is_private_ipv4 "$ip" && [ "${ALLOW_PRIVATE:-0}" != 1 ]; then
		echo "[$ip] private or reserved address; a public node must advertise a reachable IP" >&2; return 1
	fi

	mkdir -p "$stage"
	cp "$HERE/node.Dockerfile" "$HERE/remote.sh" "$stage/"

	# The host's global IPv6, if it has one, goes into external_addrs too.
	local ip6
	# Skips unique-local fc00::/7, which Linux also labels "scope global".
	ip6="$("${ssh[@]}" "ip -6 addr show scope global 2>/dev/null | awk '/inet6/ && \$2 !~ /^f[cd]/ {sub(\"/.*\", \"\", \$2); print \$2; exit}'" || true)"

	for bin in ${daemons//,/ }; do
		mkdir -p "$stage/$bin"
		cp "$WORK/$bin/$bin" "$WORK/$bin/VERSION" "$stage/$bin/"
		"$HERE/render-config.sh" "$bin" "$WORK/$bin/${bin}_config.toml" "$ip" "$ip6" > "$stage/$bin/config.toml"
		bins+=("$bin")
	done

	# Upload with tar over ssh (no scp/rsync needed on the host), then run.
	tar -C "$stage" -czf - . | "${ssh[@]}" "rm -rf $upload && mkdir -p $upload && tar -xzf - -C $upload"
	"${ssh[@]}" "$sudo sh -c 'mkdir -p /opt/darkfi-deploy && cp -r $upload/. /opt/darkfi-deploy/ && rm -rf $upload && sh /opt/darkfi-deploy/remote.sh /opt/darkfi-deploy ${bins[*]}'"

	# Is each node reachable from out here, not just listening there?
	for bin in "${bins[@]}"; do
		local port; port="$(port_of "$bin")"
		if timeout 10 bash -c "</dev/tcp/$ip/$port" 2>/dev/null; then
			echo "[$ip] $bin: reachable from outside on $port"
		else
			echo "[$ip] $bin: NOT reachable on $port (provider firewall or security group?)"
		fi
	done
}

# Read hosts, skipping blanks and comments.
mapfile -t LINES < <(grep -vE '^\s*(#|$)' "$HOSTS")
[ "${#LINES[@]}" -gt 0 ] || { echo "no hosts in $HOSTS" >&2; exit 1; }

for line in "${LINES[@]}"; do
	read -r _ _ daemons _ <<< "$line"
	for bin in ${daemons//,/ }; do port_of "$bin" >/dev/null && unpack "$bin"; done
done

ok=() failed=()
run_batch() {
	local pids=() ips=() i
	for line in "$@"; do
		read -r ip user daemons sshport <<< "$line"
		deploy_host "$ip" "$user" "$daemons" "${sshport:-22}" > "$LOGS/$ip.log" 2>&1 &
		pids+=("$!"); ips+=("$ip")
	done
	for i in "${!pids[@]}"; do
		if wait "${pids[$i]}"; then ok+=("${ips[$i]}"); else failed+=("${ips[$i]}"); fi
		grep -E '^\[' "$LOGS/${ips[$i]}.log" || true
	done
}

for ((i = 0; i < ${#LINES[@]}; i += JOBS)); do
	run_batch "${LINES[@]:i:JOBS}"
done

echo
echo "deployed: ${#ok[@]}  failed: ${#failed[@]}${failed:+ (${failed[*]}; see $LOGS)}"
[ "${#failed[@]}" -eq 0 ]
