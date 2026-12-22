#!/bin/zsh
# Briefly shows the overlay on every display. Optional args: overlay.png result.png
set -euo pipefail
cd "${0:A:h}"
mkdir -p build
swiftc -Onone -swift-version 5 -target arm64-apple-macos15.0 $(ls Sources/*.swift | grep -v main.swift) Tests/main.swift -o build/tests
build/tests "$@"
