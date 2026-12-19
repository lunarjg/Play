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
identity="${PLANNER_IDENTITY:--}"
team="${PLANNER_TEAM:-}"
condition=""
if [ "$identity" = "-" ]; then condition="PLANNER_LOCAL_WIDGET"; fi
# Use the native extension target when full Xcode is active. The app is signed last.
mkdir -p "$app/Contents/PlugIns"
if xcodebuild -version >/dev/null 2>&1 && \
   xcodebuild -project WinterPlanner.xcodeproj -target WinterPlannerWidget \
     -configuration Release -sdk macosx ARCHS=arm64 CODE_SIGNING_ALLOWED=NO \
     CONFIGURATION_BUILD_DIR="$stage/products" OBJROOT="$stage/objects" \
     SWIFT_ACTIVE_COMPILATION_CONDITIONS="$condition" build && \
   [ -x "$stage/products/WinterPlannerWidget.appex/Contents/MacOS/WinterPlannerWidget" ]; then
  ditto "$stage/products/WinterPlannerWidget.appex" "$widget"
else
  echo "Apple Command Line Tools로 위젯을 빌드합니다."
  mkdir -p "$widget/Contents/MacOS"
  cp Widget/Info.plist "$widget/Contents/Info.plist"
  flags=(-application-extension)
  if [ -n "$condition" ]; then flags+=(-D "$condition"); fi
  xcrun --sdk macosx swiftc -swift-version 5 -O -parse-as-library "${flags[@]}" \
    -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
    -module-cache-path "$out/modules" -target arm64-apple-macosx14.0 \
    -module-name PlannerWidgetsExtension Widget/*.swift Sources/Core/WidgetAgenda.swift \
    Sources/Core/PlannerMonth.swift -framework WidgetKit -framework SwiftUI \
    -Xlinker -rpath -Xlinker /usr/lib/swift \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    -Xlinker -rpath -Xlinker @executable_path/../../../../Frameworks \
    -o "$widget/Contents/MacOS/WinterPlannerWidget"
fi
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
