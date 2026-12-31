#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out="$PWD/build"
app="$out/Dayglass.app"
bin="$app/Contents/MacOS"
res="$app/Contents/Resources"
mkdir -p "$bin" "$res" "$out/Modules"
bash Tools/build-core.sh
install -m 644 Info.plist "$app/Contents/Info.plist"
if [[ ! -s "$res/Dayglass.icns" || Tools/Icon.swift -nt "$res/Dayglass.icns" ]]; then
    swift -module-cache-path "$out/Modules" Tools/Icon.swift "$out/Dayglass.iconset"
    iconutil -c icns -o "$res/Dayglass.icns" "$out/Dayglass.iconset"
fi
swiftc -swift-version 5 -target arm64-apple-macos15.0 -warnings-as-errors -O -whole-module-optimization \
    -module-cache-path "$out/Modules" -parse-as-library -import-objc-header "$out/Dayglass.h" \
    Mac/*.swift "$out/libdayglass.a" -o "$out/Dayglass"
install -m 755 "$out/Dayglass" "$bin/Dayglass"
codesign --force --options runtime --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
echo "$app"
