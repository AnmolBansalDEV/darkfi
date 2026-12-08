Public node deployment
======================

Sets up public darkirc and darkfid nodes on a list of VPSes over SSH. The
network needs more public nodes: app users are clients, and they fill the
inbound slots of the few public nodes there are.

## What you need

- A Linux machine to run the deploy from, with bash 4+, ssh, tar,
  `sha256sum` and `timeout` (coreutils).
- VPSes with a public IPv4 address, x86_64, running a common Linux distro
  (apt, dnf or apk). Any provider works; spread them across providers and
  regions.
- SSH key access to each one, as root or as a user with passwordless sudo.
  For a VPS that only came with a password, run `ssh-copy-id user@ip` once.
- Release tarballs from `contrib/release/build.sh darkirc darkfid`, in
  `target/dist` (or point `-d` at another directory).

## Deploy

List the hosts, one per line (see `hosts.example`):

```
203.0.113.10   root     darkirc
198.51.100.20  root     darkirc,darkfid
192.0.2.30     debian   darkirc   2222
```

Then:

```
contrib/deploy/deploy.sh hosts
```

For each host it prints whether each node is running, how many peers it has,
and whether its p2p port is reachable from outside. Full logs are in
`target/deploy-logs/<ip>.log`.

To upgrade, build new tarballs and run the same command. Hosts are done three
at a time (`-j` changes this), so the network never loses all of them at once.
Node data lives in a docker volume and survives upgrades.

## What it does on each host

1. Installs docker from the distro's packages, if it is missing.
2. Builds a small image (`node.Dockerfile`: debian slim plus the binary) and
   runs the node in it with `--restart unless-stopped` and host networking.
   No systemd unit; docker restarts the node.
3. Writes a public-node config, made by `render-config.sh` from the default
   config shipped in the tarball:
   - `tcp+tls` inbound on IPv4 and IPv6 (darkirc 9600, darkfid 18340),
   - `external_addrs` set to the host's IPv4, plus its global IPv6 if any,
   - `inbound_connections = 64`,
   - RPC stays on 127.0.0.1.
4. If ufw or firewalld is already active, opens the p2p port. It never turns a
   firewall on, to avoid locking you out of SSH.

Provider firewalls (security groups) are not touched. If the report says a
node is not reachable, open the port in the provider's panel.

## Limits

- darkfid runs testnet only for now.
- x86_64 hosts only, since the release builds are x86_64.
- Buying the VPSes is manual: privacy-friendly providers don't offer a bulk
  API. The kit only needs an IP and SSH, so it works with any of them.
- deploy.sh refuses private and reserved IPv4 addresses, because a public node
  advertises its address to the whole network. `ALLOW_PRIVATE=1` overrides
  this for local tests only.
