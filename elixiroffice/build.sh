#!/usr/bin/env bash
# Build the ElixirOffice image: ElixirOffice's Document Server with Twake Scribe in
# its plugin directory, and the origin check in its editor API script. For
# linux/amd64 only, the one platform of ElixirOffice's image.
#
#   1. Unless PUSH=false, copies ElixirOffice's image, pinned by digest, from its
#      author's registry into the registry and project of IMAGE, and builds from
#      that copy. With PUSH=false, it builds from the author's registry, at the
#      same digest.
#   2. Takes the editor API script and its template from the base, checks that
#      the base's script handles requests from any origin, applies
#      api-origin-check.patch to both, and checks that they then handle the
#      editor's frame only (check-origin.sh).
#   3. Builds Twake Scribe at the pinned Twake Drive commit, and assembles the
#      context of the Scribe overlay (../scribe/Dockerfile), with one more COPY:
#      the patched script and its template, over the base's.
#   4. Builds the image, loads it, checks the editors it serves for analytics
#      (../euro-office/check-analytics.sh), and runs smoke-test.sh on it.
#   5. Unless PUSH=false, pushes it with ../dist/push-multiarch.sh.
#
# Prerequisites: docker login <registry>, to push.
#
# Usage:
#   IMAGE=<registry>/<project>/<name>:<tag> elixiroffice/build.sh
#   IMAGE=elixiroffice:local PUSH=false elixiroffice/build.sh   # check, build, test
#
# Overridable via env: PUSH, true or false (default true); STARTUP_TIMEOUT, read by
# smoke-test.sh.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$HERE")"
IMAGE="${IMAGE:?Set IMAGE, e.g. harbor.example.com/twake-workplace/elixiroffice:latest}"
PUSH="${PUSH:-true}"
case "$PUSH" in
  true | false) ;;
  *) echo "PUSH must be true or false, not: $PUSH" >&2; exit 1 ;;
esac

# Pinned: ElixirOffice's image on its author's registry, and the Twake Drive
# commit of Scribe.
UPSTREAM=ghcr.io/leag1234/elixiroffice-server:v0.9.6
UPSTREAM_DIGEST=sha256:25e9266cc39c8215b7c28f935daf9c90656c8313b07361c830df7cef1d6376cf
TWAKE_DRIVE_COMMIT=663fc89697134b8e09c5e6982fd6c1339280e6af
PLATFORM=linux/amd64
# Where ElixirOffice keeps its editors, its editor API script and its plugins.
EDITORS_DIR=/var/www/elixiroffice/documentserver/web-apps/apps
API_DIR=$EDITORS_DIR/api/documents
PLUGIN_DIR=/var/www/elixiroffice/documentserver/sdkjs-plugins

WORK="$(mktemp -d)"
CTX="$WORK/context"
container=""  # the container that the analytics check takes the editors from
cleanup() {
  if [ -n "$container" ]; then docker rm "$container" >/dev/null || true; fi
  rm -rf "$WORK"
}
trap cleanup EXIT

docker buildx inspect oo-builder >/dev/null 2>&1 || \
  docker buildx create --name oo-builder --driver docker-container --bootstrap >/dev/null

# 1. The base: ElixirOffice's image, copied next to IMAGE under the same name and
#    tag, e.g. <registry>/<project>/elixiroffice-server:v0.9.6. regctl copies it
#    as it is, so the copy keeps its digest.
if [ "$PUSH" = true ]; then
  copy="${IMAGE%/*}/${UPSTREAM##*/}"
  echo "### copy $UPSTREAM -> $copy"
  "$ROOT/dist/regctl.sh" "${IMAGE%%/*}" image copy "$UPSTREAM@$UPSTREAM_DIGEST" "$copy"
  BASE_IMAGE="$copy@$UPSTREAM_DIGEST"
else
  BASE_IMAGE="$UPSTREAM@$UPSTREAM_DIGEST"
fi

# 2. The editor API script and its template, with the origin check. The image
#    makes them read-only, hence the --chmod.
printf 'FROM %s AS base\nFROM scratch\nCOPY --chmod=644 --from=base %s/api.js %s/api.js.tpl /\n' \
  "$BASE_IMAGE" "$API_DIR" "$API_DIR" \
  | docker buildx build --builder oo-builder --platform "$PLATFORM" -q \
      --output "type=local,dest=$WORK/base" - >/dev/null
echo "### origin check, api.js of the base"
if "$HERE/check-origin.sh" < "$WORK/base/api.js" > "$WORK/base-check" 2>&1; then
  cat "$WORK/base-check"
  echo "The base's api.js already ignores the requests of other origins:" \
    "see whether api-origin-check.patch is still needed." >&2
  exit 1
fi
cat "$WORK/base-check"
# It must fail for that one reason: the check ran to its end, and the script
# handled requests that it should have ignored, and every request of the editor.
if ! grep -q '^origin check failed: [0-9]* requests$' "$WORK/base-check" \
  || ! grep -q 'should be ignored$' "$WORK/base-check" \
  || grep -q 'should be handled$' "$WORK/base-check"; then
  echo "The origin check of the base's api.js failed for another reason:" \
    "see its output above." >&2
  exit 1
fi
echo "It handles the requests of other origins: it gets api-origin-check.patch."
mkdir -p "$CTX/api"
for file in api.js api.js.tpl; do
  patch -s -N -F 0 -o "$CTX/api/$file" "$WORK/base/$file" < "$HERE/api-origin-check.patch"
  echo "### origin check, $file with the patch"
  "$HERE/check-origin.sh" < "$CTX/api/$file"
done

# 3. The rest of the context: Twake Scribe, in plugins/, and the Scribe overlay's
#    Dockerfile, which then copies api/ over the base's script and template. The
#    --chmod keeps them readable by the web server: GNU patch writes its output
#    file in mode 600.
TWAKE_DRIVE_REF="$TWAKE_DRIVE_COMMIT" "$ROOT/scribe/build-plugin.sh" "$CTX/plugins"
cp "$ROOT/scribe/Dockerfile" "$CTX/Dockerfile"
echo "COPY --chmod=644 api/ $API_DIR/" >> "$CTX/Dockerfile"

# 4. The image, loaded. The analytics check reads the editors it serves, its
#    editor API script included. They come out of the image as an archive: their
#    folders are read-only there, and the chmod lets the cleanup remove them.
echo "### build $PLATFORM"
docker buildx build --builder oo-builder --platform "$PLATFORM" \
  --build-arg "BASE_IMAGE=$BASE_IMAGE" --build-arg "PLUGIN_DIR=$PLUGIN_DIR" \
  --load -t "$IMAGE" "$CTX"
echo "### analytics check"
container="$(docker create --platform "$PLATFORM" "$IMAGE")"
docker cp "$container:$EDITORS_DIR" - | tar -x -C "$WORK"
docker rm "$container" >/dev/null; container=""
chmod -R u+w "$WORK/apps"
"$ROOT/euro-office/check-analytics.sh" "$WORK/apps"
"$HERE/smoke-test.sh" "$IMAGE"

# 5. Pushed, for linux/amd64 only.
if [ "$PUSH" = false ]; then
  echo "Built and tested, not pushed (PUSH=false): $IMAGE"
  exit 0
fi
IMAGE="$IMAGE" CONTEXT="$CTX" BASE_IMAGE="$BASE_IMAGE" PLUGIN_DIR="$PLUGIN_DIR" \
  PLATFORMS="$PLATFORM" "$ROOT/dist/push-multiarch.sh"
