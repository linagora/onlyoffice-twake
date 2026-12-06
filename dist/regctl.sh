#!/usr/bin/env bash
# Run regctl on a registry, with the docker login credentials of that registry and
# chunked blob uploads to it.
#
# harbor.linagora.com sits behind a proxy that times out (504) on a single large
# blob upload. regctl uploads each blob in small PATCH chunks instead, and resumes
# from the last offset on failure (see README.md). push-multiarch.sh pushes its
# images with it, and ../elixiroffice/build.sh copies ElixirOffice's image into
# Harbor with it.
#
# regctl is downloaded (a pinned static binary) if it is not already on PATH.
#
# Usage:
#   dist/regctl.sh <registry> <regctl arguments...>
#   dist/regctl.sh harbor.example.com image copy <source> harbor.example.com/<repo:tag>
#
# Overridable via env: BLOB_CHUNK, the chunk size in bytes (default 16000000);
# REGCTL_VERSION (default v0.11.5).
set -euo pipefail

REGISTRY="${1:?Usage: regctl.sh <registry> <regctl arguments...>}"
shift
BLOB_CHUNK="${BLOB_CHUNK:-16000000}"       # 16MB PATCH chunks: short requests, under proxy timeouts
REGCTL_VERSION="${REGCTL_VERSION:-v0.11.5}"

# --- regctl (download a pinned static binary if not already on PATH) ---------
regctl="$(command -v regctl || true)"
if [ -z "$regctl" ]; then
  case "$(uname -m)" in
    x86_64) rarch=amd64 ;;
    aarch64|arm64) rarch=arm64 ;;
    *) echo "unsupported host arch $(uname -m) for regctl" >&2; exit 1 ;;
  esac
  cache="${XDG_CACHE_HOME:-$HOME/.cache}/regctl-${REGCTL_VERSION}"
  regctl="${cache}/regctl"
  if [ ! -x "$regctl" ]; then
    mkdir -p "$cache"
    # Download to a temp path first so an interrupted download can't leave a
    # broken (but executable) binary that the next run would reuse.
    curl -fsSL "https://github.com/regclient/regclient/releases/download/${REGCTL_VERSION}/regctl-linux-${rarch}" -o "${regctl}.tmp"
    chmod +x "${regctl}.tmp"
    mv "${regctl}.tmp" "$regctl"
  fi
fi

# --- reuse the docker login credentials for regctl, then enable chunking -----
# regctl needs the credential on its own host entry (a bare `registry set` would
# otherwise shadow the docker-config credential), so log in first, then set chunks.
cfg="${DOCKER_CONFIG:-$HOME/.docker}/config.json"
user="$(python3 -c "import json,base64;a=json.load(open('$cfg'))['auths']['$REGISTRY']['auth'];print(base64.b64decode(a).decode().split(':',1)[0])" 2>/dev/null || true)"
if [ -n "$user" ]; then
  # --skip-check: don't let a transient registry ping abort the run; the regctl
  # command below performs (and retries) the real authentication.
  python3 -c "import json,base64;a=json.load(open('$cfg'))['auths']['$REGISTRY']['auth'];import sys;sys.stdout.write(base64.b64decode(a).decode().split(':',1)[1])" \
    | "$regctl" registry login "$REGISTRY" -u "$user" --pass-stdin --skip-check >/dev/null
else
  echo "warning: no inline credentials for $REGISTRY in $cfg; assuming regctl is already authenticated." >&2
fi
"$regctl" registry set "$REGISTRY" --blob-max "$BLOB_CHUNK" --blob-chunk "$BLOB_CHUNK" >/dev/null

exec "$regctl" "$@"
