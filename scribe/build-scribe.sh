#!/usr/bin/env bash
# Build a multi-arch Scribe OnlyOffice image.
#
# Builds the Twake Scribe plugin of Twake Drive (build-plugin.sh), then hands the
# overlay context to ../dist/push-multiarch.sh, which builds amd64+arm64 and pushes
# a single multi-arch tag (resilient to harbor.linagora.com's upload resets).
#
# The BASE_IMAGE picks the foundation:
#   • onlyoffice/documentserver:9.4.0.1                 -> stock + Scribe
#   • <registry>/twake-workplace/onlyoffice:9.4.0-noanalytics -> analytics-free + Scribe
#
# Prerequisites: docker login <registry>.
#
# Usage:
#   IMAGE=<repo:tag> BASE_IMAGE=<oo-image> ./scribe/build-scribe.sh
#
# Overridable via env: TWAKE_DRIVE_REF/TWAKE_DRIVE_REPO (plugin git ref/repo),
# read by build-plugin.sh; PLUGIN_DIR (plugin directory of the base, OnlyOffice's
# by default), read by ../dist/push-multiarch.sh.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
IMAGE="${IMAGE:?Set IMAGE, e.g. harbor.example.com/twake-workplace/onlyoffice:9.4.0.1-scribe-2026-07-22.3}"
BASE_IMAGE="${BASE_IMAGE:?Set BASE_IMAGE, e.g. onlyoffice/documentserver:9.4.0.1}"

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
CTX="$WORK/ctx"

# 1. Twake Scribe plugin -> $CTX/plugins/twake-scribe. The Document Server serves
#    its plugins under a path that changes when it starts, so a new image needs no
#    cache-bust stamp.
"$HERE/build-plugin.sh" "$CTX/plugins"

# 2. Dockerfile + hand off to the shared multi-arch build/push engine.
cp "$HERE/Dockerfile" "$CTX/Dockerfile"
IMAGE="$IMAGE" CONTEXT="$CTX" BASE_IMAGE="$BASE_IMAGE" \
  "$HERE/../dist/push-multiarch.sh"
