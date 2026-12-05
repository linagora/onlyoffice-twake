#!/usr/bin/env bash
# Run a container of an ElixirOffice image and check what it serves: its
# healthcheck, Twake Scribe from its plugin directory, the files that
# ElixirOffice keeps in that directory, and its editor API script with the origin
# check (check-origin.sh).
#
# The container has no network: the checks fetch what it serves through docker
# exec, and the origin check runs without network too. It is stopped and removed
# at the end. The image is linux/amd64 only: on another
# host, Docker emulates it, and the Document Server starts more slowly.
#
# Usage: elixiroffice/smoke-test.sh <image>
#
# Overridable via env: STARTUP_TIMEOUT, the seconds to wait for the healthcheck
# (default 300).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
IMAGE="${1:?Usage: smoke-test.sh <image>}"
STARTUP_TIMEOUT="${STARTUP_TIMEOUT:-300}"
TWAKE_SCRIBE_GUID='asc.{E4B4F030-94E5-48BE-A962-A6E87CB6262B}'
# The files of ElixirOffice's own plugin directory, which Twake Scribe joins.
ELIXIROFFICE_PLUGIN_FILES='README.md v1/plugins.js v1/plugins-ui.js v1/plugins.css'
API_SCRIPT=/web-apps/apps/api/documents/api.js

# The output of the origin check, shown when it fails.
origin_check_log="$(mktemp)"
container=""
remove() {
  rm -f "$origin_check_log"
  if [ -n "$container" ]; then
    docker stop "$container" >/dev/null
    docker rm "$container" >/dev/null
  fi
}
trap remove EXIT

# The shared memory that ElixirOffice is deployed with.
container="$(docker run -d --platform linux/amd64 --network none --shm-size 256m \
  -e JWT_ENABLED=false "$IMAGE")"

# The body of a page the container serves, as a browser gets it: compressed when
# the server can.
get() { docker exec "$container" curl -fsS --compressed "http://localhost$1"; }

failed=0
report() {  # <ok|FAIL> <what>
  printf '%-4s %s\n' "$1" "$2"
  if [ "$1" = FAIL ]; then failed=$((failed + 1)); fi
}

echo "### waiting for the Document Server (up to ${STARTUP_TIMEOUT}s)"
started=$(date +%s)
until [ "$(get /healthcheck 2>/dev/null)" = true ]; do
  if [ $(($(date +%s) - started)) -ge "$STARTUP_TIMEOUT" ]; then
    report FAIL "healthcheck: no answer in ${STARTUP_TIMEOUT}s. Last log lines:"
    docker logs --tail 30 "$container" 2>&1 | sed 's/^/     /'
    exit 1
  fi
  sleep 2
done
report ok "healthcheck answers true, after $(($(date +%s) - started))s"

contains() {  # <what> <path> <text>
  case "$(get "$2" 2>/dev/null)" in
    *"$3"*) report ok "$1" ;;
    *) report FAIL "$1: $2 does not contain $3" ;;
  esac
}

contains "editor API script" "$API_SCRIPT" DocsAPI
contains "Twake Scribe" /sdkjs-plugins/twake-scribe/config.json "$TWAKE_SCRIBE_GUID"
contains "Twake Scribe in the plugin list" /plugins.json /sdkjs-plugins/twake-scribe/config.json
missing=""
for file in $ELIXIROFFICE_PLUGIN_FILES; do
  [ -n "$(get "/sdkjs-plugins/$file" 2>/dev/null)" ] || missing="$missing $file"
done
if [ -z "$missing" ]; then
  report ok "ElixirOffice's plugin files: $ELIXIROFFICE_PLUGIN_FILES"
else
  report FAIL "ElixirOffice's plugin files not served:$missing"
fi

# The script that the Document Server wrote at start, from its template.
if get "$API_SCRIPT" | "$HERE/check-origin.sh" > "$origin_check_log" 2>&1; then
  report ok "origin check of the editor API script"
else
  report FAIL "origin check of the editor API script:"
  sed 's/^/     /' "$origin_check_log"
fi

if [ "$failed" -ne 0 ]; then
  echo "smoke test failed: $failed checks, $IMAGE"
  exit 1
fi
echo "smoke test passed: $IMAGE"
