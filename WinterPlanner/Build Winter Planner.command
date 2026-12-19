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
if ! xcode-select -p >/dev/null 2>&1 || ! xcrun --find swiftc >/dev/null 2>&1; then
  xcode-select --install || true
  fail "Apple Command Line Tools 설치 후 이 파일을 다시 실행하세요."
fi
if [[ -z "${PLANNER_IDENTITY:-}" && -z "${PLANNER_TEAM:-}" ]]; then
  identities="$(security find-identity -v -p codesigning | grep '"Apple Development:' || true)"
  if [[ -n "$identities" ]]; then
    echo "위젯에 일정과 할 일을 표시하려면 Mac의 Apple Development 인증서로 서명하세요."
    echo "$identities"
    read -r -p "인증서 번호를 입력하세요. Enter를 누르면 달력과 앱 바로가기만 만듭니다. " choice
    if [[ -n "$choice" ]]; then
      [[ "$choice" =~ ^[0-9]+$ ]] || fail "번호를 확인하세요."
      hash="$(echo "$identities" | awk -v n="$choice)" '$1==n {print $2}')"
      [[ "$hash" =~ ^[0-9A-Fa-f]{40}$ ]] || fail "인증서를 확인하세요."
      export PLANNER_IDENTITY="$hash"
    fi
  fi
fi
if [[ -z "${PLANNER_IDENTITY:-}" ]]; then
  echo "공유 서명이 없어 위젯은 월간 달력과 앱 바로가기만 지원합니다."
fi
out="$(mktemp -d "$PWD/WinterPlanner-build.XXXXXX")"
echo "Winter Planner 앱을 만드는 중입니다."
/bin/bash Scripts/build.sh "$out" || fail "빌드에 실패했습니다. 위 오류 메시지를 확인하세요."
widget="$out/Winter Planner.app/Contents/PlugIns/WinterPlannerWidget.appex"
[ -x "$widget/Contents/MacOS/WinterPlannerWidget" ] || fail "위젯 실행 파일이 생성되지 않았습니다."
codesign --verify --strict "$widget" || fail "위젯 서명 검증에 실패했습니다."
echo "위젯이 포함된 앱을 만들었습니다. 기존 앱을 ⌘Q로 종료하세요."
echo "Finder에서 선택된 Winter Planner.app을 응용 프로그램으로 옮겨 기존 앱을 대치하세요."
echo "응용 프로그램에서 실행한 후 Check Winter Planner Widget.command를 다시 여세요."
open /Applications
open -R "$out/Winter Planner.app"
