#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
out="${1:-$PWD/build}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
app="$stage/Winter Planner.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$out/modules"
sources=()
while IFS= read -r f; do sources+=("$f"); done < <(find Sources -name '*.swift' | sort)
xcrun swiftc -swift-version 5 -warnings-as-errors -O -parse-as-library -module-cache-path "$out/modules" -target arm64-apple-macosx14.0 "${sources[@]}" -o "$app/Contents/MacOS/WinterPlanner"
cp Resources/Info.plist "$app/Contents/Info.plist"
if [ -f Resources/Planner.icns ]; then cp Resources/Planner.icns "$app/Contents/Resources/"; fi
cp Resources/catalog.json "$app/Contents/Resources/"
xattr -cr "$app"
codesign --force --sign - --options runtime --entitlements Resources/Planner.entitlements "$app"
codesign --verify --strict "$app"
ditto --noextattr --norsrc "$app" "$out/Winter Planner.app"
codesign --verify --strict "$out/Winter Planner.app"
