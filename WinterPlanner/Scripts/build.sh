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
widget="$app/Contents/PlugIns/WinterPlannerWidget.appex"
mkdir -p "$widget/Contents/MacOS"
cp Widget/Info.plist "$widget/Contents/Info.plist"
xcrun swiftc -swift-version 5 -O -parse-as-library -application-extension \
  -module-cache-path "$out/modules" -target arm64-apple-macosx14.0 \
  -module-name WinterPlannerWidget Widget/*.swift Sources/Core/WidgetAgenda.swift -framework WidgetKit -framework SwiftUI \
  -o "$widget/Contents/MacOS/WinterPlannerWidget"
identity="${PLANNER_IDENTITY:--}"
team="${PLANNER_TEAM:-}"
cp Widget/Widget.entitlements "$stage/widget.plist"
cp Resources/Planner.entitlements "$stage/app.plist"
xattr -cr "$app"
if [ "$identity" != "-" ] && [ -z "$team" ]; then
  codesign --force --sign "$identity" --options runtime "$widget"
  team="$(codesign -dv --verbose=4 "$widget" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
fi
if [ "$identity" != "-" ] || [ -n "$team" ]; then
  if [ "$identity" = "-" ] || ! [[ "$team" =~ ^[A-Z0-9]{10}$ ]]; then
    echo "Set PLANNER_TEAM and PLANNER_IDENTITY together." >&2
    exit 1
  fi
  group="$team.io.github.lunarjg.WinterPlanner.shared"
  for plist in "$app/Contents/Info.plist" "$widget/Contents/Info.plist"; do
    plutil -insert PlannerGroup -string "$group" "$plist"
  done
  for ent in "$stage/widget.plist" "$stage/app.plist"; do
    /usr/libexec/PlistBuddy -c "Add :com.apple.security.application-groups array" "$ent"
    /usr/libexec/PlistBuddy -c "Add :com.apple.security.application-groups:0 string $group" "$ent"
  done
fi
codesign --force --sign "$identity" --options runtime --entitlements "$stage/widget.plist" "$widget"
codesign --verify --strict "$widget"
if [ -n "$team" ] && ! codesign -dv --verbose=4 "$widget" 2>&1 | grep -qx "TeamIdentifier=$team"; then
  echo "Signing identity did not match the selected developer team." >&2
  exit 1
fi
codesign --force --sign "$identity" --options runtime --entitlements "$stage/app.plist" "$app"
codesign --verify --strict "$app"
ditto --noextattr --norsrc "$app" "$out/Winter Planner.app"
codesign --verify --deep --strict "$out/Winter Planner.app"
