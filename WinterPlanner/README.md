# Winter Planner

Winter Planner는 Math Atlas와 별개로 개발합니다. Mac 앱의 시작 화면은 달력이며, 교재 카탈로그는 이 저장소에서 독립적으로 관리합니다.

Apple Silicon Mac에서 사용하는 오프라인 학업·연구 플래너. 월간 달력, 계획 목록, 학습·연구 프로젝트, 목표, 집중 타이머와 통계를 한 창에서 관리합니다. macOS 배포 대상은 14.0 이상입니다.

## macOS 위젯과 할 일

1. Apple Silicon Mac(macOS 14 이상)에서 기존 앱을 완전히 종료하고 `Build Winter Planner.command`를 실행합니다. Apple Command Line Tools를 처음 설치했다면 설치 후 다시 실행합니다.
2. Apple Development 인증서가 있으면 해당 번호를 선택해 앱과 위젯에 같은 팀의 App Group을 설정합니다. 인증서가 없거나 선택을 건너뛰면 월간 달력 및 앱 바로가기만 포함됩니다. 기본 Xcode 대상도 로컬 임시 서명을 사용하므로 제목 공유에는 위 빌드 파일을 사용하세요.
3. 생성된 Winter Planner.app을 응용 프로그램 폴더로 옮기고 그곳에서 실행합니다. 바탕화면을 우클릭한 뒤 **위젯 편집 → Winter Planner**에서 소형 또는 중형을 추가합니다. 보이지 않으면 `Check Winter Planner Widget.command`로 설치 경로와 서명, 확장 등록 상태를 확인합니다. 임시 서명은 macOS 정책에 따라 등록이 제한될 수 있습니다.
4. **Plans → Reminders → + Reminder**에서 할 일을 만듭니다. **Schedule on calendar**로 날짜를 지정합니다. 알림을 받으려면 항목의 Reminder와 **Settings → Integrations → Deliver event reminders**를 설정합니다. 반복 할 일 완료는 전체 시리즈에 적용됩니다.
5. **Settings → Integrations**에서 Apple Calendar와 Apple Reminders를 따로 연결합니다. 선택한 달력의 일정은 Calendar에, 모든 목록의 미완료 미리 알림은 Plans → Reminders에 표시됩니다. 미리 알림은 읽기 전용이며 연결을 해제하면 앱에서 사라집니다.

중형 위젯은 공유 서명이 있는 경우 오늘 일정과 미완료 할 일(날짜 미정 및 기한 경과 포함)을 각각 최대 두 건 표시합니다. 제목을 클릭하면 앱의 편집기가 열립니다. 일정과 할 일 제목·시각·식별자만 오늘과 내일에 대해 공유합니다. 메모와 Apple에서 읽은 항목은 제외합니다. 앱을 이틀 이상 닫아 두면 앱을 다시 실행해 표시 내용을 갱신하세요. 갱신 시점은 macOS가 결정합니다.

## Android와 함께 사용하기

1.1은 Android Chrome용 모바일 화면과 Google Drive 선택 연동을 포함합니다. 설치와 데이터 교환은 [Android 연결 안내](Mobile/GUIDE-KO.md)를 참고하세요. Mobile 폴더의 원본을 Apps Script에서 직접 열 때는 Code.gs, Index.html, appsscript.json 세 파일을 사용합니다.

## 설치와 첫 실행

1. 배포 파일 `WinterPlanner-Mac-1.1-arm64.zip`의 압축을 풉니다.
2. `Winter Planner.app`을 응용 프로그램 폴더로 옮긴 뒤 실행합니다. 이전 빌드가 실행 중이면 메뉴 막대의 **Quit Winter Planner**로 먼저 종료합니다.
3. **Load winter plan**은 요청한 2026–27 방학 데이터를 한 번 추가합니다. **Start empty**로 시작한 뒤 **Settings → Data**에서 불러와도 됩니다.
4. 달력의 빈 날짜 칸을 클릭하면 새 일정을 작성할 수 있습니다. 창 가장자리를 늘리면 날짜 칸도 커집니다. 작은 창에서도 일정 글자를 읽도록 필요한 경우 달력 영역을 세로 스크롤합니다.

배포본에는 로컬 ad-hoc 서명이 적용되어 있습니다. 인터넷에서 내려받은 복사본에는 macOS가 개발자 확인을 요구할 수 있습니다. 조직 관리 정책으로 실행이 제한된 경우 소스 프로젝트에서 직접 빌드할 수 있습니다. 실제 검증 환경과 배포 한계는 `VERIFICATION.md`에 있습니다.

## 내 방학 계획 사용하기

- 12월 21일부터 2월 28일까지의 방학과 첫 3주 계절학기는 기간 막대로 표시합니다. 구체적인 수업 요일·시간·휴강일은 비어 있습니다.
- 12월 31일 결과보고서 제출은 높은 우선순위의 확정 마감입니다. 12월 29일 완성 목표에는 잠정 표시가 붙습니다. MCUS는 1월 14–16일, 홈커밍은 1월 30일 잠정입니다.
- **Plan shelf**에 있는 여행, 두 스터디, 라이트닝 발표를 필요할 때 날짜로 끌어 놓습니다. 배치 직후 상태는 **Tentative**입니다. 스터디 시간이 정해지면 해당 일정을 열어 요일·시간을 설정하고 **Repeat → Weekly**를 선택합니다.
- **Projects → Study**에서 *Characteristic Classes*를 열면 완료한 1–6장과 이번 목표인 7–11장을 구분합니다. 목표 진도는 새로 공부할 5장을 분모로 계산합니다. 각 장을 완료할 때 체크 후 **Save**를 누릅니다.
- 주당 6·6·8·6·8시간은 계절학기 후인 1월 11일부터 적용할 제안입니다. 프로젝트에서 시작일과 시간을 바꿀 수 있습니다.
- **Projects → Research**에서 Jones polynomial과 positive knot 연구의 목표·아이디어·미해결 문제·진행 상태·원고 상태를 편집합니다. 방학이 끝난 뒤에도 새 프로젝트와 목표를 계속 만들 수 있습니다.

## 목표와 달성률

**Goals → + Goal**에서 이름을 정한 다음 측정 방식을 고릅니다.

| 방식 | 설정 예 | 달성률 |
|---|---|---|
| Focus time | Jones Polynomial, 목표 3시간, 이번 주 시작일과 종료일 | 같은 기간·프로젝트에서 90분이면 50%, 180분이면 100% |
| Checklist | 발표 초안 완성. 기존 일정을 선택하거나 새 항목 추가 | 3개 중 2개를 체크하면 67% |
| 교재 목표 | Projects에서 기존 완료 범위·목표 장·완료한 장 지정 | 새로 공부할 5장 중 1장을 완료하면 20% |

시간을 수정하거나 완료를 취소하면 해당 목표의 달성률도 바뀝니다.

## 교재 카탈로그

학습 프로젝트 편집기와 목표 편집기의 **Find textbook…**에서 책을 찾습니다. 제목·저자·장 제목으로 검색하고(대소문자 무시, 한글 입력 가능) 분야를 골라 범위를 좁힐 수 있습니다. 분야는 영어 이름 옆에 한국어 이름을 함께 표시합니다. 목록에는 장 수가 나오며, 목차가 없는 책은 연결할 수 없습니다.

책을 고른 뒤 목표 범위(예: 7–11장)를 정합니다. **Chapters before the goal are already finished**를 켜면 앞 장들은 완료 기록으로 남고 목표 달성률은 선택한 범위에서만 계산합니다. **Unlink**하면 연결된 장 제목이 사라집니다.

목표 편집기에서 책을 고르면 그 책에 연결된 기존 프로젝트를 사용하고, 없으면 새 학습 프로젝트를 목표와 함께 저장합니다. 카탈로그는 앱에 포함된 `Resources/catalog.json`입니다. 카탈로그를 수정한 뒤 `python3 Scripts/refresh-catalog.py`로 모바일 사본을 갱신합니다.

## 달력과 집중 기록

- **Calendar**에서 Month/Week, 앞뒤 화살표, Today를 사용합니다. 긴 일정은 주 경계에서 막대를 나눕니다. 일정 위에 포인터를 두면 전체 제목이 표시됩니다. **+N more**에서 해당 날짜의 전체 일정을 엽니다.
- 막대를 클릭해 날짜·시간·상태·카테고리·메모·반복·알림·연결 프로젝트를 수정합니다. 날짜 미정이면 **Unscheduled**로 저장합니다. 월말 31일과 윤년 2월 29일 반복은 해당 날짜가 없는 달이나 해를 건너뜁니다. 앱 내부 반복 일정의 수정·완료·이동은 시리즈 전체에 적용됩니다.
- **Focus**에서 프로젝트 또는 일정을 선택하고 **Start focus**로 시작합니다. 메뉴 막대의 Start focus는 일반 집중 기록을 시작합니다. Pause·Resume·Stop도 메뉴 막대에서 사용할 수 있습니다.
- 일시정지 또는 종료할 때 시간이 기록됩니다. 실행 중인 세션과 일시정지 상태는 앱 재시작 후에도 복구됩니다. 실행 중 종료하거나 Mac을 잠자기 상태로 두면 그동안의 경과 시간도 포함합니다.
- **Focus → Time record**로 수동 기록을 추가하거나 기존 행의 텍스트를 눌러 수정합니다. 수동 기록은 지정한 날짜에 합산합니다. 타이머 기록은 현지 자정에서 날짜별로 나눕니다.
- **Statistics**에서 기준 날짜를 고르면 일·주·월 누적 시간, 요일별 그래프, 분야·프로젝트별 시간, 주간 목표 대비 실적을 볼 수 있습니다. 완료율은 전체 기간의 등록 일정 기준이며 취소·미배치 항목은 분모에서 제외합니다.

## 바탕화면과 설정

메뉴 막대의 달력 아이콘에서 **Desktop Mode** 또는 **Interactive Mode**를 선택합니다. Desktop Mode는 일반 창 아래에 배치하고 여러 Spaces에 참여합니다. 창을 옮기거나 크기를 조절하려면 Interactive Mode가 편리합니다. **Settings → General → Click through**가 켜져 있으면 클릭이 뒤쪽 창으로 전달됩니다. Dock에서 Winter Planner를 클릭하거나 **⌘Tab**으로 앱을 선택하면 일반 창으로 돌아와 앞에 표시됩니다. 다른 앱을 선택하면 그 앱이 앞으로 옵니다. 클릭 통과가 꺼져 있으면 바탕화면의 플래너 창을 직접 클릭해도 됩니다. 앱이 활성화된 상태에서는 **⌘I**로도 Interactive Mode에 복귀합니다. 이전 버전에서는 메뉴 막대의 달력 아이콘에서 **Interactive Mode**를 선택하세요. 배경 투명도, 글자 크기, 일정 행 수와 카테고리별 색상도 여기서 설정합니다. 개별 일정의 색상은 일정 편집기에서 바꿀 수 있습니다.

**Settings → Integrations**에서 로그인 실행, 로컬 알림, Apple Calendar 연결을 각각 선택합니다. macOS가 로그인 항목 승인을 요구하면 시스템 설정에서도 승인합니다. 이벤트 알림은 각 일정에서 시점을 정하고 **Deliver event reminders**를 켭니다. 최대 120일 범위에서 가까운 60건을 예약하며 앱을 실행하거나 일정이 바뀌거나 날짜가 넘어갈 때 갱신합니다. 종일 일정에서 시작 시각은 현지 자정입니다.

Apple Calendar를 연결하면 시스템 동의창을 거친 뒤 표시할 캘린더를 직접 선택합니다. 달력 아이콘이 붙은 외부 일정은 표시 기간에만 읽습니다. **Allow editing Apple event titles and notes**를 켜고 외부 일정에서 **Save this occurrence**를 눌러야 제목·메모를 Apple Calendar에 기록합니다. 공유 캘린더는 해당 계정의 동기화·공유 설정을 따릅니다. 앱 자체 데이터의 JSON 백업에는 외부 일정이 포함되지 않습니다.

## 저장, 백업, 복원

저장 위치는 `~/Library/Application Support/WinterPlanner/`입니다. `planner.json`은 현재 상태, `previous.json`은 직전 저장본입니다. 저장 버튼과 타이머 동작마다 임시 파일을 거쳐 원자적으로 교체합니다. 편집기에서 저장하기 전의 초안은 창을 닫으면 사라집니다. 창 위치·표시 환경설정·캘린더 권한 선택은 macOS 환경설정에 별도로 보관됩니다.

**Settings → Data → Export JSON backup**으로 독립 백업을 만듭니다. **Import JSON**은 유효성을 확인한 다음 현재 플래너 전체를 교체합니다. 직전 저장본도 같은 화면에서 복원할 수 있습니다. 기본 파일이 손상되면 쓰기를 중지하고 복원 시 손상된 원본을 별도로 보존합니다. JSON은 평문이므로 연구 노트가 포함된 백업의 보관 위치를 직접 선택하세요.

## 소스에서 빌드

Xcode에서 `WinterPlanner.xcodeproj`를 열어 **WinterPlanner → My Mac → Run**을 선택합니다. **CoreChecks** 스킴을 실행하면 독립 검증 프로그램이 테스트 결과를 출력합니다. 터미널에서는 Apple Command Line Tools만으로도 프로젝트 루트에서 실행할 수 있습니다.

```sh
./Scripts/build.sh /tmp/WinterPlanner-build
./Scripts/test.sh
open "/tmp/WinterPlanner-build/Winter Planner.app"
```

소스는 `Sources/Core`의 데이터·날짜·진도 계산, `Calendar`의 달력 및 편집, `Academic`의 학업·연구·목표, `Integration`의 시스템 연결, `App`의 창·메뉴·설정으로 구성됩니다. 파일 목록을 바꾼 뒤에는 `python3 Scripts/project.py`로 Xcode 프로젝트를 갱신할 수 있습니다.
