#!/usr/bin/env bash
# Run the origin check, check-origin.js, on the editor API script given on
# standard input, with Node's image: the host needs no Node.
#
# Usage: elixiroffice/check-origin.sh < api.js
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
exec docker run --rm -i -v "$HERE/check-origin.js:/check-origin.js:ro" node:24-slim \
  node /check-origin.js
