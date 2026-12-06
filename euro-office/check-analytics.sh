#!/usr/bin/env bash
# Fail when the editors of a web-apps/apps tree can still send analytics.
#
# Euro-Office keeps the editors' calls to Common.component.Analytics.trackEvent,
# but its analytics module is a stub whose functions do nothing. The calls are
# therefore allowed, and the check fails when:
#   - a known tracker appears;
#   - a definition of trackEvent does something;
#   - a folder mentions trackEvent but none of its files defines it, so the check
#     cannot tell what the calls of that folder do.
# It reads every text file of the tree: scripts, pages, source maps and help.
# ElixirOffice's editors have the same stub; ../elixiroffice/build.sh checks them
# with it too.
#
# Usage: euro-office/check-analytics.sh <web-apps/apps directory>
set -euo pipefail
# Byte-wise matching: the patterns are ASCII, and grep runs much faster.
export LC_ALL=C

APPS="${1:?Usage: check-analytics.sh <web-apps/apps directory>}"

# The five editors, as build-webapps.sh lists them. Without them, a wrong path
# or an empty export would pass.
EDITORS="documenteditor spreadsheeteditor presentationeditor pdfeditor visioeditor"
# Known trackers: their hosts, and the globals their scripts use. Matched as
# fixed strings, ignoring case.
TRACKERS=(google-analytics.com googletagmanager.com _gaq _paq 'gtag(' datalayer matomo
  piwik posthog plausible.io mixpanel hotjar clarity.ms amplitude.com mc.yandex
  sentry.io segment.com segment.io)
SPACES='[[:space:]]*'
# A definition of trackEvent, up to the start of its body: a function, as a
# property, an assignment, a method or a declaration, or an arrow function. The
# name may be quoted, as a key or in brackets, and the function may be async.
KEY="trackEvent[\"']?]?$SPACES"
ASYNC="(async$SPACES)?"
FUNCTION=$KEY'([:=]'$SPACES$ASYNC'function'$SPACES'[[:alnum:]_$]*'$SPACES')?\([^)]*\)'$SPACES'\{'
ARROW=$KEY'[:=]'$SPACES$ASYNC'(\([^)]*\)|[[:alnum:]_$]+)'$SPACES'=>'
DEFINITION="($FUNCTION|$ARROW)"
EMPTY="($FUNCTION$SPACES\\}|$ARROW$SPACES\\{$SPACES\\})"

failures=0
fail() { echo "FAIL $*"; failures=$((failures + 1)); }
# The first lines of a list, indented under its FAIL line.
excerpt() { sed -n '1,5s/^/     /p'; }

missing=""
for ed in $EDITORS; do
  [ -d "$APPS/$ed/main" ] || missing="$missing $ed"
done
if [ -n "$missing" ]; then
  echo "FAIL editors missing from $APPS:$missing"
  echo "analytics check failed: $APPS"
  exit 1
fi
# The paths it reports are relative to the tree.
cd "$APPS"

patterns=()
for tracker in "${TRACKERS[@]}"; do patterns+=(-e "$tracker"); done
tracker_hits=$(grep -rIoiF "${patterns[@]}" . || true)
if [ -n "$tracker_hits" ]; then
  fail "known trackers:"
  printf '%s\n' "$tracker_hits" | excerpt
fi

# The definitions are searched in the files that mention trackEvent only.
files=()
while IFS= read -r file; do files+=("$file"); done < <(grep -rIl -e trackEvent . || true)
matches() { grep -HoE -e "$1" "${files[@]}" || true; }
count() { matches "$1" | wc -l | tr -d ' '; }
# The folders of the files listed on stdin, once each.
folders() { sed 's|/[^/]*$||' | sort -u; }

definitions=0
if [ "${#files[@]}" -ne 0 ]; then
  definitions=$(count "$DEFINITION")
  empty=$(count "$EMPTY")
  if [ "$definitions" -ne "$empty" ]; then
    fail "trackEvent does something in $((definitions - empty)) of its $definitions definitions:"
    matches "$DEFINITION.{0,60}" | { grep -vE -e ":$EMPTY" || true; } | excerpt
  fi
  mentioned=$(printf '%s\n' "${files[@]}" | folders)
  defined=$({ grep -lE -e "$DEFINITION" "${files[@]}" || true; } | folders)
  undefined=$(comm -23 <(printf '%s\n' "$mentioned") <(printf '%s\n' "$defined"))
  if [ -n "$undefined" ]; then
    fail "trackEvent is mentioned but never defined in $(printf '%s\n' "$undefined" | wc -l | tr -d ' ') folders:"
    printf '%s\n' "$undefined" | excerpt
  fi
fi

if [ "$failures" -ne 0 ]; then
  echo "analytics check failed: $APPS"
  exit 1
fi
echo "analytics check passed: $APPS"
if [ "$definitions" -eq 0 ]; then
  echo "  no known tracker, no trackEvent"
else
  echo "  no known tracker; trackEvent definitions: $definitions, all empty, in the $(printf '%s\n' "$mentioned" | wc -l | tr -d ' ') folders that mention it"
fi
