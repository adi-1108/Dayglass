#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! -s build/Dayglass.h || ! -s build/libdayglass.a ]]; then bash Tools/build-core.sh; fi
extra=()
if [[ "${1:-}" == "--session" || "${1:-}" == "--lifecycle" ]]; then extra=(-DSESSION_CHECKS Tests/Session.swift); fi
swiftc -target arm64-apple-macos15.0 -swift-version 5 -warnings-as-errors -parse-as-library \
  -module-cache-path build/Modules -import-objc-header build/Dayglass.h \
  Mac/{Engine,Transport,Model,PanelSession}.swift Mac/Native*.swift Tests/Integration.swift ${extra[@]+"${extra[@]}"} build/libdayglass.a -o build/Integration
build/Integration "$@"
