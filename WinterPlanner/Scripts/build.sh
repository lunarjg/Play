#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { echo "$*" >&2; exit 1; }
if ! xcodebuild -version >/dev/null 2>&1 && [ -z "${DEVELOPER_DIR:-}" ]; then
  for dev in /Applications/Xcode*.app/Contents/Developer "$HOME"/Applications/Xcode*.app/Contents/Developer; do
    if [ -x "$dev/usr/bin/xcodebuild" ]; then export DEVELOPER_DIR="$dev"; break; fi
  done
fi
xcodebuild -version || fail "전체 Xcode를 설치하고 한 번 실행해 초기 설정을 마쳐 주세요. Command Line Tools만으로는 빌드할 수 없습니다."
scheme=WinterPlanner
name="Winter Planner"
case "${2:-planner}" in
  planner) ;;
  probe) scheme=WinterPlannerProbe; name="Winter Planner Test";;
  *) fail "Usage: build.sh output-directory [planner|probe]";;
esac
team="${PLANNER_TEAM:-}"
if [ -z "$team" ]; then
  team="$(python3 Scripts/signing-team.py "$scheme")" || exit 1
fi
if ! [[ "$team" =~ ^[A-Z0-9]{10}$ ]]; then fail "Team ID는 영문 대문자와 숫자 10자리입니다."; fi
out="${1:-$PWD/build}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
[ ! -e "$out/$name.app" ] || fail "기존 빌드가 있습니다. 새 출력 폴더를 선택하세요."
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
args=(-project WinterPlanner.xcodeproj -scheme "$scheme" -configuration Release
      -destination 'platform=macOS,arch=arm64' -derivedDataPath "$stage/DerivedData")
args+=("DEVELOPMENT_TEAM=$team")
if [ "${PLANNER_ALLOW_PROVISIONING:-0}" = 1 ]; then args+=(-allowProvisioningUpdates); fi
# Xcode owns the dependency graph, embedding, provisioning and signing of both targets.
xcodebuild "${args[@]}" build
app="$stage/DerivedData/Build/Products/Release/$name.app"
ext="$app/Contents/PlugIns/${scheme}Widget.appex"
[ -x "$ext/Contents/MacOS/${scheme}Widget" ] || fail "Xcode 산출물에 위젯이 없습니다."
codesign --verify --deep --strict "$app"
read_key() { /usr/libexec/PlistBuddy -c "Print :$1" "$2"; }
for bundle in "$app" "$ext"; do
  codesign --verify --strict "$bundle"
  actual="$(codesign -dv --verbose=4 "$bundle" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
  [[ "$actual" =~ ^[A-Z0-9]{10}$ ]] || fail "Apple Development 서명과 Team을 확인하세요."
  [ "$actual" = "$team" ] || fail "앱과 위젯의 서명 팀이 다릅니다."
  info="$bundle/Contents/Info.plist"
  ent="$stage/signed.plist"
  bash Scripts/signed-entitlements.sh "$bundle" > "$ent"
  if [ "$scheme" = WinterPlanner ]; then
    group="$team.io.github.lunarjg.WinterPlanner.shared"
    [ "$(read_key PlannerGroup "$info")" = "$group" ] &&
      [ "$(read_key com.apple.security.application-groups:0 "$ent")" = "$group" ] ||
      fail "앱과 위젯의 App Group 설정을 확인하세요."
  fi
  if [ "$bundle" = "$ext" ]; then
    [ "$(read_key com.apple.security.app-sandbox "$ent")" = true ] || fail "위젯의 Sandbox 권한을 확인하세요."
    [ "$(read_key NSExtension:NSExtensionPointIdentifier "$info")" = com.apple.widgetkit-extension ] || fail "WidgetKit 확장 지점이 올바르지 않습니다."
  fi
done
ditto "$app" "$out/$name.app"
codesign --verify --deep --strict "$out/$name.app"
echo "$name 빌드 및 서명 확인 완료. 갤러리 표시는 설치 후 확인하세요."
