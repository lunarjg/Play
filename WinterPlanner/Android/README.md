# Winter Planner Android 1.0.0

Android 8 이상과 최신 Android System WebView가 필요합니다. 서명한 APK를 휴대폰에서 열어 설치하세요. 설치 출처 허용이 필요하면 사용한 파일 앱에만 허용하고 설치 후 해제하세요. APK에는 달력·집중·목표·교재 화면이 포함됩니다. Mac 2.8.5에서 사용하던 자료와 모바일 교환 형식을 유지합니다.

## 먼저 일정만 확인하기

1. Mac에서 Winter Planner → 설정 → Android → **Export mobile snapshot…**으로 JSON 파일을 저장합니다. 전체 백업 파일은 사용할 수 없습니다.
2. 휴대폰으로 옮긴 뒤 앱의 **연결 → Mac 일정 또는 세션 열기**에서 선택합니다. 달력에 표시된 점은 해당 날짜에 일정이 있다는 뜻입니다.
3. 휴대폰에서 일정을 추가하고 완료·재개할 수 있습니다. **연결 → Android 변경 파일 저장**으로 내보내고 Mac 설정 → Android → **Import Android changes…**로 받습니다. Mac에서 다시 내보낸 최신 일정을 휴대폰에 열면 확인된 편집이 대기열에서 사라집니다.

## 자동 연동 시작하기

1. 이미 연결한 Winter Planner Sync 폴더가 있으면 그대로 쓰고 2단계로 갑니다. 새로 연결할 때만 시작 ZIP을 Mac에서 풀어 **Winter Planner Sync** 폴더를 본인 Google Drive에 넣으세요. 두 JSON 파일이 있어야 합니다. **기존 파일에 빈 파일을 덮어쓰지 마세요.** 공유 폴더는 다른 사람과 공유하지 마세요.
2. Mac에서 폴더를 오프라인 사용 가능으로 설정합니다. 설정 → Android → **Connect Google Drive folder…**에서 폴더를 지정합니다. **Sync now**를 누르고 **Auto-sync**를 켭니다. Drive 업로드가 끝날 때까지 기다립니다.
3. 휴대폰에서 같은 계정의 Drive에 로그인합니다. 앱의 연결 화면에서 ① **WinterPlanner-Mac.json**, ② **WinterPlanner-Android.json**을 순서대로 고릅니다. 시스템 파일 선택기에서 Drive의 같은 폴더를 여세요. 다운로드한 사본을 고르면 자동으로 갱신되지 않습니다.
4. **지금 동기화**를 누르고 **앱이 열려 있는 동안 자동 동기화**를 켭니다. Mac은 실행 중 30초마다, Android는 화면이 보일 때 편집 직후와 매분 확인합니다. Drive가 전송하는 시간은 별도입니다. 전송을 마치려면 Mac에서 변경을 처리하고 휴대폰에서 다시 확인해 대기 건수가 0이 되는지 보세요.
5. 파일 공급자가 지속 권한이나 쓰기를 지원하지 않으면 위 수동 교환을 사용하세요. 폴더 연결 해제는 기존 편집을 지우지 않습니다. 기기를 바꾸거나 앱을 지우기 전 **세션 백업**을 저장하세요.

## 범위

- Mac에서 내보낸 기간의 종일·시간 지정·반복·여러 날 일정과 미정 계획을 조회합니다. 휴대폰 추가는 종일 일정과 날짜 미정 계획을 지원합니다. 기존 항목은 완료·재개할 수 있고 반복 일정의 상태 변경은 전체 시리즈에 적용됩니다. 제목·시간 변경 및 삭제는 Mac에서 합니다.
- Apple 캘린더 등에서 표시만 하는 외부 일정은 Mac에서 내 일정으로 복제한 뒤 연동합니다. 삼성 캘린더 자체에 기록하지 않습니다.
- Mac 한 대와 Android 한 대 기준입니다. 기존 웹 앱과 같은 변경 파일에 동시에 쓰지 마세요. 한쪽에서 보류 중인 변경을 먼저 처리하세요. 충돌 시 Mac의 처리 결과를 확인하고 필요하면 거절된 변경을 저장하세요.
- 데이터는 기기 내부와 사용자가 고른 파일에 보관합니다. 공유 JSON은 평문입니다. 파일별 최대 12 MiB, 대기 편집 최대 1,000개입니다. 앱 자체는 인터넷 권한을 요청하지 않습니다. Drive 전송은 선택한 파일 공급자가 처리합니다.

## 빌드와 테스트

Android 폴더에서 JDK 17 이상, Android SDK Platform 35, Build Tools 35.0.0, Python 3, zip을 사용합니다. 저장소 밖의 개인 키 저장소와 비밀번호를 환경 변수 KEYSTORE, STORE_PASSWORD로 지정하고 ANDROID_HOME을 지정한 뒤 ./build.sh 를 실행합니다. 같은 앱을 업데이트하려면 같은 서명 키와 더 높은 versionCode가 필요합니다.

Python Playwright와 Chromium을 설치하고 아래 명령을 사용합니다. 두 번째 인수는 Mac의 실제 일정 병합 코드를 호출하는 선택적 테스트 도구입니다.

```sh
swiftc -parse-as-library ../Sources/Core/*.swift RoundTrip.swift -o /tmp/wp-roundtrip
python3 test.py WinterPlanner.apk /tmp/wp-roundtrip
```
