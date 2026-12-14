# systemd service files

Copy a unit to `/etc/systemd/system/` and enable it:

```
# cp darkirc.service /etc/systemd/system/
# systemctl enable --now darkirc
```

The unit runs as the `darkirc` user, so the config is read from
`~darkirc/.config/darkfi/darkirc_config.toml`.
