#!/usr/bin/env bash
# Builds the browser counter demo into a static bundle under build/web/.
#
# Usage: tool/build.sh [--no-source-maps]
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="$here/build/web"

rm -rf "$out"
mkdir -p "$out"

cd "$here"
dart compile wasm counter.dart -o "$out/counter.wasm" "$@"
cp web/index.html "$out/index.html"

printf 'Built %s\n' "$out"
ls -l "$out"
