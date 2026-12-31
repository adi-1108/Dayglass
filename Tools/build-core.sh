#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/build"
mkdir -p "$out"
blood="${BLOOD_BIN:-$HOME/.blood/bin/blood}"
if [[ ! -x "$blood" ]]; then blood="$(command -v blood)"; fi
cd Core
"$blood" build dayglass --release --emit staticlib --emit-header "$out/Dayglass.h" -o "$out/libdayglass.a"
