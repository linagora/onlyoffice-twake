#!/usr/bin/env bash
# Run a container of a Euro-Office image and check what it serves: its
# healthcheck, its editor API script, Twake Scribe from its plugin directory, the
# plugin bootstrap files of plugins/v1 with their license and notices, and the
# stylesheets of its main editors with no-accent-band.css at their end.
#
# The container has no network: the checks run inside it, through docker exec.
# It is stopped and removed at the end.
#
# Usage: euro-office/smoke-test.sh <image>
#
# Overridable via env: STARTUP_TIMEOUT, the seconds to wait for the healthcheck
# (default 300).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
IMAGE="${1:?Usage: smoke-test.sh <image>}"
STARTUP_TIMEOUT="${STARTUP_TIMEOUT:-300}"
TWAKE_SCRIBE_GUID='asc.{E4B4F030-94E5-48BE-A962-A6E87CB6262B}'

container="$(docker run -d --network none -e JWT_ENABLED=false "$IMAGE")"
remove() { docker stop "$container" >/dev/null; docker rm "$container" >/dev/null; }
trap remove EXIT

# The body of a page the container serves.
get() { docker exec "$container" curl -fsS "http://localhost$1"; }
# The same through redirects, as a browser follows them: the stylesheets of the
# editors redirect from /web-apps/apps/ to their path with the Document Server's
# version.
get_followed() { docker exec "$container" curl -fsSL "http://localhost$1"; }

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
same() {  # <what> <path> <file of the repository>
  if get "$2" 2>/dev/null | cmp -s - "$3"; then
    report ok "$1"
  else
    report FAIL "$1: $2 differs from ${3#"$HERE"/}"
  fi
}
ends_with() {  # <what> <path> <file of the repository>
  # $((...)) drops the spaces that wc puts before the count, on macOS.
  if get_followed "$2" 2>/dev/null | tail -c "$(($(wc -c < "$3")))" | cmp -s - "$3"; then
    report ok "$1"
  else
    report FAIL "$1: $2 does not end with ${3#"$HERE"/}"
  fi
}

contains "editor API script" /web-apps/apps/api/documents/api.js DocsAPI
contains "Twake Scribe" /sdkjs-plugins/twake-scribe/config.json "$TWAKE_SCRIBE_GUID"
contains "Twake Scribe in the plugin list" /plugins.json /sdkjs-plugins/twake-scribe/config.json
for file in plugins.js plugins-ui.js plugins.css 3rd-Party.txt LICENSE; do
  same "v1/$file" "/sdkjs-plugins/v1/$file" "$HERE/plugins/v1/$file"
done
# The stylesheet of each main editor ends with the rules that remove the accent band.
# The main editors, as build.sh and check-accent-band.sh list them.
for editor in documenteditor spreadsheeteditor presentationeditor pdfeditor visioeditor; do
  ends_with "no accent band, $editor" "/web-apps/apps/$editor/main/app.css" \
    "$HERE/no-accent-band.css"
done

if [ "$failed" -ne 0 ]; then
  echo "smoke test failed: $failed checks, $IMAGE"
  exit 1
fi
echo "smoke test passed: $IMAGE"
