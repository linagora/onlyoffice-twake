# Multi-arch build & push

`push-multiarch.sh` builds an OnlyOffice image for `linux/amd64` + `linux/arm64`
and publishes it as one multi-arch tag. It builds the analytics-free overlay by
default, and doubles as the shared push engine for the [Scribe build](../scribe/).

## Why chunked uploads

`harbor.linagora.com` sits behind a proxy that times out (`504 Gateway Timeout`,
then `499`) on a single large blob upload. The base image has a ~1GB layer, and
pushing it in one request never finishes from a CI or otherwise slow network, so a
one-shot `buildx --push` (or plain `docker push`) fails partway through and retrying
just restarts the same doomed upload.

The script instead builds a multi-arch OCI layout and pushes it with
[`regctl`](https://github.com/regclient/regclient), configured to upload each blob
in small `PATCH` chunks (16MB by default). Every chunk is a short request well under
the proxy timeout, and regctl resumes from the last offset on failure. Because
regctl pushes the multi-arch index directly, there are no per-arch helper tags to
create or clean up.

`regctl.sh` runs `regctl` with these settings: it downloads `regctl` (a pinned static
binary) if it is not already on `PATH`, and reuses the `docker login` credentials of
the registry, so no extra setup is needed. `push-multiarch.sh` pushes its images
with it, and [`../elixiroffice/build.sh`](../elixiroffice/) copies ElixirOffice's
image into Harbor with it:

```bash
dist/regctl.sh harbor.example.com image copy <source> harbor.example.com/<repo:tag>
```

## Usage

```bash
docker login harbor.linagora.com

# analytics-free overlay (context = dist/, needs dist/apps from ../build-webapps.sh)
IMAGE=harbor.linagora.com/twake-workplace/onlyoffice-noanalytics:latest \
  dist/push-multiarch.sh
```

Environment:

| var | purpose |
|-----|---------|
| `IMAGE` | target `repo:tag` (required) |
| `CONTEXT` | build context dir (default `dist/`) |
| `BASE_IMAGE` | passed as `--build-arg BASE_IMAGE` when the Dockerfile takes one |
| `PLUGIN_DIR` | passed as `--build-arg PLUGIN_DIR` when set (the Scribe overlay's plugin directory) |
| `PLATFORMS` | platforms to build (default `linux/amd64,linux/arm64`) |
| `BLOB_CHUNK` | chunk size in bytes (default `16000000`), read by `regctl.sh` |

## arm64 emulation

Not needed for the analytics-free and Scribe overlays (COPY-only, arch-independent).
Only a Dockerfile with a per-arch `RUN` would need it:

```bash
docker run --privileged --rm tonistiigi/binfmt --install arm64
```

## Single-arch / local only

```bash
../build-webapps.sh
docker build -t onlyoffice-noanalytics:9.4.0-noanalytics .
docker run -d -p 80:80 onlyoffice-noanalytics:9.4.0-noanalytics   # http://localhost/
```
