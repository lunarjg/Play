#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
xcrun swiftc -swift-version 5 -O -warnings-as-errors -module-cache-path "${SWIFT_MODULECACHE_PATH:-$temp/modules}" -target arm64-apple-macosx14.0 -parse-as-library Sources/Core/*.swift Tests/CoreChecks.swift -o "$temp/CoreChecks"
"$temp/CoreChecks" "$@"
