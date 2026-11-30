# Euro-Office image

[Euro-Office](https://github.com/Euro-Office)'s Document Server with Twake Scribe,
published to Harbor as `euro-office`, for `linux/amd64` and `linux/arm64`.

| Tag | Published on |
|-----|--------------|
| `euro-office:latest` | each merge to `main` |
| `euro-office:<version>-scribe` | each `vX.Y.Z` tag of this repository |
| `euro-office:<label>` | a dispatch of *Publish Euro-Office image to Harbor* |

## What the image adds

The image starts from Euro-Office's community image,
`ghcr.io/euro-office/documentserver:v9.3.8`, pinned by digest in `build.sh`. The
Scribe overlay ([`../scribe/Dockerfile`](../scribe/Dockerfile)) adds two folders to
its plugin directory, `/var/www/euro-office/documentserver/sdkjs-plugins`:

- `twake-scribe/`: Twake Scribe, built from the Twake Drive commit pinned in
  `build.sh`;
- `v1/`: the plugin bootstrap files that Twake Scribe loads and that the
  Euro-Office image lacks, from Euro-Office's plugins repository, with their
  Apache-2.0 license and notices. See [`plugins/v1/README.md`](plugins/v1/README.md).

The editors are Euro-Office's, unchanged.

## Analytics

Euro-Office's editors still call `Common.component.Analytics.trackEvent`, but the
module they call is a stub whose functions do nothing. `check-analytics.sh` reads
every text file of an editors tree (`web-apps/apps`) and fails when:

- a known tracker appears (Google Analytics, Google Tag Manager, Matomo, PostHog…);
- a definition of `trackEvent` does something;
- a folder mentions `trackEvent` but none of its files defines it, so the check
  cannot tell what its calls do.

A definition counts whether its name is quoted or in brackets, and whether it is a
function, a method or an arrow function, async or not. Editors that never mention
`trackEvent` pass.

`build.sh` runs it on the editors of the base, for each platform, before it builds.
`check-analytics.test.sh` tests it on small trees, among them one with Euro-Office's
module and one with OnlyOffice's, which sends the events to Google Analytics.

## Build

Publishing goes through CI, which holds the Harbor credentials. Locally, to debug
the build:

```bash
IMAGE=euro-office:local PUSH=false euro-office/build.sh
```

`build.sh`:

1. exports the editors of the base for each platform, and checks them;
2. builds Twake Scribe and assembles the context of the overlay;
3. builds the image for the platform of the Docker host, loads it, and runs
   `smoke-test.sh` on it;
4. unless `PUSH=false`, builds every platform and pushes one multi-arch tag with
   [`../dist/push-multiarch.sh`](../dist/).

It builds with the `oo-builder` buildx builder, which it creates when missing
(`docker buildx rm oo-builder` removes it).

| var | default | purpose |
|-----|---------|---------|
| `IMAGE` | (required) | target `repo:tag` |
| `PUSH` | `true` | `false` checks, builds and tests the image without pushing it |
| `PLATFORMS` | `linux/amd64,linux/arm64` | platforms to check and push |
| `STARTUP_TIMEOUT` | `300` | seconds the smoke test waits for the healthcheck |

## Smoke test

`smoke-test.sh <image>` runs a container of the image without network, and checks
from inside it that the Document Server:

- answers `true` on `/healthcheck`;
- serves its editor API script, `/web-apps/apps/api/documents/api.js`;
- serves Twake Scribe from its plugin directory, and lists it in `/plugins.json`;
- serves the bootstrap files of `plugins/v1`, with their license and notices,
  unchanged.

It waits up to `STARTUP_TIMEOUT` seconds for the healthcheck, and stops and removes
the container at the end.

## Update

- **Euro-Office:** set `BASE_IMAGE` in `build.sh` to the new tag and its digest. The
  next build checks the new editors.
- **Twake Scribe:** set `TWAKE_DRIVE_COMMIT` in `build.sh`.
- **Bootstrap files:** see [`plugins/v1/README.md`](plugins/v1/README.md).
