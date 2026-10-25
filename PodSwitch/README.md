# PodSwitch — 안드로이드에서 AirPods 자동 연결 · 자동 전환

갤럭시(안드로이드 12 이상)에서 AirPods를 아이폰처럼 쓰기 위한 앱이에요.

| 기능 | 동작 |
|---|---|
| 케이스 열면 자동 연결 | 휴대폰 옆에서 케이스 덮개를 열면 바로 연결 |
| 착용하면 자동 연결 | 귀에 꽂았을 때 다른 기기가 쓰는 중이 아니면 연결 |
| 재생하면 가져오기 | 아이패드·맥에 연결된 AirPods를 끼고 휴대폰에서 재생을 누르면 휴대폰으로 가져옴 (잠깐 일시정지 → 연결 → 이어서 재생) |
| 전화 오면 가져오기 | 전화가 오거나 통화를 시작하면 휴대폰으로 가져옴 |
| 소리 없으면 놓아주기 | 휴대폰에서 정해진 시간(기본 5분) 동안 소리가 없으면 연결을 끊어서 아이폰·아이패드·맥이 가져갈 수 있게 함 |
| 상태 알림 | 좌/우/케이스 배터리, 착용 여부, 덮개 상태, 연결/놓아주기 버튼 |

## 동작 원리

1. AirPods가 계속 내보내는 BLE 신호(Apple proximity pairing 메시지)를 읽어서 덮개 열림, 착용, 배터리, 그리고 **AirPods가 지금 다른 기기에서 음악·통화 중인지**를 알아내요.
2. 휴대폰의 재생·통화 상태와 합쳐서 언제 연결하고 언제 놓아줄지 정해요 (`core/SwitchPolicy.kt`).
3. 실제 연결과 해제는 **Shizuku**를 통해 ADB(shell) 권한으로 실행해요 (`bt/PrivilegedBtService.kt`).
   안드로이드는 블루투스 기기를 연결·해제하는 API(`BLUETOOTH_PRIVILEGED`)를 시스템 앱에만 허용해서, 일반 앱만으로는 불가능해요.
   Shizuku가 꺼져 있으면 연결이 필요한 순간에 **"탭해서 연결" 알림**을 띄워요.

## 설치

1. GitHub 저장소의 **Actions → PodSwitch APK →** 최신 실행 → **Artifacts**에서 `PodSwitch-apk`를 받아 압축을 풀고 `app-debug.apk`를 설치해요.
   (직접 빌드: `cd PodSwitch && ./gradlew assembleDebug`)
2. **Shizuku** 설치 ([Play 스토어](https://play.google.com/store/apps/details?id=moe.shizuku.privileged.api) / [GitHub](https://github.com/RikkaApps/Shizuku/releases))
3. 갤럭시에서 Shizuku 시작:
   - 설정 → 휴대전화 정보 → 소프트웨어 정보 → **빌드번호 7번 탭** (개발자 옵션 켜기)
   - 설정 → 개발자 옵션 → **무선 디버깅** 켜기 (와이파이 연결 필요)
   - Shizuku 앱 → "무선 디버깅으로 시작" → 페어링 안내를 따라하기
   - 무선 디버깅이 켜지지 않으면 설정 → 보안 및 개인정보 보호 → **자동 차단(Auto Blocker)**을 꺼 보세요.
   - ⚠️ 휴대폰을 재부팅하면 Shizuku를 다시 시작해야 해요 (루팅한 폰은 자동).
4. PodSwitch 앱에서 위에서부터 차례대로:
   - 블루투스·알림 권한 허용 → Shizuku 권한 허용 → 배터리 최적화 제외 → 내 AirPods 선택 → **백그라운드 서비스 켜기**
5. AirPods를 한 번 연결한 채로 휴대폰 옆에 두면 "내 AirPods 모델 인식" 기록이 떠요. 그 뒤부터 남의 AirPods 신호는 무시해요.
6. 갤럭시 설정 → 배터리 → 백그라운드 사용 한도 → **"절전 예외 앱"**에 PodSwitch를 추가하세요 (One UI가 서비스를 끄지 않도록).

### 아이폰 쪽 설정

아이폰 설정 → 블루투스 → AirPods (i) → **이 iPhone에 연결: 자동으로**. 그래야 PodSwitch가 놓아준 AirPods를 아이폰·맥이 알아서 가져가요.

## 한계 (솔직하게)

- **아이폰끼리의 자동 전환을 100% 똑같이 따라 하지는 못해요.** 애플 기기끼리는 AirPods에 동시에 연결된 채로 iCloud와 AirPods 전용 프로토콜(AAP)로 "누가 소리를 낼지"를 주고받아요. PodSwitch는 **연결하고 끊는 방식**으로 비슷한 효과를 내요. 그래서 전환할 때 1~3초 정도 걸려요.
- 진짜 동시 연결 방식의 전환(Apple 표현으로 "TiPi")은 AAP 연결과 휴대폰 블루투스 제조사 ID 위조가 필요해서 현재는 루팅 + [LibrePods](https://github.com/librepods-org/librepods)로만 가능해요.
- 놓아준 뒤 AirPods가 스스로 휴대폰에 다시 붙는 경우가 있어요. 그럴 땐 놓아주기 시간을 늘리거나 끄세요.
- 덮개·착용 감지는 AirPods가 BLE 신호를 보낼 때만 동작해요. 화면이 꺼져 있으면 저전력 스캔이라 반응이 몇 초 늦을 수 있어요.
- 갤럭시 기기에서 직접 테스트하지 못한 상태로 만든 첫 버전이에요. 앱 아래쪽 **기록**에 무엇이 실패했는지 남으니, 문제가 있으면 그 내용을 알려 주세요.

## 코드 구조

```
app/src/main/java/io/github/lunarjg/podswitch/
├── ble/ProximityParser.kt      AirPods BLE 광고 해석 (배터리·착용·덮개·사용 상태)
├── core/SwitchPolicy.kt        언제 연결/놓아줄지 결정 (안드로이드 의존성 없음, 단위 테스트 있음)
├── core/PodSwitchService.kt    포그라운드 서비스: BLE 스캔, 재생·통화 감지, 알림
├── bt/PrivilegedBtService.kt   Shizuku 프로세스(shell 권한)에서 connect/disconnect 실행
├── bt/Connectors.kt            Shizuku → 직접 호출 순서로 시도
└── ui/MainActivity.kt          설정 화면
```
