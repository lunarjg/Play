# LibrePods + Shizuku

[LibrePods](https://github.com/librepods-org/librepods) (GPLv3)에 **Shizuku**를 붙여서, 루팅하지 않은 폰에서도 AirPods 오디오 연결·해제와 자동 전환(takeover)이 동작하게 만든 빌드예요.
원본: upstream `89356c0` (android/ 폴더). 라이선스는 원본과 같은 GPLv3이고 `LICENSE`에 있어요.

## 원본과 달라진 점

| | 원본 (루팅 없음) | 이 빌드 + Shizuku |
|---|---|---|
| 오디오 연결/해제 (`connectAudio` / `disconnectAudio`) | `BLUETOOTH_PRIVILEGED`가 없어 동작 안 함 | Shizuku(shell 권한)로 A2DP·HFP 연결 정책 변경 + 연결 |
| 자동 전환 (takeover) | AAP 연결 상태에서 "vendor ID가 Apple이 아님"으로 바로 종료 | AirPods 상태(BLE)와 설정에 따라 Shizuku로 오디오를 휴대폰으로 가져옴 |
| 다른 기기가 가져간 뒤 | 배터리 업데이트마다 다시 연결 시도 | 다른 기기가 가져갔거나 직접 놓아준 경우 다시 뺏지 않음 |
| 휴대폰 소리가 없으면 놓아주기 | 없음 | **새 기능**: 5분 동안 소리가 없으면 오디오 연결을 끊어 아이폰·맥이 가져가게 함. 휴대폰에서 다시 재생하면 되찾아 옴 |
| 귀에서 빼면 연결 끊기 | 루팅 필요 (설정이 숨겨짐) | Shizuku가 있으면 설정이 보임 |
| 사용자 요청 연결 끊기 | 루팅 필요 | Shizuku로 동작 |

설정 → 앱 설정 맨 위에 **Shizuku 설정 (루팅 없이)** 도우미가 생겨요. 설치 → 개발자 옵션 → 무선 디버깅 → Shizuku 시작 → 권한 허용 순서로, 다음에 할 단계만 눌러지고 끝난 단계에는 ✓가 붙어요. 다 끝나면 "Shizuku 연결됨"과 놓아주기 설정만 남아요.

한 번 설정한 뒤 재부팅 등으로 Shizuku가 꺼지면 **"Shizuku를 다시 시작하세요" 알림**이 떠요. 탭하면 Shizuku가 열리니 시작만 누르면 돼요.

바뀐 코드:
- `app/src/main/java/me/kavishdevar/librepods/shizuku/` — Shizuku 사용자 서비스와 연결 관리 (새 파일)
- `app/src/main/aidl/me/kavishdevar/librepods/shizuku/IPrivilegedBluetooth.aidl` (새 파일)
- `presentation/components/ShizukuSettings.kt` — 설정 도우미와 Shizuku 항목 (새 파일)
- `shizuku/ShizukuSetup.kt`, `shizuku/ShizukuReminder.kt` — 설정 단계 확인, 재부팅 후 알림 (새 파일)
- `services/AirPodsService.kt` — connectAudio/disconnectAudio/takeOver/놓아주기
- `AppSettingsScreen.kt`, `AirPodsViewModel.kt`, `AndroidManifest.xml`, `build.gradle.kts`, 문자열

## 설치

1. **원래 LibrePods(Play 스토어판이나 GitHub판)를 삭제**해요. 서명이 달라서 덮어 설치가 안 돼요. 앱 설정이 초기화되니, 고급 기능은 설치 후 구매 화면에서 다시 풀어 주세요.
2. GitHub **Actions → LibrePods Shizuku APK →** 최신 실행 → Artifacts의 `LibrePods-Shizuku-apk`를 받아 압축을 풀고 설치해요.
3. LibrePods → 앱 설정 → **Shizuku 설정 (루팅 없이)** 도우미를 위에서부터 따라 해요 (Shizuku 설치부터 권한 허용까지).
4. 같은 화면의 자동 전환 설정을 켜요:
   - **AirPods 상태에 따른 자동 연결**: 대기 / 연결 안 됨 (음악·통화 중일 때도 뺏으려면 그것도 켜기)
   - **휴대폰 상태에 따른 자동 연결**: 미디어 재생 시작, 전화 수신
   - 원하면 **휴대폰 소리가 없으면 AirPods 놓아주기**
5. 아이폰: 설정 → 블루투스 → AirPods → **이 iPhone에 연결: 자동으로**

## 한계

- AirPods 상태(착용, 다른 기기에서 재생 중인지)는 LibrePods가 AirPods와 AAP 연결을 한 번 이상 해서 키를 받아 와야 읽을 수 있어요. 앱 설정에 "앱 맞춤 설정을 사용하려면 먼저 AirPods를 한 번 연결하세요"가 보이면 아직 연결된 적이 없는 거예요.
- 애플 기기끼리처럼 AirPods가 두 기기에 동시에 붙은 채로 소리만 넘기는 방식(Apple 기기처럼 동작)은 여전히 루팅 + Xposed가 필요해요. 이 빌드는 오디오 연결을 붙였다 끊는 방식이라 전환에 1~3초가 걸려요.
- 실제 기기에서 아직 테스트하지 않은 빌드예요. 동작하지 않으면 앱 설정 → 문제 해결의 로그를 보내 주세요.

## 빌드

```
cd LibrePods-Shizuku/android
./gradlew assembleFossRelease   # JDK 21, Android SDK, NDK 30.0.14904198 필요
```
