#!/usr/bin/env bash
# Fail when no-accent-band.css no longer fits the stylesheets of Euro-Office's main
# editors, in web-apps/apps trees of its image, one tree per platform.
#
# build.sh appends no-accent-band.css to the stylesheet of each main editor,
# main/app.css, of the first tree, and puts the result on every platform. Its rules
# undo Euro-Office's only where these have the same selectors. The check fails when:
#   - no-accent-band.css has no line that opens a rule, ending with "{", so there
#     is no selector to look for;
#   - the stylesheet of a main editor lacks one of these lines, as a whole line;
#   - it is missing from a tree, or differs between the trees.
# It reads the selectors, not how Euro-Office draws the band.
#
# Usage: euro-office/check-accent-band.sh <web-apps/apps directory>...
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
if [ "$#" -eq 0 ]; then
  echo "Usage: check-accent-band.sh <web-apps/apps directory>..." >&2
  exit 1
fi
TREES="$*"

# The main editors, as build.sh and smoke-test.sh list them: their page,
# main/index.html, sets the data-editor-type that the rules of the band select.
EDITORS="documenteditor spreadsheeteditor presentationeditor pdfeditor visioeditor"

opening_lines="$(grep '{$' "$HERE/no-accent-band.css" || true)"
if [ -z "$opening_lines" ]; then
  echo "FAIL no-accent-band.css has no line that opens a rule"
  echo "accent band check failed: $TREES"
  exit 1
fi

failures=0
fail() { echo "FAIL $*"; failures=$((failures + 1)); }

first="$1"; shift
for editor in $EDITORS; do
  stylesheet="$editor/main/app.css"
  if [ ! -f "$first/$stylesheet" ]; then
    fail "$first has no $stylesheet"
    continue
  fi
  while IFS= read -r line; do
    grep -q -x -F "$line" "$first/$stylesheet" \
      || fail "$first/$stylesheet has no line \"$line\""
  done <<< "$opening_lines"
  for apps in "$@"; do
    if [ ! -f "$apps/$stylesheet" ]; then
      fail "$apps has no $stylesheet"
    elif ! cmp -s "$first/$stylesheet" "$apps/$stylesheet"; then
      fail "$stylesheet differs between $first and $apps"
    fi
  done
done

if [ "$failures" -ne 0 ]; then
  echo "accent band check failed: $TREES"
  exit 1
fi
echo "accent band check passed: $TREES"
