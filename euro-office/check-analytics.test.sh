#!/usr/bin/env bash
# Tests of check-analytics.sh, on small editor trees built here.
#
# Usage: euro-office/check-analytics.test.sh
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
EDITORS="documenteditor spreadsheeteditor presentationeditor pdfeditor visioeditor"
failed=0

# A tree with the five editors, laid out as Euro-Office serves them: in each
# main/ folder, code.js calls trackEvent, and app.js bundles the given code.
editors_tree() {  # <case> <code of app.js> [<code of code.js>]
  local apps="$WORK/$1/apps" ed
  for ed in $EDITORS; do
    mkdir -p "$apps/$ed/main"
    printf '%s\n' "${3-$CALLS}" > "$apps/$ed/main/code.js"
    printf '%s\n' "$2" > "$apps/$ed/main/app.js"
  done
  echo "$apps"
}

expect() {  # <pass|fail> <case> <tree>
  local got=fail
  if "$HERE/check-analytics.sh" "$3" > "$WORK/out" 2>&1; then got=pass; fi
  if [ "$got" = "$1" ]; then
    echo "ok   $2 ($1)"
  else
    echo "FAIL $2: expected $1, got $got"
    sed 's/^/     /' "$WORK/out"
    failed=$((failed + 1))
  fi
}

# The code of the trees is kept out of the $(...) of the cases: bash 3.2 misreads
# some of it there.

# Calls to trackEvent, as Euro-Office's editors make them.
CALLS='clickToolbar:function(){Common.component.Analytics.trackEvent("ToolBar","Add Hyperlink")}'
NO_CALLS='clickToolbar:function(){}'
# Euro-Office 9.3.8's module, as its editors bundle it, and the same with arrows.
STUB='Common.Analytics=Common.component.Analytics=new function(){return{initialize:function(){},trackEvent:function(){}}};'
ARROW_STUB='Common.component.Analytics={initialize:()=>{},trackEvent:(e,t)=>{ }};'
# OnlyOffice 9.4.0's module, which sends the events to Google Analytics: the file
# that analytics-removal.patch deletes from web-apps.
ONLYOFFICE_MODULE="$(awk '
  /^diff --git a\/apps\/common\/Analytics.js / { inside = 1; next }
  inside && /^diff --git / { exit }
  inside && /^-/ && !/^---/ { print substr($0, 2) }
' "$HERE/../analytics-removal.patch")"
ELSEWHERE='Common.Analytics=Common.component.Analytics=window.parent.Analytics;'
TAG_MANAGER='<script async src="https://www.googletagmanager.com/gtag/js?id=G-TEST"></script>'
GTAG='window.gtag=function(){window.dataLayer.push(arguments)};'
# Definitions of trackEvent that send the events.
BEACON='navigator.sendBeacon("https://stats.example.com/e",e)'
ASSIGNED="Common.component.Analytics.trackEvent=function(e){$BEACON};"
BRACKETS="Common.component.Analytics[\"trackEvent\"]=function(e){$BEACON};"
QUOTED="var stats={\"trackEvent\":function(e){$BEACON}};"
METHOD="class Stats{trackEvent(e){$BEACON}}"
ASYNC="Common.component.Analytics.trackEvent=async function(e){$BEACON};"
ARROW="Common.component.Analytics.trackEvent=e=>$BEACON;"
ASYNC_ARROW="var stats={trackEvent:async e=>$BEACON};"

expect pass "Euro-Office's module, whose functions do nothing" \
  "$(editors_tree euro-office "$CALLS $STUB")"
expect pass "the same module, with arrow functions" \
  "$(editors_tree arrow-stub "$CALLS $ARROW_STUB")"
expect pass "editors that never call trackEvent" \
  "$(editors_tree no-analytics "$NO_CALLS" "$NO_CALLS")"
expect fail "OnlyOffice's module" "$(editors_tree onlyoffice "$CALLS $ONLYOFFICE_MODULE")"

tree="$(editors_tree tag-manager "$CALLS $STUB")"
echo "$TAG_MANAGER" > "$tree/documenteditor/main/index.html"
expect fail "a tag manager in an editor page" "$tree"
expect fail "a gtag function that feeds the dataLayer" \
  "$(editors_tree gtag "$CALLS $STUB $GTAG")"

expect fail "calls to a module defined elsewhere" \
  "$(editors_tree elsewhere "$CALLS $ELSEWHERE")"
tree="$(editors_tree undefined-bundle "$CALLS $STUB")"
mkdir -p "$tree/documenteditor/embed"
echo "$CALLS" > "$tree/documenteditor/embed/app-all.js"
expect fail "a folder that calls trackEvent without defining it" "$tree"

# Next to Euro-Office's module, another definition that sends the events.
expect fail "a trackEvent assigned later" "$(editors_tree assigned "$CALLS $STUB $ASSIGNED")"
expect fail "a trackEvent assigned in brackets" "$(editors_tree brackets "$CALLS $STUB $BRACKETS")"
expect fail "a trackEvent under a quoted key" "$(editors_tree quoted "$CALLS $STUB $QUOTED")"
expect fail "a trackEvent method" "$(editors_tree method "$CALLS $STUB $METHOD")"
expect fail "an async trackEvent" "$(editors_tree async "$CALLS $STUB $ASYNC")"
expect fail "an arrow function trackEvent" "$(editors_tree arrow "$CALLS $STUB $ARROW")"
expect fail "an async arrow function trackEvent" \
  "$(editors_tree async-arrow "$CALLS $STUB $ASYNC_ARROW")"

mkdir "$WORK/empty"
expect fail "a directory without the editors" "$WORK/empty"
expect fail "a directory that does not exist" "$WORK/missing"

echo
if [ "$failed" -ne 0 ]; then echo "$failed failed"; exit 1; fi
echo "all passed"
