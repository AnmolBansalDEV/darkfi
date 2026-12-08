#!/bin/sh
# Runs on one VPS (as root, via deploy.sh). Expects the upload directory to
# hold node.Dockerfile and, per daemon, <bin>/<bin> (binary), <bin>/config.toml
# and <bin>/VERSION.
#
# Usage: remote.sh <upload_dir> <bin>...
set -eu

DIR="$1"
shift

log() { echo "[$(hostname)] $*"; }

port_of() {
	case "$1" in
	darkirc) echo 9600 ;;
	darkfid) echo 18340 ;;
	esac
}

# Docker from the distro's own packages, not a curl | sh installer.
ensure_docker() {
	command -v docker >/dev/null 2>&1 && return
	log "installing docker"
	if command -v apt-get >/dev/null 2>&1; then
		DEBIAN_FRONTEND=noninteractive apt-get update -q
		DEBIAN_FRONTEND=noninteractive apt-get install -y -q docker.io
	elif command -v dnf >/dev/null 2>&1; then
		dnf install -y -q moby-engine || dnf install -y -q docker
	elif command -v apk >/dev/null 2>&1; then
		apk add -q docker
	else
		log "no supported package manager; install docker by hand"; exit 1
	fi
	# Start the docker daemon with whatever init the host has.
	if command -v systemctl >/dev/null 2>&1; then systemctl enable --now docker
	elif command -v rc-update >/dev/null 2>&1; then rc-update add docker default; service docker start
	else service docker start
	fi
}

# Open the p2p port only if a host firewall is already active. Never turn a
# firewall on remotely: that is how you lock yourself out of SSH.
open_port() {
	if command -v ufw >/dev/null 2>&1 && ufw status | grep -q "Status: active"; then
		ufw allow "$1/tcp" >/dev/null
		log "ufw: allowed $1/tcp"
	elif command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state >/dev/null 2>&1; then
		firewall-cmd -q --permanent --add-port="$1/tcp" && firewall-cmd -q --reload
		log "firewalld: allowed $1/tcp"
	fi
}

[ "$(uname -m)" = x86_64 ] || { log "only x86_64 hosts are supported for now"; exit 1; }
ensure_docker

for BIN in "$@"; do
	PORT="$(port_of "$BIN")"
	IMAGE="darkfi-$BIN:$(cat "$DIR/$BIN/VERSION")"
	log "$BIN: building $IMAGE"
	docker build -q -t "$IMAGE" --build-arg BIN="$BIN" -f "$DIR/node.Dockerfile" "$DIR/$BIN" >/dev/null

	# Host networking: no NAT between the node and the internet, and IPv6
	# works without extra docker setup. RPC stays on 127.0.0.1 per config.
	docker rm -f "darkfi-$BIN" >/dev/null 2>&1 || true
	docker run -d --name "darkfi-$BIN" --restart unless-stopped --network host \
		-v "darkfi-$BIN-data:/home/darkfi/.local/share/darkfi" \
		-v "$DIR/$BIN/config.toml:/etc/darkfi/config.toml:ro" \
		"$IMAGE" >/dev/null
	open_port "$PORT"

	# Remove older versions of this node's image, and nothing else.
	docker images "darkfi-$BIN" --format '{{.Repository}}:{{.Tag}}' \
		| grep -vxF "$IMAGE" | xargs -r docker rmi >/dev/null 2>&1 || true
done

# Let the nodes start and dial out, then report.
sleep 20
for BIN in "$@"; do
	PORT="$(port_of "$BIN")"
	state="$(docker inspect -f '{{.State.Status}} (restarts: {{.RestartCount}})' "darkfi-$BIN")"
	inbound=n/a outbound=n/a
	if command -v ss >/dev/null 2>&1; then
		inbound="$(ss -Htn state established "( sport = :$PORT )" | wc -l)"
		outbound="$(ss -Htn state established "( dport = :$PORT )" | wc -l)"
	fi
	log "$BIN: $state, listening on $PORT, peers in/out: $inbound/$outbound"
done

# Untagged leftovers of this kit's own images (rebuilds of the same tag).
docker image prune -f --filter label=org.darkfi.deploy=node >/dev/null
