# OnlyOffice DocumentServer images for Twake

Custom multi-arch builds of **OnlyOffice DocumentServer 9.4.0** (build `9.4.0-129`),
published to Harbor under the `twake-workplace` project. Two independent overlays on
the official `onlyoffice/documentserver` image, composed into the shipped images:

- **analytics-free**: Google Analytics tracking removed from the editors.
- **Scribe**: the Twake Scribe plugin of Twake Drive.

It also publishes a **Euro-Office** image: Euro-Office's Document Server with the
Scribe overlay. See [`euro-office/README.md`](euro-office/README.md). And an
**ElixirOffice** image: ElixirOffice's Document Server with Twake Scribe and the
origin check, for `linux/amd64` only. See
[`elixiroffice/README.md`](elixiroffice/README.md).

| Image (tag) | Base | Analytics | Scribe |
|-------------|------|-----------|--------|
| `onlyoffice-noanalytics:9.4.0-noanalytics` | official 9.4.0 | removed | no |
| `onlyoffice:9.4.0-noanalytics-scribe-<build>` | analytics-free | removed | yes |
| `euro-office:<version>-scribe` | Euro-Office 9.3.8 | inert stub, checked | yes |
| `elixiroffice:<version>-scribe` | ElixirOffice 0.9.6 | inert stub, checked | yes |
| `onlyoffice:9.4.0.1-scribe-<build>` | official 9.4.0.1 | stock | yes |

Every image is `linux/amd64` + `linux/arm64`, except ElixirOffice's: **`linux/amd64`
only**, as ElixirOffice publishes no other platform. The `9.4.0` and `9.4.0.1`
tags are the same OnlyOffice build (`9.4.0-129`).

## How it works

The official image installs a prebuilt `.deb` with the editors deployed under
`/var/www/onlyoffice/documentserver/`. Rather than a multi-hour source build, each
customization is a thin **overlay** layered onto that image:

- **analytics-free** (`dist/`): the 5 main desktop editors
  (`document/spreadsheet/presentation/pdf/visio`) rebuilt from `web-apps` `9.4.0`
  (base commit `1993a6d8`) with `analytics-removal.patch` applied (upstream commit
  [`48dcc5c`](https://github.com/ONLYOFFICE/web-apps/commit/48dcc5c22c8463a39c5368fcb3c55da793a915a9),
  "removed Analytic module sources"), replacing the stock `apps/`. That commit
  landed three days after the 9.4.0 release, so it is not in the stock image. The
  overlay is pure JS/HTML, so it is architecture-independent (clean multi-arch, no
  emulation).
- **Scribe** (`scribe/`): the Twake Scribe plugin of Twake Drive
  (`sdkjs-plugins/twake-scribe`), layered onto either the analytics-free image or
  stock 9.4.0.1. The plugin runs on the stock editor API: no sdkjs is replaced.

The **Euro-Office** image (`euro-office/`) layers the same Scribe overlay onto
Euro-Office's community image, in Euro-Office's plugin directory, with the plugin
bootstrap files that image lacks, and removes the accent band that Euro-Office's
main editors draw at the top of their page. Its build fails when the editors it serves
can still send analytics.

The **ElixirOffice** image (`elixiroffice/`) starts from ElixirOffice's image,
copied from its author's registry into Harbor. It layers the same Scribe overlay
onto it, in ElixirOffice's plugin directory, and adds the origin check to its
editor API script: the page that loads the script handles the requests of the
editor's own frame only. Its build fails when the editors it serves can still
send analytics, or when its editor API script fails the origin check.

### Analytics scope

The 5 main desktop editors, where the GA module (`UA-12442749-13`) and
`trackEvent()` calls actually ran, are fully cleaned (0 occurrences in the served
bundles). The mobile and embed editors keep stock 9.4.0 behaviour; their analytics
path was already inert (the embed `Common.Analytics` object is never defined).

## Publishing

CI holds the Harbor credentials and pushes every image. A release tag publishes the
analytics-free base, the Scribe overlay on top of it, the Euro-Office image and the
ElixirOffice image:

```bash
git tag v1.0.6 && git push origin v1.0.6   # -> onlyoffice-noanalytics:1.0.6
                                           # -> onlyoffice:1.0.6-scribe
                                           # -> euro-office:1.0.6-scribe
                                           # -> elixiroffice:1.0.6-scribe
```

Merging to `main` republishes `onlyoffice-noanalytics:latest`, `onlyoffice:latest`,
`euro-office:latest` and `elixiroffice:latest`. The Scribe overlay, the Euro-Office
image and the ElixirOffice image can also be rebuilt on their own from the Actions
tab.

Each publish of the ElixirOffice image first copies its base, ElixirOffice's image,
into the same Harbor project, as `elixiroffice-server:<ElixirOffice's tag>`
([`elixiroffice/README.md`](elixiroffice/README.md#the-base-copied-into-harbor)).

## Building locally

To debug a build. These produce local images; publishing goes through CI.

```bash
./build-webapps.sh                       # rebuild GA-free editor bundles -> dist/apps/

IMAGE=onlyoffice:local-scribe \
BASE_IMAGE=onlyoffice/documentserver:9.4.0.1 \
  scribe/build-scribe.sh
```

See **[`scribe/README.md`](scribe/README.md)** for both variants and options, and
**[`dist/README.md`](dist/README.md)** for the multi-arch push engine, including how
it survives Harbor resetting large blob uploads (build per arch, push with
retry-until-converge, then stitch into one manifest). For a full from-scratch
runbook of the analytics-free + Scribe variant, see
**[`docs/build-noanalytics-scribe.md`](docs/build-noanalytics-scribe.md)**.

### Local single-arch

```bash
./build-webapps.sh
docker build -t onlyoffice-noanalytics:9.4.0-noanalytics dist/
docker run -d -p 80:80 onlyoffice-noanalytics:9.4.0-noanalytics   # http://localhost/
```

## Continuous integration

GitHub Actions build the images and publish them to Harbor.

| Trigger | Result |
|---------|--------|
| Pull request | Builds the analytics-free image; checks, builds and smoke-tests the Euro-Office and ElixirOffice images. Pushes nothing. |
| Push to `main` | Publishes `onlyoffice-noanalytics:latest`, then `onlyoffice:latest` on it, `euro-office:latest` and `elixiroffice:latest`. |
| Push a `vX.Y.Z` tag | Publishes `onlyoffice-noanalytics:<version>`, `onlyoffice:<version>-scribe`, `euro-office:<version>-scribe` and `elixiroffice:<version>-scribe`, then creates a GitHub release. |

Set four repository secrets before the first publish: `HARBOR_REGISTRY`,
`HARBOR_USER`, `HARBOR_PASSWORD`, `HARBOR_PROJECT`. The images are pushed to
`$HARBOR_REGISTRY/$HARBOR_PROJECT/`.

### Releasing a new version

The image tags are the git tag with the leading `v` stripped, so `v1.0.6` publishes
`.../onlyoffice-noanalytics:1.0.6`, `.../onlyoffice:1.0.6-scribe`,
`.../euro-office:1.0.6-scribe` and `.../elixiroffice:1.0.6-scribe`.

```bash
git checkout main && git pull
git tag v1.0.6
git push origin v1.0.6
```

The tag must match `v[0-9]+.[0-9]+.[0-9]+*`; pushing it builds the images,
pushes the versioned tags to Harbor, and opens a GitHub release with generated notes.

## Verification

Checked on served builds:

- `healthcheck` returns `true`; the Document Editor boots in a browser with no
  console errors.
- Analytics-free editors: `trackEvent` / `component.Analytics` / `UA-12442749` = **0**
  in all 5 served `code.js` bundles (stock base had doc=8, sheet=33, slide=35, pdf=25).
- Scribe images: the plugin is served, and the editor analytics match the base (0 on the analytics-free base,
  stock on 9.4.0.1).

## Repo layout

| Path | Purpose |
|------|---------|
| `analytics-removal.patch` | GA removal, applies onto web-apps `9.4.0` base `1993a6d8` |
| `build-webapps.sh` | Clone + patch + grunt build -> `dist/apps/` |
| `dist/` | Analytics-free overlay (`Dockerfile`) + multi-arch push engine (`push-multiarch.sh`, `regctl.sh`); see `dist/README.md` |
| `scribe/` | Scribe overlay (`Dockerfile`, `build-plugin.sh`, `build-scribe.sh`); see `scribe/README.md` |
| `euro-office/` | Euro-Office image (`build.sh`, analytics check, removal of the accent band and its check, smoke test, plugin bootstrap files); see `euro-office/README.md` |
| `elixiroffice/` | ElixirOffice image, amd64 only (`build.sh`, origin check patch and check, smoke test); see `elixiroffice/README.md` |
| `.github/workflows/` | CI: build on PR, publish `latest` on `main`, publish a version on a `v*` tag |

`web-apps/`, `dist/apps/`, and `node_modules/` are generated and git-ignored.
