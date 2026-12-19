#!/bin/bash
set -eu
cd "$(dirname "$0")"
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
id=io.github.lunarjg.WinterPlanner
relative=Contents/PlugIns/WinterPlannerWidget.appex
system="/Applications/Winter Planner.app"
personal="$HOME/Applications/Winter Planner.app"
finish() {
  printf '\n%s\n' "$1"
  if [ -t 0 ]; then read -r -p "Enter 키를 눌러 종료하세요. " reply || true; fi
  exit "${2:-0}"
}
value() {
  /usr/libexec/PlistBuddy -c "Print :$2" "$1/Contents/Info.plist" 2>/dev/null || true
}
inspect() {
  local app="$1" ext="$1/$relative" version
  if [ ! -d "$app" ]; then echo "[앱 없음] $app"; return 1; fi
  version="$(value "$app" CFBundleShortVersionString)"
  echo "[앱 ${version:-버전 미확인}] $app"
  if [ "$(value "$app" CFBundleIdentifier)" != "$id" ]; then echo "  다른 앱 ID"; return 1; fi
  if [ ! -d "$ext" ]; then echo "  위젯 확장 없음"; return 1; fi
  if [ ! -x "$app/Contents/MacOS/WinterPlanner" ] || [ ! -x "$ext/Contents/MacOS/WinterPlannerWidget" ]; then
    echo "  실행 파일 누락 또는 실행 권한 없음"; return 1
  fi
  if [ "$(value "$ext" CFBundleIdentifier)" != "$id.Widget" ] ||
     [ "$(value "$ext" NSExtension:NSExtensionPointIdentifier)" != com.apple.widgetkit-extension ]; then
    echo "  위젯 ID 또는 확장 종류 불일치"; return 1
  fi
  if ! codesign --verify --deep --strict "$app"; then echo "  서명 검증 실패"; return 1; fi
  echo "  위젯 포함 · 서명 검증 통과"
}
[ "$(uname -s)" = Darwin ] || finish "Mac에서 실행하세요." 1
echo "macOS $(sw_vers -productVersion)"
app=""
for candidate in "$system" "$personal"; do
  if inspect "$candidate" && [ -z "$app" ]; then app="$candidate"; fi
done
if [ -z "$app" ]; then
  # Only select an existing local build. Never execute a build script from another download.
  sourceApp=""
  newest=0
  shopt -s nullglob
  for candidate in "$PWD"/WinterPlanner-build.*/'Winter Planner.app' "$PWD"/build/'Winter Planner.app' \
    "$HOME"/Downloads/*/WinterPlanner-build.*/'Winter Planner.app' \
    "$HOME"/Downloads/*/*/WinterPlanner-build.*/'Winter Planner.app'; do
    if inspect "$candidate"; then
      stamp="$(stat -f %m "$candidate")"
      if [ "$stamp" -gt "$newest" ]; then newest="$stamp"; sourceApp="$candidate"; fi
    fi
  done
  if [ -z "$sourceApp" ]; then
    if [ -f "./Build Winter Planner.command" ] && [ -f "./Widget/Info.plist" ]; then
      read -r -p "위젯이 포함된 앱이 없습니다. 이 패키지에서 새로 빌드할까요? [y/N] " build || build=""
      if [[ "$build" = y || "$build" = Y ]]; then
        exec /bin/bash "./Build Winter Planner.command"
      fi
    fi
    finish "설치할 위젯 포함 앱을 찾지 못했습니다. 같은 폴더의 Build Winter Planner.command를 실행하세요. 오류가 나면 첫 error: 줄을 확인하세요." 2
  fi
  echo "위젯 포함 빌드 발견: $sourceApp"
  open -R "$sourceApp"
  open /Applications
  finish "기존 앱을 ⌘Q로 종료하세요. Finder에서 선택된 Winter Planner.app을 응용 프로그램으로 옮겨 기존 앱을 대치한 뒤, 응용 프로그램에서 실행하고 이 검사를 다시 여세요."
fi
widget="$app/$relative"
echo "검사 대상: $app"
if [ -n "$(value "$widget" PlannerGroup)" ]; then
  echo "공유 그룹 설정 있음"
else
  echo "공유 그룹 없음 · 달력과 앱 바로가기 전용"
fi
registered() {
  pluginkit -m -A -D -v -i "$id.Widget" 2>/dev/null || true
}
matches="$(registered)"
if [[ "$matches" != *"$widget"* ]]; then
  echo "설치된 확장 경로가 등록 목록에 없습니다."
  read -r -p "이 앱의 위젯만 macOS에 등록 요청할까요? [y/N] " answer || answer=""
  if [[ "$answer" = y || "$answer" = Y ]]; then
    pluginkit -a "$widget" || finish "확장 등록 요청 실패. 위 오류 문구를 확인하세요." 3
    for attempt in 1 2 3 4 5; do
      sleep 1
      matches="$(registered)"
      if [[ "$matches" == *"$widget"* ]]; then break; fi
    done
  fi
fi
echo "$matches"
if [[ "$matches" == *"$widget"* ]]; then
  finish "설치 경로가 등록 목록에 있습니다. 응용 프로그램에서 앱을 실행한 뒤 바탕화면 → 위젯 편집 → Winter Planner를 확인하세요. 목록 등록만으로 화면 표시 여부를 판단할 수 없습니다."
fi
finish "설치된 경로의 등록을 확인하지 못했습니다. 검사 결과를 공유할 때 사용자 이름은 가려 주세요." 4
