#!/bin/bash
set -eu
cd "$(dirname "$0")"
fail() {
  printf '\n%s\n' "$1"
  read -r -p "Enter 키를 눌러 종료하세요. " || true
  exit 1
}
if [[ "$(uname -s)" != Darwin || "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" != 1 ]]; then
  fail "Apple Silicon Mac에서 실행해 주세요."
fi
if [[ "$(sw_vers -productVersion | cut -d. -f1)" -lt 14 ]]; then
  fail "macOS 14 이상이 필요합니다."
fi
mode="${1:-planner}"
echo "Xcode의 Apple Development 서명으로 빌드합니다."
installed="/Applications/Winter Planner.app"
out="$(mktemp -d "$PWD/WinterPlanner-build.XXXXXX")"
/bin/bash Scripts/build.sh "$out" "$mode" || fail "빌드가 중단됐습니다. README.md의 Xcode 설정과 위 오류를 확인하세요."
if [[ "$mode" = probe ]]; then
  echo "테스트 앱을 응용 프로그램에 복사해 열고 위젯 편집에서 Winter Planner Test를 검색하세요."
  echo "소형 위젯에 날짜와 체크 표시가 보이는지 확인하세요."
  open /Applications
  open -R "$out/Winter Planner Test.app"
  exit 0
fi
fingerprint() {
  (cd "$1/Contents" && shasum -a 256 Info.plist MacOS/WinterPlanner PlugIns/WinterPlannerWidget.appex/Contents/MacOS/WinterPlannerWidget)
}
expected="$(fingerprint "$out/Winter Planner.app")"
echo "위젯이 포함된 앱을 만들었습니다. 기존 앱을 ⌘Q로 종료하세요."
echo "Finder에서 선택된 Winter Planner.app을 응용 프로그램으로 복사해 기존 앱을 대치하세요."
echo "대치 후 이 창으로 돌아와 Enter를 누르면 설치본을 확인하고 엽니다."
open /Applications
open -R "$out/Winter Planner.app"
if [[ -t 0 ]]; then
  read -r -p "대치 완료 후 Enter (검사 생략은 q) " reply || exit 0
  [[ "$reply" != q ]] || exit 0
  [[ "$(fingerprint "$installed")" = "$expected" ]] ||
    fail "설치본이 이번 빌드와 다릅니다. 응용 프로그램의 기존 앱을 대치했는지 확인하세요."
  codesign --verify --deep --strict "$installed" || fail "설치본 서명 검증 실패"
  start="$(date '+%Y-%m-%d %H:%M:%S')"
  open -a "$installed" "winterplanner://month" || fail "설치한 앱을 열지 못했습니다."
  echo "기존 일정과 ⌘J를 확인하고 바탕화면 → 위젯 편집에서 Winter Planner를 검색하세요."
  echo "큰 달력 위쪽 핀을 켜세요. 날짜를 클릭한 뒤 일정 추가 또는 기존 제목을 선택하세요."
  read -r -p "확인 후 Enter를 누르면 이번 실행의 기록을 표시합니다. " reply || exit 0
  /usr/bin/log show --start "$start" --style compact --predicate 'subsystem == "io.github.lunarjg.WinterPlanner.Widget" AND category == "Lifecycle"' |
    grep 'WP_' || echo "이번 실행의 기록이 없습니다. 위젯 동작 여부는 미확인입니다."
  echo "WP_PREVIEW_RETURNED는 미리보기 응답, WP_TIMELINE_RETURNED는 타임라인 응답입니다. 실제 표시는 화면에서 확인하세요."
  read -r -p "Enter 키를 눌러 종료하세요. " || true
fi
