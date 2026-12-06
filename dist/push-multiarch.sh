#!/usr/bin/env bash
# Build a multi-arch (amd64 + arm64) OnlyOffice image and push it to a registry
# using regctl chunked blob uploads.
#
# By default it builds the analytics-free overlay (dist/Dockerfile + dist/apps/).
# It is also the shared build/push engine for the Scribe overlay — set CONTEXT
# and BASE_IMAGE to point it at another context (see
# ../scribe/build-scribe.sh).
#
# Why regctl chunked instead of `buildx --push` / `docker push`: harbor.linagora.com
# sits behind a proxy that times out (504) on a single large blob upload, so pushing
# the ~1GB base layer in one request never completes from a CI or slow network.
# regctl uploads each blob in small PATCH chunks (default 16MB), each a short request
# well under the proxy timeout, and resumes from the last offset on failure. It also
# pushes the multi-arch index directly, so there is no per-arch tag to clean up.
# regctl.sh runs it with these settings.
#
# Prerequisites:
#   - default (analytics-free) context: dist/apps/ must exist (run ../build-webapps.sh)
#   - docker login <registry>   (the credentials are reused for regctl, by regctl.sh)
#   - arm64 emulation if a Dockerfile ever has per-arch RUN steps (neither overlay does):
#       docker run --privileged --rm tonistiigi/binfmt --install arm64
#
# Usage:
#   IMAGE=harbor.example.com/twake-workplace/onlyoffice-noanalytics:latest \
#     dist/push-multiarch.sh
#
#   # generic (used by the Scribe build), PLUGIN_DIR optional:
#   IMAGE=<repo:tag> CONTEXT=<dir> BASE_IMAGE=<img> PLUGIN_DIR=<dir> \
#     dist/push-multiarch.sh
set -euo pipefail

IMAGE="${IMAGE:?Set IMAGE, e.g. harbor.example.com/twake-workplace/onlyoffice-noanalytics:latest}"
HERE="$(cd "$(dirname "$0")" && pwd)"
CTX="${CONTEXT:-$HERE}"                    # default: dist/ (analytics-free overlay)
REGISTRY="${IMAGE%%/*}"
TAG="${IMAGE##*:}"
PLATFORMS="${PLATFORMS:-linux/amd64,linux/arm64}"

if [ "$CTX" = "$HERE" ] && [ ! -d "$HERE/apps" ]; then
  echo "dist/apps/ missing — run ./build-webapps.sh first." >&2
  exit 1
fi

# --- build a multi-arch OCI layout, then push it chunked ---------------------
BUILD_ARGS=()
[ -n "${BASE_IMAGE:-}" ] && BUILD_ARGS+=(--build-arg "BASE_IMAGE=${BASE_IMAGE}")
[ -n "${PLUGIN_DIR:-}" ] && BUILD_ARGS+=(--build-arg "PLUGIN_DIR=${PLUGIN_DIR}")

docker buildx inspect oo-builder >/dev/null 2>&1 || \
  docker buildx create --name oo-builder --driver docker-container --bootstrap >/dev/null

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
echo "### build ${PLATFORMS} -> OCI layout"
docker buildx build --builder oo-builder --platform "$PLATFORMS" \
  "${BUILD_ARGS[@]}" --output "type=oci,dest=${work}/oci,tar=false,name=${IMAGE}" "$CTX"

echo "### push chunked -> ${IMAGE}"
"$HERE/regctl.sh" "$REGISTRY" image copy "ocidir://${work}/oci:${TAG}" "$IMAGE"

echo "Pushed multi-arch image: $IMAGE"
# Confirmation only; a flaky registry read here must not fail an already-good push.
docker buildx imagetools inspect "$IMAGE" 2>/dev/null | grep -E 'Platform:' | grep -v unknown || true
