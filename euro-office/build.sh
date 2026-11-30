#!/usr/bin/env bash
# Build the Euro-Office image: Euro-Office's Document Server with Twake Scribe and
# the plugin bootstrap files of plugins/v1 in its plugin directory.
#
#   1. Checks the editors of the base for analytics, on each platform. The overlay
#      only adds folders to the plugin directory, so the image serves these
#      editors unchanged.
#   2. Builds Twake Scribe at the pinned Twake Drive commit, and assembles the
#      context of the Scribe overlay (../scribe/Dockerfile).
#   3. Builds the image for the platform of the Docker host, loads it, and runs
#      smoke-test.sh on it.
#   4. Unless PUSH=false, builds every platform and pushes one multi-arch tag with
#      ../dist/push-multiarch.sh.
#
# Prerequisites: docker login <registry>, to push.
#
# Usage:
#   IMAGE=<repo:tag> euro-office/build.sh
#   IMAGE=euro-office:local PUSH=false euro-office/build.sh   # check, build, test
#
# Overridable via env: PUSH, true or false (default true); PLATFORMS (default
# linux/amd64,linux/arm64); STARTUP_TIMEOUT, read by smoke-test.sh.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$HERE")"
IMAGE="${IMAGE:?Set IMAGE, e.g. harbor.example.com/twake-workplace/euro-office:latest}"
PUSH="${PUSH:-true}"
PLATFORMS="${PLATFORMS:-linux/amd64,linux/arm64}"
case "$PUSH" in
  true | false) ;;
  *) echo "PUSH must be true or false, not: $PUSH" >&2; exit 1 ;;
esac

# Pinned: Euro-Office's community image, and the Twake Drive commit of Scribe.
BASE_IMAGE=ghcr.io/euro-office/documentserver:v9.3.8@sha256:0f19cb676d48f85b826e199ac9e773ea12130f7d32bfc9a45e86aea320441b8a
TWAKE_DRIVE_COMMIT=663fc89697134b8e09c5e6982fd6c1339280e6af
# Where Euro-Office keeps its editors and its plugins.
EDITORS_DIR=/var/www/euro-office/documentserver/web-apps/apps
PLUGIN_DIR=/var/www/euro-office/documentserver/sdkjs-plugins

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

docker buildx inspect oo-builder >/dev/null 2>&1 || \
  docker buildx create --name oo-builder --driver docker-container --bootstrap >/dev/null

# 1. The editors of the base, exported for each platform. The image makes their
#    directories read-only, hence the --chmod.
for platform in ${PLATFORMS//,/ }; do
  editors="$WORK/editors/${platform//\//-}"
  echo "### analytics check, $platform"
  printf 'FROM %s AS base\nFROM scratch\nCOPY --chmod=755 --from=base %s /apps\n' \
    "$BASE_IMAGE" "$EDITORS_DIR" \
    | docker buildx build --builder oo-builder --platform "$platform" -q \
        --output "type=local,dest=$editors" - >/dev/null
  "$HERE/check-analytics.sh" "$editors/apps"
done

# 2. The overlay context: Twake Scribe and the bootstrap files, in plugins/.
CTX="$WORK/context"
TWAKE_DRIVE_REF="$TWAKE_DRIVE_COMMIT" "$ROOT/scribe/build-plugin.sh" "$CTX/plugins"
cp -R "$HERE/plugins/." "$CTX/plugins/"
cp "$ROOT/scribe/Dockerfile" "$CTX/Dockerfile"

# 3. The image for the Docker host, smoke-tested.
native="linux/$(docker version --format '{{.Server.Arch}}')"
echo "### build $native, then smoke test"
docker buildx build --builder oo-builder --platform "$native" \
  --build-arg "BASE_IMAGE=$BASE_IMAGE" --build-arg "PLUGIN_DIR=$PLUGIN_DIR" \
  --load -t "$IMAGE" "$CTX"
"$HERE/smoke-test.sh" "$IMAGE"

# 4. Every platform, pushed as one multi-arch tag.
if [ "$PUSH" = false ]; then
  echo "Built and tested, not pushed (PUSH=false): $IMAGE"
  exit 0
fi
IMAGE="$IMAGE" CONTEXT="$CTX" BASE_IMAGE="$BASE_IMAGE" PLUGIN_DIR="$PLUGIN_DIR" \
  PLATFORMS="$PLATFORMS" "$ROOT/dist/push-multiarch.sh"
