# Euro-Office image

[Euro-Office](https://github.com/Euro-Office)'s Document Server with Twake Scribe and
without the accent band of its main editors, published to Harbor as `euro-office`,
for `linux/amd64` and `linux/arm64`.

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

Apart from the stylesheets of the [accent band](#accent-band), the editors are
Euro-Office's, unchanged.

## Accent band

Euro-Office 9.3.8's main editors (document, spreadsheet, presentation, PDF and
Visio) draw a band of 6 px, of the color of the document type, at the top of their
page, and move the editor down by as much. Their stylesheet, `main/app.css`, does it
with the rules `:root body[data-editor-type] #viewport::before` and
`:root body[data-editor-type] #viewport`, for the `data-editor-type` that their page,
`main/index.html`, sets. In Twake Drive, the band shows under Drive's bar. No setting
of the editors removes it.

`build.sh` appends [`no-accent-band.css`](no-accent-band.css) to these five
stylesheets: rules of the same selectors, after Euro-Office's, so that they win. It
takes them from the first platform, for every platform. The smoke test checks that
the image serves them with `no-accent-band.css` at their end, and reads that end only.

`build.sh` first runs `check-accent-band.sh` on the stylesheets of the base, from
every platform. It fails when:

- `no-accent-band.css` has no line that opens a rule: a selector, ending with `{`;
- the stylesheet of a main editor lacks one of these lines;
- it is missing on a platform, or differs between platforms.

`check-accent-band.test.sh` tests it on small trees. The check reads the selectors,
not how Euro-Office draws the band: a band drawn by other rules goes through, and so
does a sixth main editor, as `build.sh`, `check-accent-band.sh` and `smoke-test.sh`
each list the five.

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
2. appends `no-accent-band.css` to the stylesheets of the main editors;
3. builds Twake Scribe and assembles the context of the overlay, with one more
   `COPY` at the end of its Dockerfile, for these stylesheets;
4. builds the image for the platform of the Docker host, loads it, and runs
   `smoke-test.sh` on it;
5. unless `PUSH=false`, builds every platform and pushes one multi-arch tag with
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
  unchanged;
- serves the stylesheet of each main editor with `no-accent-band.css` at its end,
  through the redirect of `/web-apps/apps/` to its path with the Document Server's
  version, as a browser follows it.

It waits up to `STARTUP_TIMEOUT` seconds for the healthcheck, and stops and removes
the container at the end.

## Update

- **Euro-Office:** set `BASE_IMAGE` in `build.sh` to the new tag and its digest. The
  next build checks the new editors. When `check-accent-band.sh` fails because their
  stylesheets lost the rules of the band, see whether the band is gone: if it is,
  drop `no-accent-band.css`, `check-accent-band.sh` and its test, and their steps in
  `build.sh`, `smoke-test.sh` and the PR workflow.
- **Twake Scribe:** set `TWAKE_DRIVE_COMMIT` in `build.sh`.
- **Bootstrap files:** see [`plugins/v1/README.md`](plugins/v1/README.md).
