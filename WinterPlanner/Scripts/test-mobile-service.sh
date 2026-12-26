#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
xcrun swiftc -swift-version 5 -warnings-as-errors -module-cache-path "${SWIFT_MODULECACHE_PATH:-$temp/modules}" -target arm64-apple-macosx14.0 -parse-as-library Sources/Core/*.swift Sources/App/Interface.swift Sources/App/PlannerGlass.swift Sources/App/QuickScheduleView.swift Sources/Calendar/CalendarDrag.swift Sources/Integration/MobileSharing.swift Scripts/check-mobile-service.swift -o "$temp/ServiceChecks"
"$temp/ServiceChecks"
