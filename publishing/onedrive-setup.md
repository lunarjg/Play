# OneDrive 연동 준비 (Microsoft 앱 등록) 👤

앱의 OneDrive 기능은 Microsoft에 앱을 등록해 받은 **애플리케이션(클라이언트) ID**가 있어야 켜집니다.
ID가 비어 있으면 앱에서 OneDrive 항목이 보이지 않습니다. 클라이언트 ID는 비밀값이 아니므로 저장소에 그대로 넣습니다.

## 1. 앱 등록 (약 5분, 무료)
1. https://entra.microsoft.com 에 개발자 Microsoft 계정으로 로그인 → **ID → 애플리케이션 → 앱 등록 → 새 등록**
   (Entra 테넌트가 없으면 Azure 무료 계정 가입(전화·카드 확인이 필요할 수 있음)으로 'Default Directory'가 생깁니다.)
2. 입력
   - 이름: **`Note Viewer`** (사용자의 Microsoft 계정 '앱 및 서비스'에 이 이름으로 보이며, 앱 안의 안내도 이 이름을 씁니다)
   - 지원되는 계정 유형: **모든 조직 디렉터리의 계정 및 개인 Microsoft 계정**
   - 리디렉션 URI: 플랫폼 **공용 클라이언트/네이티브(모바일 및 데스크톱)**, 값 **`io.github.lunarjg.noteviewer://onedrive/auth`**
3. **등록** → 개요 화면의 **애플리케이션(클라이언트) ID**(예: `1a2b3c4d-…`)를 복사
4. **API 사용 권한**: 기본으로 있는 `Microsoft Graph → User.Read` 옆에 **권한 추가 → Microsoft Graph → 위임된 권한 → `Files.Read`, `offline_access`** 추가 (관리자 동의는 필요 없음)
5. **브랜딩 및 속성**: 홈페이지 `https://lunarjg.github.io/noteviewer/`, 개인정보처리방침 `https://lunarjg.github.io/noteviewer/privacy.html`, 서비스 약관(있으면) 입력, 로고(선택)
6. 클라이언트 비밀(Secret)과 인증서는 **만들지 않습니다** (공용 클라이언트라 쓰지 않음)

## 2. 앱에 넣기
- 복사한 ID를 Claude에게 알려 주거나, `android/app/build.gradle`의 `resValue 'string', 'ms_client_id', ''`에 직접 넣고 push 하면 CI가 OneDrive가 켜진 APK/AAB를 만듭니다.

## 3. 회사·학교 계정 (선택, 나중에)
- 개인 계정(outlook.com, hotmail.com 등)은 위 설정만으로 됩니다.
- 회사·학교 계정은 기본 설정의 조직에서 "확인되지 않은 게시자"의 새 앱에 사용자가 동의할 수 없어서 **대부분 동의 단계에서 막힙니다**. 풀려면 **게시자 확인(Publisher verification)**이 필요한데:
  - 개인 Microsoft 계정으로 등록한 앱은 확인할 수 없고, **회사 계정이 있는 Entra 테넌트**에서 등록해야 합니다.
  - 직접 소유한 도메인(DNS로 확인, `*.onmicrosoft.com`이나 `github.io`는 안 됨)이 게시자 도메인이어야 합니다.
  - 그 도메인 이메일로 만든 Microsoft 파트너 센터 계정(무료)의 파트너 ID를 앱 등록 → 브랜딩 및 속성 → **게시자 확인**에 넣습니다.
  - 그 전까지는 개인 계정(outlook.com 등) 위주로 안내하는 것이 맞습니다.
- 조직 관리자가 사용자 동의를 막아 둔 학교·회사는 게시자 확인과 별개로 관리자 승인이 필요합니다(앱이 할 수 있는 일은 없음).

## 4. Play 심사용
- 새 Microsoft 계정(2단계 인증 끄기)을 만들어 OneDrive에 `GoodNotes` 폴더와 예시 PDF 몇 개를 올리고, Play Console → 앱 액세스 권한 안내에 계정과 방법을 적습니다([`play-console.md`](play-console.md)).
