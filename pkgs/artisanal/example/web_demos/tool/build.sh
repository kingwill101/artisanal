#!/usr/bin/env bash
# Builds the browser counter demos into a static bundle under build/web/.
#
# Usage: tool/build.sh [--no-source-maps]
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="$here/build/web"

rm -rf "$out"
mkdir -p "$out"

cd "$here"
# Main-thread scoped host demo.
dart compile wasm counter.dart -o "$out/counter.wasm" "$@"
cp web/index.html "$out/index.html"

# Worker demo: main-thread bridge entry + Worker-side program + module
# Worker bootstrap.
dart compile wasm counter_worker_host.dart -o "$out/counter_worker_host.wasm" "$@"
dart compile wasm counter_worker.dart -o "$out/counter_worker.wasm" "$@"
cp web/worker.html "$out/worker.html"
cp web/counter_worker_boot.js "$out/counter_worker_boot.js"

printf 'Built %s\n' "$out"
ls -l "$out"
