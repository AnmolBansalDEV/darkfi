Public darkirc nodes
====================

Scripts to run public darkirc nodes on VPSes. They install darkirc as a
systemd service that accepts inbound connections on port 9600.

## Servers

Any provider works if the server's own interface has a public IPv4 (no
NAT). List the servers in `hosts`:

```
[darkirc]
203.0.113.10
198.51.100.20
```

## Deploy

Build darkirc on a machine whose glibc is not newer than the servers',
then run the playbook from the repository root:

```
$ make darkirc
$ ansible-playbook -i contrib/deploy/hosts -u root contrib/deploy/darkirc.yml
```

Each node advertises its public IPv4 and IPv6 in `external_addrs`, using
`bin/darkirc/config/darkirc-clearnet.toml` as the config. The playbook
refuses private addresses, and opens port 9600 in ufw if it is installed.

To upgrade, build a new binary and run the playbook again. Nodes are
restarted two at a time, and it stops if a node fails to sync or is not
reachable on port 9600.
