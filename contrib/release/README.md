Release builds
==============

## One build

```
contrib/release/build.sh darkfid darkirc app-linux
contrib/release/build.sh all
```

Builds run in containers, so the host only needs podman or docker. Targets:
`darkfid darkirc lilith app-linux app-windows app-android`, plus `app-macos`,
which runs natively on a Mac. Output goes to `target/dist/`, each file with a
`.sha256` next to it. Set `RELEASE_VERSION=v0.5.0` to name a release; by
default the name comes from `git describe`.

## Nightly builds

`nightly.sh` is meant for cron on a build box. Each run fetches `master`, and
only if it moved since the last nightly, builds every target into
`~/darkfi-nightly/builds/nightly-<date>-<commit>/` with `SHA256SUMS` and a
`BUILD-INFO` file listing which targets built and which failed.
`~/darkfi-nightly/latest` always points at the newest one, and older nightlies
are pruned (`KEEP`, default 3).

Install it outside the repo, since it keeps its own clean clone:

```
cp contrib/release/nightly.sh /srv/darkfi-nightly/
crontab -e
# 0 3 * * *  /srv/darkfi-nightly/nightly.sh >> /srv/darkfi-nightly/nightly.log 2>&1
```

To serve the builds, set `PUBLISH` to a command that copies them, e.g.
`PUBLISH='rsync -a --delete "$1"/ web:/var/www/nightly/latest/'`. A failed
target doesn't stop the others; the run exits non-zero so cron reports it.
Only one run happens at a time.

The box needs podman or docker and plenty of disk: the builder images and the
build caches, which make later nightlies incremental, run to tens of GB. macOS builds need a Mac: run the same
script there with `TARGETS=app-macos`.

Nightlies are unsigned. Signing can be added as a step once keys exist.
