#!/bin/bash
set -eu
if [ "$#" -ne 2 ]; then
  echo 'Usage: prepare-window-check.sh "/path/to/Winter Planner.app" /path/to/new-test-directory' >&2
  exit 2
fi
mkdir "$2"
folder="$(cd "$2" && pwd)"
bundle="$folder/Planner Verification.app"
ditto --noextattr --norsrc "$1" "$bundle"
# Keep verification copies out of the user's widget gallery.
if [ -d "$bundle/Contents/PlugIns/WinterPlannerWidget.appex" ]; then
  mv "$bundle/Contents/PlugIns/WinterPlannerWidget.appex" "$folder/widget-copy.disabled"
fi
plutil -replace CFBundleIdentifier -string io.github.lunarjg.WinterPlanner.verification "$bundle/Contents/Info.plist"
plutil -replace CFBundleDisplayName -string 'Planner Verification' "$bundle/Contents/Info.plist"
plutil -insert PlannerCheckOutput -string "$folder" "$bundle/Contents/Info.plist"
codesign --force --sign - --preserve-metadata=entitlements --options runtime "$bundle"
codesign --verify --strict "$bundle"
echo "$bundle"
