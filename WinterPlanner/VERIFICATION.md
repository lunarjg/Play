# 2.0.0 검증 방법

- Mac에서 bash Scripts/test.sh, bash Scripts/test-calendar.sh, bash Scripts/test-mobile-service.sh를 실행합니다. GitHub Actions의 PR 검사에서는 앱과 위젯을 서명 없이 빌드하고 격리한 앱으로 창 동작과 모바일 교환까지 검사합니다.
- 배포 소스 ZIP은 Git 체크아웃에서 python3 Scripts/package-mac.py /tmp 로 만듭니다. HEAD의 파일만 포함하며 기존 ZIP을 덮어쓰지 않습니다.
- 핫코너 실기기 확인은 Desktop mode를 켜고 클릭 통과를 끈 뒤 다른 앱 창을 두 개 이상 열어 진행합니다. 핫코너로 바탕화면을 표시하고 달력의 톱니바퀴를 눌러 설정 탭 전환과 완료를 확인합니다. 이 과정에서 다른 앱 창이 돌아오거나 별도 설정 창이 나타나면 실패입니다. 자동 검사는 macOS의 바탕화면 표시 전환을 재현하지 않습니다.
- 실제 기기에서는 기존 일정 백업 후 같은 Team으로 설치합니다. 한 주의 시작을 일요일로 바꾸고 월간·주간·시간표, 통계, Apple 일정, 클릭 통과, 고정 및 재시작 후 설정 유지를 확인합니다. ⌘J 및 WidgetKit 갤러리도 확인합니다.
- Apple 미리 알림의 테스트 목록에서 생성, 기한 수정, 반복 완료와 외부 수정 충돌을 확인합니다. 연동 해제 후에는 편집할 수 없어야 합니다.
- 테스트용 Drive 폴더에서 양쪽의 수동·자동 교환, 오프라인 수정 후 재시도, Mac에서 먼저 바꾼 항목의 거절 사유와 복원 파일을 확인합니다.

> 아래 기록은 이전 버전의 검증 자료입니다. 2.0.0 서명 및 설치 절차는 README.md를 따르세요.

# Winter Planner 1.0 · 구현 및 검증 보고서

**교재 카탈로그(1.2 개발본).** Linux x86_64의 Swift 6.3에서 Core 소스와 CoreChecks를 컴파일해 84개 검사를 통과했습니다. 이때 임시 사본에서만 Combine을 작은 대체 정의로 바꿨습니다. Node 22로 모바일 검사 20개와 배포 ZIP 검사 3개를 실행했고, Playwright Chromium에서 모바일 화면의 교재 검색·연결과 장 제목 표시를 확인했습니다. SwiftUI 편집기(Find textbook, 프로젝트·목표 편집기, XP 내역)는 Mac에서 빌드하거나 화면을 확인하지 않았습니다. Android 실기기도 미검증입니다.

1.1의 Android 연동 검증 범위는 [Android 연결 안내](Mobile/GUIDE-KO.md)와 Verification/CoreMobile.txt, MobileFiles.txt, MobileJS.txt, CalendarMobile.txt에 있습니다. 아래는 기존 Mac 기능 검증 기록입니다.

**검증 환경**은 MacBook Air M1, macOS 27.0.1, Apple Swift 6.4, macOS 27 SDK입니다. SwiftUI·AppKit·EventKit·UserNotifications·ServiceManagement·Swift Charts와 Foundation을 사용합니다. 배포 ZIP에서 꺼낸 arm64 Mach-O의 최소 OS 표기는 14.0이고 로컬 서명 검증을 통과했습니다.

## 단계별 결과

| 단계 | 구현 | 확인한 동작 | 검증이 남은 범위 |
|---|---|---|---|
| 1 · Desktop MVP | 월간 달력, 일정 CRUD, 한글 입력, 상태·색상, Desktop/Interactive 모드, 메뉴 막대, 창 프레임 저장, 선택적 방학 데이터 | 출력 창 생성, 실제 일정 제목 표시, 메뉴 항목, 창 레벨 전환, 클릭 통과 설정과 해제, 숨김·표시, 한글 일정 수정 후 저장소 재개방 | Sonoma 14 실기기, 다중 모니터 재배치, 모든 Mission Control·Stage Manager 조합 |
| 2 · Planner | 계획 선반, 드래그, 주간 보기, 주 경계 막대, 반복 및 종료일, 외부 일정 오버레이, 알림 | 선반에서 Topology and Geometry를 12월 16일에 배치하고 18일로 이동. 편집기에 Tentative와 12/18이 표시됨. Weekly로 저장해 25일 반복과 1월 1일 전체 목록 확인 | 실제 Apple 계정의 읽기·동기화·쓰기, 알림 배너 전달, 로그인 시 재실행 |
| 3 · Academic | 교재·연구 편집기, 목표와 체크리스트, XP·레벨, 타이머·수동 시간 기록, 주간 차트와 통계 | 연구 기록 90분을 연결해 3시간 목표 50%, 18 XP, 연구 분야와 당일 차트 1.5시간 확인. 500분으로 수정한 뒤 누적 100 XP와 Level 2 확인. 직전 저장본 복원으로 50%·18 XP도 복구 | 장기간에 걸친 다수 프로젝트 사용성 |
| 4 · Finalization | 로컬 파일 검증, 원자적 저장과 복구, 스키마 변환, 데이터 제한, 테스트 분리, 네이티브 배포본 | 핵심 테스트 55개, Calendar 접근 경로 5개, AppKit 창 검사 12개. 월간 배치 벤치마크와 실제 앱 프로세스의 CPU·메모리 계측 | 수시간·수일 스트레스 테스트, Developer ID 공증, 전체 Xcode에서의 빌드·Archive |

## 검증 방법

- **핵심 55개.** 윤년 2월, 4–6주 월 배치, 월요일 시작, 연말을 건너는 막대, 충돌 레인, 월말·윤일 반복, 반복 종료일, DST, 시간대 이동, 종일과 자정 종료, 연속 일정 이동, 프로젝트/체크리스트 연결 정합성, XP 중복·역산·레벨 경계, 타이머 상태 복구, JSON 왕복·버전 변환·손상 파일 보호를 검사했습니다.
- **Calendar 접근 경로 5개.** 별도 테스트 설정에서 기본 연결 해제·쓰기 해제, 오프라인 월 탐색, 편집 거부, 선택 캘린더 ID 보존, 연결 해제 뒤 쓰기 선택 초기화를 검사했습니다. 실사용 캘린더 권한을 요청하거나 일정을 변경하는 테스트는 실행하지 않았습니다.
- **창 12개.** 최종 배포 실행 파일을 복사해 검증용 번들 ID로 서명한 별도 앱을 실제 macOS 세션에서 실행했습니다. 테스트 데이터는 전용 임시 폴더를 사용했습니다. AppKit 창과 메뉴 항목, 공개 윈도우 레벨·Spaces 속성, 클릭 통과, 숨김·표시, 한글 CRUD와 재로딩은 `Verification/WindowChecks.txt`에 기록했습니다. 별도로 네이티브 화면에서 달력 드래그, 반복 설정, 목표·타이머·차트, 백업 복원과 레벨 변경을 조작했습니다.
- **빌드.** 배포 빌드는 `-O -warnings-as-errors -target arm64-apple-macosx14.0`을 사용했습니다. ZIP 압축을 푼 뒤 `codesign --verify --strict`를 다시 실행했습니다. Xcode 프로젝트의 속성 목록 구문, 소스 19개와 앱 타깃 연결, 검증 타깃 소스 6개, 양쪽 공유 스킴과 파일 경로도 확인했습니다. 별도로 macOS 15.2 SDK에서도 동일한 14.0 배포 대상으로 앱 소스 전체 타입 검사를 실행해 경고·오류 없이 통과했습니다. 이 Mac에는 전체 Xcode가 없어 빌드는 Command Line Tools로 수행했습니다.
- **초기 데이터.** 70일, 합계 34시간, 미배치 항목 4개, 보고서 확정 마감과 권장 완료일 분리, 1–6장 기존 진도에 대한 초기 XP 0을 확인했습니다. *Characteristic Classes*의 총 장 수는 재조판본의 21번 Epilogue를 포함하고 부록은 제외합니다. 목표 장은 11입니다.

## 성능

최종 실행 파일을 사용한 검증 앱을 M1 Mac에서 **15.0분** 실행했습니다. 프로세스의 사용자·시스템 누적 CPU 시간과 최대 상주 메모리(peak RSS)를 30초 간격으로 31회 읽었습니다. 창 전환과 달력 드래그를 포함한 전체 구간 평균은 CPU 한 코어의 **0.57%**, 시작 5분 후 달력을 그대로 둔 구간은 **0.376%**였습니다. 측정 중 최대 RSS는 **136.9 MiB**였습니다. RSS는 고수위 값이며 메모리 누수 여부를 단정하는 지표가 아닙니다.

릴리스 최적화로 핵심 레이아웃 계산을 별도 측정했습니다. 합성 일정 1,200개 중 120개를 주간 반복으로 설정하고 36개월을 순회해 주별 막대 23,155개를 배치했습니다. 월당 중앙값은 **19.7ms**, 95백분위수는 **22.4ms**였습니다. 이 수치는 날짜 계산·막대 배치 시간입니다. 스크롤 및 렌더링 프레임 시간은 별도로 측정하지 않았습니다.

## 보안·데이터 검토

| 대상 | 구현과 검토 결과 |
|---|---|
| 저장·동시 실행 | 사용자 Application Support 안의 전용 폴더, 단일 작성자 파일 잠금, 교체 전 검증, 직전 백업, 원자적 쓰기. 앱 강제 종료에 대비해 타이머 시작 시점을 즉시 저장합니다. 실제 전원 차단 시험은 미실시입니다. |
| JSON 가져오기 | 파일 유형·12 MiB 크기 제한·버전·날짜·시간대·열거형·텍스트 크기·중복 ID·연결 참조·장 범위·반복 확장량을 검증합니다. 잘못된 입력을 거절한 뒤 기존 상태가 유지되는지 검사했습니다. 가져오기와 복원은 교체 확인을 거칩니다. |
| 복구 | 현재 파일이 손상되면 쓰기를 차단합니다. 정상 백업을 복원할 때 기존 손상 원본을 별도 파일로 보존합니다. 크기 제한을 넘는 손상 원본 복구도 시험했습니다. |
| 네트워크·개인정보 | 앱 소스의 네트워크 요청·웹뷰·셸 실행 API 및 최종 바이너리의 의존 프레임워크를 검토했습니다. 외부 SDK·계정 서버·광고·분석 모듈을 포함하지 않습니다. 자료는 로컬 평문 JSON입니다. 사용자가 Apple 일정 편집을 선택하면 해당 캘린더 계정의 동기화 정책이 적용됩니다. |
| 시스템 접근 | 서명에 Calendar entitlement를 포함합니다. Apple Calendar는 사용자의 연결 조작 후 이벤트 권한을 요청합니다. 선택한 캘린더의 현재 표시 범위를 읽고 캘린더·항목·발생일 키로 중복을 제거합니다. 쓰기는 별도 스위치, 사용자의 저장, 쓰기 가능한 캘린더, 현재 권한 및 변경 검사로 제한합니다. |
| 테스트 격리 | 창 검증용 번들 ID·저장 폴더는 실사용 앱과 분리합니다. 핵심 테스트도 매회 임시 폴더를 만듭니다. 시험에서 만든 Jones 목표와 500분 기록은 배포 데이터에 포함되지 않습니다. |

## 알려진 제약과 개선 후보

- 바탕화면 배치는 공개 AppKit/Quartz의 윈도우 레벨과 `canJoinAllSpaces`를 사용합니다. Finder 아이콘, 바탕화면 보기, 전체 화면 Spaces, Stage Manager의 최종 배치는 시스템이 관리합니다. 조작이 어려울 때 메뉴 막대의 **Interactive Mode**로 일반 창 레벨에 복귀할 수 있습니다.
- 로컬 반복 일정의 상태 변경과 이동은 시리즈 단위입니다. 개별 회차 예외 편집과 회차별 출석·완료 통계는 향후 개선 대상입니다. Apple 외부 일정의 선택적 편집은 선택한 회차의 제목·메모로 제한합니다.
- 타이머는 경과 시간을 기록하므로 잠자기·앱 종료 중에도 시작 상태가 유지됩니다. 해당 시간을 제외하려면 먼저 일시정지하거나 저장 후 기록을 수정합니다. 달성률은 현재 기록을 따르므로 목표 또는 기록 수정으로 이전 레벨로 돌아갈 수 있습니다.
- 방학 진행 위젯은 제공된 2026–27 프리셋 기간을 사용합니다. 사용자 지정 프로젝트·목표·일정에는 방학 기간 제한이 없습니다.
- 배포 서명은 ad-hoc입니다. 다운로드 격리나 조직 보안 정책에 따라 실행이 제한될 수 있습니다. 일반 사용자 대상 배포에는 Developer ID 서명·공증과 Sonoma 기기 검증이 남아 있습니다.

## 재현과 원자료

프로젝트 폴더에서 실행합니다.

```sh
./Scripts/test.sh --benchmark
./Scripts/test-calendar.sh
./Scripts/build.sh /tmp/WinterPlanner-build
./Scripts/prepare-window-check.sh "/tmp/WinterPlanner-build/Winter Planner.app" /tmp/WinterPlanner-sample
open "/tmp/WinterPlanner-sample/Planner Verification.app"
```

마지막 명령은 로그인된 macOS 세션에서 실행합니다. 검증 앱은 전용 임시 저장소를 만들고 15분 동안 30초 간격으로 지표를 기록한 뒤 종료합니다. 출력 디렉터리는 매번 새 경로를 지정하세요. `Verification/`에 배포 검사, 핵심 및 Calendar 검사, 창 검사, 실행 CSV, 테스트 달력 화면을 포함했습니다.

기술 참고 문서

- [Apple · EventKit 접근 권한](https://developer.apple.com/documentation/eventkit/accessing-the-event-store)
- [Apple · Calendars entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.personal-information.calendars)
- [Apple · NSWindow.CollectionBehavior.canJoinAllSpaces](https://developer.apple.com/documentation/appkit/nswindow/collectionbehavior-swift.struct/canjoinallspaces)
- [Apple · SMAppService.mainApp](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp)
- [Milnor–Stasheff · 재조판본 목차](https://people.math.rochester.edu/faculty/doug/otherpapers/milnor-stasheff2.pdf#page=7)
