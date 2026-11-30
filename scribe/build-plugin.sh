#!/usr/bin/env bash
# Build the Twake Scribe plugin of Twake Drive into <dir>/twake-scribe.
#
# Twake Drive builds it with plugins/onlyoffice-scribe/build.mjs, which adds the
# Markdown reader it imports (marked): only marked is installed, at the version
# Twake Drive asks for, not the dependencies of the whole app. Node runs in
# Docker.
#
# Usage:
#   scribe/build-plugin.sh <dir>
#
# Overridable via env: TWAKE_DRIVE_REF/TWAKE_DRIVE_REPO (plugin git ref/repo).
set -euo pipefail

DEST="${1:?Usage: build-plugin.sh <dir>}"

# Defaults to Twake Drive's master, so each build ships the latest plugin; the
# log names the commit it was built from.
TWAKE_DRIVE_REPO="${TWAKE_DRIVE_REPO:-https://github.com/linagora/twake-drive.git}"
TWAKE_DRIVE_REF="${TWAKE_DRIVE_REF:-master}"
TWAKE_SCRIBE_GUID='asc.{E4B4F030-94E5-48BE-A962-A6E87CB6262B}'

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

git init -q "$WORK/drive"
git -C "$WORK/drive" remote add origin "$TWAKE_DRIVE_REPO"
git -C "$WORK/drive" sparse-checkout set plugins/onlyoffice-scribe
git -C "$WORK/drive" fetch -q --depth 1 --filter=blob:none origin "$TWAKE_DRIVE_REF" \
  || { echo "fetch of $TWAKE_DRIVE_REPO#$TWAKE_DRIVE_REF failed — is the ref pushed?" >&2; exit 1; }
git -C "$WORK/drive" checkout -q FETCH_HEAD
DRIVE_COMMIT="$(git -C "$WORK/drive" rev-parse --short=12 HEAD)"
docker run --rm -v "$WORK/drive:/src" -w /src node:24-slim sh -euc '
  marked="$(node -p "const p = require(\"./package.json\");
    const v = p.dependencies?.marked ?? p.devDependencies?.marked;
    if (!v) throw new Error(\"package.json does not declare marked\");
    v")"
  npm install --silent --no-audit --no-fund --prefix /tmp/marked "marked@$marked"
  ln -s /tmp/marked/node_modules node_modules
  node plugins/onlyoffice-scribe/build.mjs
  rm node_modules
  chown -R "$(stat -c %u:%g /src)" plugins/onlyoffice-scribe/build'
mkdir -p "$DEST"
cp -a "$WORK/drive/plugins/onlyoffice-scribe/build" "$DEST/twake-scribe"
grep -qF "$TWAKE_SCRIBE_GUID" "$DEST/twake-scribe/config.json" \
  || { echo "twake-scribe/config.json is not the Twake Scribe plugin ($TWAKE_SCRIBE_GUID)" >&2; exit 1; }
[ -s "$DEST/twake-scribe/vendor/marked.esm.js" ] \
  || { echo "twake-scribe is missing its Markdown reader (vendor/marked.esm.js)" >&2; exit 1; }
echo "Twake Scribe plugin $TWAKE_DRIVE_REF ($DRIVE_COMMIT)"
