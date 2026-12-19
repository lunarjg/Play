#!/bin/bash
set -eu
app="/Applications/Winter Planner.app"
if [ ! -d "$app" ]; then app="$HOME/Applications/Winter Planner.app"; fi
widget="$app/Contents/PlugIns/WinterPlannerWidget.appex"
if [ ! -x "$widget/Contents/MacOS/WinterPlannerWidget" ]; then
  echo "설치된 Winter Planner에서 위젯을 찾지 못했습니다. 새 앱을 응용 프로그램에 넣으세요."
elif ! codesign --verify --deep --strict "$app"; then
  echo "앱 또는 위젯의 서명 확인에 실패했습니다."
else
  echo "앱과 위젯 서명 확인 완료"
  if /usr/libexec/PlistBuddy -c "Print :PlannerGroup" "$widget/Contents/Info.plist" >/dev/null 2>&1; then
    echo "일정 공유 그룹 설정이 포함되어 있습니다."
  else
    echo "공유 그룹이 없는 빌드입니다. 달력과 앱 바로가기만 표시됩니다."
  fi
  matches="$(pluginkit -m -v -i io.github.lunarjg.WinterPlanner.Widget || true)"
  if [[ "$matches" == *"$widget"* ]]; then
    echo "설치한 경로에서 WidgetKit 확장의 등록을 확인했습니다."
  else
    echo "설치한 경로의 등록을 확인하지 못했습니다. 응용 프로그램에서 앱을 실행한 후 다시 확인하세요."
  fi
  echo "$matches"
fi
read -r -p "Enter 키를 눌러 종료하세요. " || true
