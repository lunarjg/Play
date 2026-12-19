#!/bin/bash
# Read-only: no app launch, registration changes, process restarts or log uploads.
set -u
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
export LC_ALL=C
app='/Applications/Winter Planner.app'
id=io.github.lunarjg.WinterPlanner.Widget
ext="$app/Contents/PlugIns/WinterPlannerWidget.appex"
if [ ! -d "$ext" ]; then
  app="$HOME/Applications/Winter Planner.app"
  ext="$app/Contents/PlugIns/WinterPlannerWidget.appex"
fi
redact() {
  sed -E 's|/Users/[^/[:space:]]+|/Users/USER|g; s/[[:alnum:]_.+-]+@[[:alnum:].-]+/EMAIL/g; s/[A-Fa-f0-9]{8}-[A-Fa-f0-9-]{27}/UUID/g'
}
team() {
  codesign -dv --verbose=4 "$1" 2>&1 | sed -n 's/^TeamIdentifier=//p'
}
signing() {
  local info
  info="$(codesign -dv --verbose=4 "$1" 2>&1)"
  if [[ "$info" == *"Signature=adhoc"* ]]; then echo "ad hoc"
  elif [[ "$info" == *"Authority=Apple Development:"* ]]; then echo "Apple Development"
  elif [[ "$info" == *"Authority=Developer ID Application:"* ]]; then echo "Developer ID"
  else echo "other or unknown"; fi
}
diagnose() {
  if [ ! -x "$ext/Contents/MacOS/WinterPlannerWidget" ]; then echo "위젯 실행 파일 없음"; return; fi
  echo "macOS $(sw_vers -productVersion)"
  echo "서명: 앱 $(signing "$app") / 확장 $(signing "$ext")"
  local a b matches available output
  a="$(team "$app")"; b="$(team "$ext")"
  if [ -z "$a" ] || [ -z "$b" ] || [ "$a" = "not set" ] || [ "$b" = "not set" ]; then
    echo "Team ID 없음"
  elif [ "$a" = "$b" ]; then echo "Team ID 일치"; else echo "Team ID 불일치"; fi
  if codesign --verify --deep --strict "$app" 2>/dev/null; then echo "서명 무결성 통과"; else echo "서명 무결성 실패"; fi
  local entitlements
  entitlements="$(codesign -d --entitlements - --xml "$ext" 2>/dev/null)" || entitlements=""
  if [[ "$entitlements" != *"<dict"* ]]; then
    echo "Sandbox 확인 불가"
  elif printf '%s' "$entitlements" | tr -d '[:space:]' |
    grep -Fq '<key>com.apple.security.app-sandbox</key><true/>'; then
    echo "Sandbox 있음"
  else
    echo "Sandbox 권한 없음"
  fi
  available="$(security find-identity -v -p codesigning 2>/dev/null | grep -c '"Apple Development:' || true)"
  echo "사용 가능한 Apple Development 인증서 수: $available"
  matches="$(pluginkit -m -v -p com.apple.widgetkit-extension -i "$id" 2>&1)"
  echo "WidgetKit 기본 조회:"
  echo "$matches" | redact
  if [[ "$matches" == *"$ext"* ]]; then echo "현재 설치 경로 일치"; else echo "현재 설치 경로 확인 불가"; fi
  echo "최근 10분 중 Winter Planner 위젯 관련 로그 (최대 25줄)"
  if output="$(/usr/bin/log show --last 10m --style compact --info --predicate '(eventMessage CONTAINS[c] "WinterPlanner.Widget" OR eventMessage CONTAINS[c] "WinterPlannerWidget" OR process == "WinterPlannerWidget") AND (process IN {"WinterPlannerWidget","chronod","widgetkitd","NotificationCenter","runningboardd","amfid","pkd","syspolicyd","widgetextensiond","extensionkitservice","lsd","sandboxd","taskgated-helper","widgethost","ControlCenter"} OR subsystem BEGINSWITH[c] "com.apple.widget")' 2>&1)"; then
    echo "$output" | grep -Ei 'WinterPlanner[.]?Widget' | tail -25 | redact
  else
    echo "로그 조회 실패"
    echo "$output" | tail -2 | redact
  fi
  echo "최근 위젯 충돌 보고서 수 (내용 제외)"
  find "$HOME/Library/Logs/DiagnosticReports" -name 'WinterPlannerWidget*.ips' -mtime -2 2>/dev/null | wc -l
}
echo "위젯 편집을 열어 Winter Planner를 검색한 뒤 닫아 주세요."
read -r -p "검사하려면 Enter 키를 누르세요. " answer || true
echo "=== Winter Planner ==="
diagnose
echo "=== 끝 ==="
echo "외부로 전송되지 않습니다. 공유 전에 개인 정보가 남아 있는지 확인하세요."
read -r -p "종료하려면 Enter 키를 누르세요. " answer || true
