# systemd service files

`darkirc.service` runs `/usr/local/bin/darkirc` as the `darkirc` user,
which reads its config from
`/var/lib/darkirc/.config/darkfi/darkirc_config.toml`. Build darkirc,
edit a config such as `bin/darkirc/config/darkirc-clearnet.toml` (see
the [public node guide](../../../doc/src/misc/nodes/public-guide.md)),
then run from the repository root:

```
# useradd --system --create-home --home-dir /var/lib/darkirc --shell /usr/sbin/nologin darkirc
# install -d -o darkirc -g darkirc -m 700 /var/lib/darkirc/.config /var/lib/darkirc/.config/darkfi
# install -o darkirc -g darkirc -m 600 bin/darkirc/config/darkirc-clearnet.toml /var/lib/darkirc/.config/darkfi/darkirc_config.toml
# install -m 755 darkirc /usr/local/bin/
# cp contrib/init/systemd/darkirc.service /etc/systemd/system/
# systemctl enable --now darkirc
```
