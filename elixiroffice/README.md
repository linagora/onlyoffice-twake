# ElixirOffice image

[ElixirOffice](https://github.com/leag1234/elixiroffice)'s Document Server with
Twake Scribe and the origin check, published to Harbor as `elixiroffice`.

**`linux/amd64` only.** ElixirOffice publishes its image for `linux/amd64` alone,
so this image has no `linux/arm64` variant: it runs on amd64 nodes only.

| Tag | Published on |
|-----|--------------|
| `elixiroffice:latest` | each merge to `main` |
| `elixiroffice:<version>-scribe` | each `vX.Y.Z` tag of this repository |
| `elixiroffice:<label>` | a dispatch of *Publish ElixirOffice image to Harbor* |

## The base, copied into Harbor

The image starts from ElixirOffice's image on its author's registry,
`ghcr.io/leag1234/elixiroffice-server:v0.9.6`, pinned by digest in `build.sh`.
A publish first copies that image, as it is, into the Harbor project of the
published image, as `elixiroffice-server:v0.9.6`, then builds from the copy at the
same digest. A pull request builds from the author's registry at that digest, and
copies nothing.

## What the image adds

- **Twake Scribe**, built from the Twake Drive commit pinned in `build.sh`, in
  ElixirOffice's plugin directory, `/var/www/elixiroffice/documentserver/sdkjs-plugins`,
  through the Scribe overlay ([`../scribe/Dockerfile`](../scribe/Dockerfile)). The
  directory keeps the files that ElixirOffice ships there: its `README.md`, and the
  plugin bootstrap files of `v1/` that Twake Scribe loads.
- **The origin check**, in the editor API script
  (`web-apps/apps/api/documents/api.js`). ElixirOffice's script adds a message
  listener to the page that loads it, such as Drive's: the editor's frame sends it
  requests for the browser's status, for full screen and for the install prompt.
  [`api-origin-check.patch`](api-origin-check.patch) makes the page handle them
  only from the frame of an editor that the script opened, at the origin it
  opened it on. The Document Server writes `api.js` again from `api.js.tpl` at
  each start, so the patch applies to both.

Apart from their API script, the editors are ElixirOffice's, unchanged.

## Origin check

`check-origin.sh` reads an editor API script on its standard input and runs it in
a fake page (`check-origin.js`, in a container of Node's image, without network).
It opens an editor with
`DocsAPI.DocEditor`, as Drive does, then sends each request:

- from the editor's frame, at the editor's origin: each must be handled;
- from another site's frame: each must be ignored;
- from the editor's frame at another origin, and from another frame at the
  editor's origin: the status request must be ignored.

`build.sh` runs it on the base's `api.js`, where it must fail, and only because the
script handles requests that it should ignore. It then runs it on `api.js` and
`api.js.tpl` with the patch, where it must pass. The smoke test runs it on the
script that the container serves.

## Analytics

ElixirOffice's editors call `Common.component.Analytics.trackEvent`, as
Euro-Office's do, and each definition of `trackEvent` that they hold is empty.
`build.sh` runs
[`../euro-office/check-analytics.sh`](../euro-office/README.md#analytics) on the
editors of the built image, editor API script included, and fails when they can
still send analytics. On v0.9.6, it finds no known tracker, and 18 definitions of
`trackEvent`, all empty, in the 14 folders that mention it.

## Build

Publishing goes through CI, which holds the Harbor credentials. Locally, to debug
the build:

```bash
IMAGE=elixiroffice:local PUSH=false elixiroffice/build.sh
```

`build.sh`:

1. unless `PUSH=false`, copies ElixirOffice's image into the registry and project
   of `IMAGE`, with [`../dist/regctl.sh`](../dist/) for the chunked uploads that
   Harbor's proxy requires;
2. takes `api.js` and `api.js.tpl` from the base, applies the patch to both, and
   runs the origin check;
3. builds Twake Scribe and assembles the context of the Scribe overlay, with one
   more `COPY` at the end of its Dockerfile, for the patched script and its
   template;
4. builds the image, loads it, checks its editors for analytics, and runs
   `smoke-test.sh` on it;
5. unless `PUSH=false`, pushes it for `linux/amd64` with
   [`../dist/push-multiarch.sh`](../dist/).

It builds with the `oo-builder` buildx builder, which it creates when missing
(`docker buildx rm oo-builder` removes it). The overlay only copies files, so the
image builds on any host without emulation.

| var | default | purpose |
|-----|---------|---------|
| `IMAGE` | (required) | target `repo:tag`; to push, `<registry>/<project>/<name>:<tag>` |
| `PUSH` | `true` | `false` checks, builds and tests the image without copying the base or pushing |
| `STARTUP_TIMEOUT` | `300` | seconds the smoke test waits for the healthcheck |

## Smoke test

`smoke-test.sh <image>` runs a container of the image without network, with the
256 MB of shared memory that ElixirOffice is deployed with, and checks from inside
it that the Document Server:

- answers `true` on `/healthcheck`;
- serves its editor API script, `/web-apps/apps/api/documents/api.js`;
- serves Twake Scribe from its plugin directory, and lists it in `/plugins.json`;
- still serves ElixirOffice's own plugin files: `README.md`, `v1/plugins.js`,
  `v1/plugins-ui.js` and `v1/plugins.css`;
- serves an editor API script that passes the origin check.

It fetches each file as a browser does, compressed when the server can. It waits
up to `STARTUP_TIMEOUT` seconds for the healthcheck, and stops and removes the
container at the end. On a host that is not amd64, Docker emulates the container,
which starts more slowly.

## Update

- **ElixirOffice:** set `UPSTREAM` and `UPSTREAM_DIGEST` in `build.sh` to the new
  tag and its digest. The next publish copies it into Harbor. If the patch no
  longer applies, make it again on the new `api.js`. If the new `api.js` already
  ignores other origins, `build.sh` stops and says so: the patch may then be
  dropped. Then update the version where this README and the repository's README
  give it, and the counts of [Analytics](#analytics) from the output of the
  analytics check.
- **Twake Scribe:** set `TWAKE_DRIVE_COMMIT` in `build.sh`.
