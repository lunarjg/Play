#!/bin/bash
# Inspect the actual signed product. Keep volatile hashes out of the comparison.
set -eu
bundle="$1"
binary="$bundle/Contents/MacOS/WinterPlannerWidget"
(cd "$bundle" && find . -print | LC_ALL=C sort)
plutil -convert xml1 -o - "$bundle/Contents/Info.plist"
file -b "$binary"
otool -l "$binary" | awk '/^Load command/{show=0} /cmd LC_(BUILD_VERSION|VERSION_MIN_MACOSX|RPATH|MAIN)/{show=1} show'
otool -L "$binary" | tail -n +2
codesign -dv --verbose=4 "$bundle" 2>&1 | grep -E '^(Identifier|Format|CodeDirectory|Signature|Authority|TeamIdentifier|Runtime Version)='
bash "$(dirname "$0")/signed-entitlements.sh" "$bundle"
