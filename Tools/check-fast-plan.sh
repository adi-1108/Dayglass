#!/bin/bash
# Old and new Engine.plan on synthetic input. Pass --time for the comparison.
# Own output folder: never touches the app build or a display.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/build/fast"
mkdir -p "$out/Modules"
blood="${BLOOD_BIN:-$HOME/.blood/bin/blood}"
if [[ ! -x "$blood" ]]; then blood="$(command -v blood)"; fi
(cd Core && "$blood" build dayglass --release --emit staticlib --emit-header "$out/Dayglass.h" -o "$out/libdayglass.a")
swiftc -target arm64-apple-macos15.0 -swift-version 5 -warnings-as-errors -O -whole-module-optimization \
  -parse-as-library -module-cache-path "$out/Modules" -import-objc-header "$out/Dayglass.h" \
  Mac/Engine.swift Tests/FastPlan.swift "$out/libdayglass.a" -o "$out/FastPlan"
"$out/FastPlan" "$@"
