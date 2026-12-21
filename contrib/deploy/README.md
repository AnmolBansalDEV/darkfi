Public darkirc nodes
====================

Scripts to run public darkirc nodes on VPSes, as described in the
[public node guide](../../doc/src/misc/nodes/public-guide.md). They
create the servers on a provider, then install darkirc as a systemd
service that accepts inbound connections on port 9600.

You need `terraform` (or `tofu`) and `ansible-core`. The servers must run
Debian or Ubuntu, accept SSH as root, and have a public IPv4 on their own
interface (no NAT).

## Create servers

`vultr/` creates one Debian 13 server per region and writes their
addresses to an inventory:

```
% cd contrib/deploy/vultr
% export VULTR_API_KEY=...
% terraform init
% terraform apply -var 'regions=["ams","sgp"]' -var "ssh_public_key=$(cat ~/.ssh/id_ed25519.pub)"
% (echo '[darkirc]'; terraform output -raw hosts) > ../hosts
```

The Terraform state holds the servers' root passwords and console URLs,
so keep it private. Run `terraform destroy` with the same variables to
remove the servers, and `ssh-keygen -R` on their addresses, since a new
server can reuse one.

On other providers, list your servers in `contrib/deploy/hosts`:

```
[darkirc]
203.0.113.10
203.0.113.11
```

## Deploy

Build darkirc on Linux x86_64 with a glibc no newer than the servers',
then run the playbook from the repository root:

```
% make darkirc
% ansible-playbook -i contrib/deploy/hosts -u root --ssh-common-args='-o StrictHostKeyChecking=accept-new' contrib/deploy/darkirc.yml
```

Each node advertises its public IPv4, and its IPv6 if it has one, in
`external_addrs`, using `bin/darkirc/config/darkirc-clearnet.toml` as the
config. The playbook refuses private IPv4 addresses, and opens port 9600
in ufw if it is installed. Test the advertised addresses from another
network as described in
[Test an endpoint](../../doc/src/misc/network-troubleshooting.md#test-an-endpoint).

To also run a Tor onion service on each node, as in the
[Tor guide](../../doc/src/misc/nodes/tor-guide.md#static-onion-service),
add `darkirc_tor=true` to the inventory:

```
[darkirc:vars]
darkirc_tor=true
```

Nodes then advertise `tor://<onion>:9600` too, and accept connections
over Tor. They don't connect out over Tor, since enabling darkirc's tor
profile raises the timeout of every sync request from 15 to 65 seconds.
Back up `/var/lib/tor/darkfi_darkirc` to keep a node's onion address
when its server is rebuilt.

To upgrade, build a new binary and run the playbook again. Nodes are
restarted two at a time, and it stops if a node has not synced within
30 minutes or is not reachable on IPv4 port 9600. Run it again to keep
waiting for a slow sync.

New nodes have no users yet, so they can be deployed all at once with
`-e darkirc_serial=100`. For a slow sync, raise the limit with
`-e darkirc_sync_timeout=3600`.
