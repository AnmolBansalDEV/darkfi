Public darkirc nodes
====================

Scripts to run public darkirc nodes on VPSes. They create the servers
on a provider, then install darkirc as a systemd service that accepts
inbound connections on port 9600.

## Create servers

`vultr/` creates one Debian 13 server per region. Other
providers work too if the server's own interface has a public IPv4 (no
NAT): skip this step and list your servers in `hosts`.

```
$ cd contrib/deploy/vultr
$ export VULTR_API_KEY=...
$ terraform init
$ terraform apply -var 'regions=["ams","sgp"]' -var "ssh_public_key=$(cat ~/.ssh/id_ed25519.pub)"
```

Then write the addresses to an inventory:

```
$ (echo '[darkirc]'; terraform output -json hosts | jq -r '.[]') > ../hosts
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
