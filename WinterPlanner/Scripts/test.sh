#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
xcrun swiftc -swift-version 5 -O -warnings-as-errors -module-cache-path "${SWIFT_MODULECACHE_PATH:-$temp/modules}" -target arm64-apple-macosx14.0 -parse-as-library Sources/Core/*.swift Tests/CoreChecks.swift -o "$temp/CoreChecks"
if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then export PLANNER_MOBILE_FIXTURE="$temp/phone.json"; fi
"$temp/CoreChecks" "$@"

# Exercise both ends of the exchange with the same Swift fixture on the Mac runner.
if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
  python3 -B Scripts/test-update.py
  bash Scripts/test-mobile-service.sh
  node Scripts/test-mobile.mjs "$PLANNER_MOBILE_FIXTURE"
  python3 Scripts/package-mobile.py "$temp/Android.zip"
  node Scripts/test-mobile-release.mjs "$temp/Android.zip" "$PLANNER_MOBILE_FIXTURE"
fi
