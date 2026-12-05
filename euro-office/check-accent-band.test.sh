#!/usr/bin/env bash
# Tests of check-accent-band.sh, on small editor trees built here.
#
# Usage: euro-office/check-accent-band.test.sh
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
EDITORS="documenteditor spreadsheeteditor presentationeditor pdfeditor visioeditor"
CHECK="$HERE/check-accent-band.sh"
failed=0

# A tree with the stylesheets of the five main editors, all with the given rules.
editors_tree() {  # <case> <rules of main/app.css>
  local apps="$WORK/$1/apps" ed
  for ed in $EDITORS; do
    mkdir -p "$apps/$ed/main"
    printf '%s\n' "$2" > "$apps/$ed/main/app.css"
  done
  echo "$apps"
}

expect() {  # <pass|fail> <case> [<tree>...]
  local want="$1" what="$2" got=fail
  shift 2
  if "$CHECK" "$@" > "$WORK/out" 2>&1; then got=pass; fi
  if [ "$got" = "$want" ]; then
    echo "ok   $what ($want)"
  else
    echo "FAIL $what: expected $want, got $got"
    sed 's/^/     /' "$WORK/out"
    failed=$((failed + 1))
  fi
}

# The rules of Euro-Office 9.3.8's main editors that move the editor down and draw
# the accent band, as their stylesheet writes them, and rules next to them. The
# rules of the trees are kept out of the $(...) of the cases: bash 3.2 misreads
# some of them there.
MOVE=':root body[data-editor-type] #viewport {
  top: 6px;
}'
BAND=':root body[data-editor-type] #viewport::before {
  content: "";
  position: fixed;
  top: 0;
  left: 0;
  right: 0;
  height: 6px;
  background: var(--eo-app-accent);
}'
NEXT=':root body[data-editor-type].slideshow-active #viewport {
  top: 0;
}
:root body[data-editor-type="document"] {
  --eo-app-accent: #446995;
}'
STYLESHEET="$MOVE
$BAND
$NEXT"
NO_BAND="$MOVE
$NEXT"
NO_MOVE="$BAND
$NEXT"

expect pass "Euro-Office 9.3.8's stylesheets, on one platform" \
  "$(editors_tree one "$STYLESHEET")"
expect pass "the same, on two platforms" \
  "$(editors_tree amd64 "$STYLESHEET")" "$(editors_tree arm64 "$STYLESHEET")"

tree="$(editors_tree no-band "$STYLESHEET")"
printf '%s\n' "$NO_BAND" > "$tree/presentationeditor/main/app.css"
expect fail "a stylesheet without the rule of the band" "$tree"
tree="$(editors_tree no-move "$STYLESHEET")"
printf '%s\n' "$NO_MOVE" > "$tree/pdfeditor/main/app.css"
expect fail "a stylesheet without the rule that moves the editor down" "$tree"

tree="$(editors_tree differs-arm64 "$STYLESHEET")"
printf '%s\n' '.x { top: 1px; }' >> "$tree/spreadsheeteditor/main/app.css"
expect fail "a stylesheet that differs between platforms" \
  "$(editors_tree differs-amd64 "$STYLESHEET")" "$tree"
tree="$(editors_tree missing-arm64 "$STYLESHEET")"
rm "$tree/visioeditor/main/app.css"
expect fail "a platform without the stylesheet of an editor" \
  "$(editors_tree missing-amd64 "$STYLESHEET")" "$tree"

mkdir "$WORK/empty"
expect fail "a directory without the editors" "$WORK/empty"
expect fail "a directory that does not exist" "$WORK/missing"
expect fail "no directory"

# A no-accent-band.css that opens and closes each rule on one line: the check
# would have no line to look for.
mkdir "$WORK/one-line"
cp "$CHECK" "$WORK/one-line/"
printf '%s\n' ':root body[data-editor-type] #viewport::before { display: none; }' \
  ':root body[data-editor-type] #viewport { top: 0; }' > "$WORK/one-line/no-accent-band.css"
CHECK="$WORK/one-line/check-accent-band.sh"
expect fail "a no-accent-band.css with each rule on one line" \
  "$(editors_tree one-line "$STYLESHEET")"

echo
if [ "$failed" -ne 0 ]; then echo "$failed failed"; exit 1; fi
echo "all passed"
