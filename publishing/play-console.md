# Play Console 제출 안내 — 화면별로 그대로 따라 하기

아래 순서대로 진행하면 됩니다. 👤 표시는 본인만 할 수 있는 일(계정·결제·비밀값)입니다.

---

## 0. 미리 준비 👤
| 준비물 | 방법 | 비고 |
|---|---|---|
| Play 개발자 계정 | [play.google.com/console/signup](https://play.google.com/console/signup) → 개인 → 25달러 결제 → 신분증 인증 | 인증에 며칠 걸릴 수 있음 |
| 공개 연락처 이메일 | ✅ `jgbusiness0123@gmail.com` | 개인정보처리방침·홈페이지에 반영됨 |
| 개인정보처리방침 공개 URL | ✅ https://lunarjg.github.io/noteviewer/privacy.html (홈페이지 https://lunarjg.github.io/noteviewer/) | Play·Google Cloud 둘 다 사용 |
| 업로드 키 | ✅ 생성됨 → 전달받은 `GitHub-Secrets-노트뷰어.txt`대로 4개 값을 GitHub **Settings → Secrets → Actions**에 등록 👤 | ✅ 등록됨. push 하면 Actions가 `apk` 브랜치에 `NoteViewer.aab`를 올림 |
| 심사용 Google 계정 | 새 Gmail 하나 → 드라이브에 `GoodNotes` 폴더 + 샘플 PDF 몇 개 (인증 전에는 연결할 때 ‘확인되지 않은 앱’ 경고가 뜸) | 심사자가 드라이브 연결을 시험할 때 사용 |
| 테스터 12명 | 지인 Gmail 12개 이상 | 개인 계정의 신규 앱은 비공개 테스트 14일이 필수 |

---

## 1. 앱 만들기 (홈 → 앱 만들기)
| 항목 | 입력 |
|---|---|
| 앱 이름 | `노트 뷰어` |
| 기본 언어 | 한국어 – ko-KR |
| 앱 또는 게임 | 앱 |
| 무료 또는 유료 | 무료 |
| 선언 | 개발자 프로그램 정책 ✔, 미국 수출법 ✔ |

---

## 2. 앱 설정 (대시보드 → "앱 설정" 할 일 목록)

### 개인정보처리방침
- `https://lunarjg.github.io/noteviewer/privacy.html`

### 앱 액세스 권한
- **"일부 기능이 제한됨"** 선택 → 안내 추가:
  - 이름: `Google 드라이브 연결`
  - 사용자 이름 / 비밀번호: 0번의 심사용 Google 계정
  - 안내:
    ```
    앱을 처음 열면 로그인 없이 '샘플 노트' 폴더로 모든 보기 기능(이어 읽기, 페이지 넘기기, 썸네일, 추출)을 확인할 수 있습니다.
    드라이브 동기화는 설정 → 연결 → 위 Google 계정 선택 → 'GoodNotes' 폴더를 고르면 됩니다.
    The app opens with a 'Sample notes' folder that shows every viewing feature without signing in.
    To test Drive sync: Settings → Connect → choose the Google account above → pick the 'GoodNotes' folder.
    Pro 기능 시험: GitHub, 다른 클라우드, 노트 폴더 추가, Word·한글 문서는 인앱 구매 '노트 뷰어 Pro' 기능입니다. 아래 프로모션 코드 중 아직 쓰지 않은 하나를 앱의 설정 → 노트 뷰어 Pro → '프로모션 코드 사용'(Google Play 코드 입력 화면이 열림) 또는 Play 스토어 → 프로필 → 결제 및 정기 결제 → 코드 사용에 넣고 앱으로 돌아오면 무료로 켜집니다(코드마다 한 번만 쓸 수 있어 여러 개를 드립니다): <코드1> <코드2> <코드3> <코드4> <코드5>
    Pro features: GitHub, other clouds, more folders and Word/Hangul files are 'Note Viewer Pro' (in-app purchase). Redeem one unused promo code below: in the app, Settings → Note Viewer Pro → 'Redeem a promo code' (opens Google Play's redeem screen), or in the Play Store (Profile → Payments & subscriptions → Redeem code), then return to the app. Each code works once, so there are several: <code1> <code2> <code3> <code4> <code5>
    GitHub(로그인 없음, Pro): 설정 → GitHub → 'GitHub 저장소 추가' → github.com/lunarjg/noteviewer-samples 붙여 넣기.
    GitHub (no sign-in): Settings → GitHub → 'Add a GitHub repository' → paste github.com/lunarjg/noteviewer-samples.
    ```
  - 👤 **프로모션 코드**: 심사자는 자기 기기의 Play 계정으로 결제하므로(앱에서 고른 Google 계정이 아님) 라이선스 테스터로는 부족합니다. Play로 수익 창출 → 프로모션 → **프로모션 코드**에서 `pro`용 코드를 **5개 이상** 만들어 위 자리에 넣으세요. 일회성 상품 코드는 **한 번만** 쓸 수 있어, 심사자가 여러 명이거나 다시 심사할 때 남은 코드가 필요합니다. 심사가 끝날 때마다 쓴 코드를 빼고 새 코드로 채우세요. 앱은 다시 열릴 때 Google Play에 물어 코드로 받은 Pro를 켭니다.
  - 👤 **OneDrive** (`ms_client_id`를 넣은 빌드를 올릴 때만; 비어 있으면 앱에 OneDrive가 보이지 않으니 이 항목도 넣지 마세요): 앱 액세스 권한에 안내를 **하나 더** 추가하세요.
    - 이름 `OneDrive 연결`, 사용자 이름/비밀번호 = 심사용 Microsoft 계정
    - 안내: `설정 → 다른 클라우드 연결 → Microsoft OneDrive → 이 Microsoft 계정으로 로그인 → 'GoodNotes' 폴더 선택 / Settings → Connect another cloud → Microsoft OneDrive → sign in with this Microsoft account → choose the 'GoodNotes' folder.`
    - 계정 준비: 새 Microsoft 계정(outlook.com)을 만들어 OneDrive에 `GoodNotes` 폴더와 예시 PDF 몇 개를 올립니다. 새 계정은 기본이 '암호 없음'이므로 account.microsoft.com → 보안 → 고급 보안 옵션에서 **암호를 추가**하고, 2단계 인증과 '암호 없는 계정'을 끄고, 패스키·Authenticator를 제거한 뒤, 다른 기기·브라우저에서 암호만으로 로그인되는지 확인하세요.
    - 앱의 Microsoft 등록 방법은 [`onedrive-setup.md`](onedrive-setup.md).
  - 👤 **Dropbox** (`dropbox_app_key`를 넣은 빌드만): 같은 방식으로 안내를 하나 더(이름 `Dropbox 연결`, 심사용 Dropbox 계정, 2단계 인증 끔). 등록 방법은 [`cloud-setup.md`](cloud-setup.md).
  - **네이버 MYBOX·WebDAV**는 등록 없이 항상 보이는 Pro 기능입니다. 심사자가 시험할 수 있게 **둘 다 심사 자격 정보를 넣으세요(필수로 취급)**:
    - MYBOX: 심사용 네이버 계정의 MYBOX에서 개인 액세스 토큰(180일)을 만들어, 안내에 `설정 → 다른 클라우드 연결 → 네이버 MYBOX → 아래 토큰 붙여 넣기 → 'GoodNotes' 폴더` 와 토큰을 적습니다.
    - WebDAV: 무료 Koofr(https://app.koofr.net/dav/Koofr/) 같은 서비스에 심사용 계정과 앱 비밀번호를 만들어 주소·사용자 이름·앱 비밀번호를 적습니다.
    - 항상 보이는 기능이라 심사자가 시험하지 못하면 거절될 수 있습니다. MYBOX는 심사용 네이버 계정에서 만든 토큰(최대 180일 — 갱신 알림을 걸어 두세요)을 넣으면 됩니다(실제 계정의 아이디·비밀번호 공유는 MYBOX 약관상 피하세요).
  - ✅ GitHub 예시 저장소 `lunarjg/noteviewer-samples`(공개, PDF 3개) 준비됨. 👤 선택: 저장소의 Releases에서 릴리스를 하나 만들고 PDF(예: `vocabulary.pdf`)를 첨부하면 심사자가 릴리스 기능까지 볼 수 있습니다.
  - 심사 계정은 2단계 인증을 끄세요. 드라이브 권한 인증 전이면 심사 안내에 ‘확인되지 않은 앱’ 경고에서 ‘고급 → 노트 뷰어(으)로 이동’을 누르라고 적어 두세요.

### 광고
- **아니요, 앱에 광고가 없습니다**

### 콘텐츠 등급 (IARC 설문)
- 이메일: 연락처 이메일 / 카테고리: **유틸리티, 생산성, 커뮤니케이션 또는 기타**
- 폭력·성적 콘텐츠·언어·약물·도박 등 **모든 질문 "아니요"**
- 사용자 간 상호작용 / 콘텐츠 공유: **아니요**, 사용자 위치 공유: **아니요**, 디지털 상품 구매: **예** (0.30.0부터 인앱 구매 ‘노트 뷰어 Pro’. 이미 답했다면 설문을 다시 제출)
- 예상 결과: 전체이용가 (IARC 3+)

### 타겟층 및 콘텐츠
- 타겟 연령: **13–15세, 16–17세, 18세 이상** (13세 미만 선택하지 않음)
- 앱이 어린이의 관심을 끌 수 있나요? **아니요**

### 뉴스 앱
- **아니요**

### 데이터 보안
- [`data-safety.md`](data-safety.md)의 답변

### 정부 앱 / 금융 기능 / 건강
- 정부 앱 **아니요**, 금융 기능 **해당 없음**, 건강 **해당 없음**

### 광고 ID
- **아니요** (광고 ID를 쓰지 않음, `AD_ID` 권한 없음)

### 권한 관련 선언이 뜨는 경우
- 앱 권한: 인터넷, 네트워크 상태, 알림(Android 13+), 부팅 후 예약 작업(WorkManager의 `RECEIVE_BOOT_COMPLETED`, `WAKE_LOCK`)
- 계정 선택(다른 Google 계정 추가)은 시스템 계정 선택 화면(`AccountManager.newChooseAccountIntent`)을 써서 `GET_ACCOUNTS` 권한이 필요 없습니다. 홈 화면 위젯은 별도 권한이 없습니다.
- 사진·동영상, 위치, 연락처, SMS, 통화 기록, 전체 파일 접근, **포그라운드 서비스: 없음** → 별도 선언 불필요

---

## 3. 스토어 등록정보 (성장 → 스토어 등록정보)
- 기본 등록정보: [`store-listing.md`](store-listing.md)의 **한국어**
- 번역 추가: English(en-US), 日本語(ja-JP), 简体中文(zh-CN), Español(es-ES) — 같은 파일
- 그래픽: 아이콘 `goodnotes-viewer/icons/icon-512.png`, 그래픽 이미지 `assets/feature-graphic-*.png`, 휴대폰 스크린샷 `assets/phone-*/1~6`
- **스토어 설정**: 앱 카테고리 **생산성**, 태그(최대 5개) 예: `PDF 리더`, `노트 필기`, `생산성`, 연락처 이메일 `jgbusiness0123@gmail.com`, 웹사이트 `https://lunarjg.github.io/noteviewer/`

---

## 4. 테스트 → 출시

### ① 내부 테스트 (바로 가능)
1. 테스트 및 출시 → 테스트 → **내부 테스트** → 새 버전 만들기
2. **Play 앱 서명**: "Google에서 생성한 앱 서명 키 사용"
3. App bundle: 저장소 `apk` 브랜치의 `NoteViewer.aab` 업로드 (올리기 전에 커밋 메시지 ‘NoteViewer APK from <커밋>’이 출시할 커밋과 같은지 확인: `main`·개발 브랜치의 push만 이 브랜치를 바꿈)
4. 출시 노트: `store-listing.md` 맨 아래
5. 테스터 이메일 목록 만들기 → 저장 → 검토 및 출시

### ② Google 로그인 연결 (첫 업로드 직후, 빠뜨리면 Play 버전에서 로그인 실패) 👤
1. Play Console → 테스트 및 출시 → **앱 무결성**(새 화면에서는 **Protected with Play**, 또는 검색창에 ‘앱 서명’) → 앱 서명 → **앱 서명 키 인증서**(**Classical key**라고 표시되면 그 키)의 **SHA-1** 복사
2. Google Cloud → [클라이언트](https://console.cloud.google.com/auth/clients) → 클라이언트 만들기 → **Android**
   - 패키지 이름 `io.github.lunarjg.noteviewer`, SHA-1 = 위 값
   - **양자 내성 하이브리드 서명(새 앱은 자동 적용)**: Google이 앱 서명 키를 **세 개** 씁니다. 앱 서명 페이지의 **인증서 다운로드** zip(`deployment_cert.der`, `hybrid_classical_cert.der`, `hybrid_pqc_cert.der`)의 SHA-1을 **모두** 각각의 Android 클라이언트로 등록하세요(페이지의 Classical key / Post-quantum cryptography key 버튼은 앞의 둘만 보여 주고 `deployment_cert`는 zip에만 있음). 노트 뷰어는 아래 세 값이 등록됨:
     - `deployment_cert` (Android 16 이하): `09:85:28:95:FF:F6:46:4A:22:42:80:A6:E2:53:31:C2:00:21:2D:D5`
     - `hybrid_classical_cert` (Android 17+): `A0:98:0A:09:D3:DE:38:71:F1:25:7D:1F:60:25:45:EE:5B:1F:80:79`
     - `hybrid_pqc_cert` (Android 17+, 휴대폰이 앱 서명으로 보여 주는 값): `65:77:5D:46:DB:39:30:B3:2A:23:80:3A:D9:BB:91:1F:3C:18:11:53`
     - 하나라도 빠지면 계정을 골라도 창이 닫힙니다(1.1.1부터 ‘로그인이 완료되지 않았습니다 (8)’). 세 개를 모두 등록하자 Android 17 휴대폰에서 연결됨(2026-12-19). SHA-1은 `openssl x509 -inform DER -in <파일> -noout -fingerprint -sha1`로 계산.
   - **확인 방법**: Play에서 받은 앱의 설정에서 **버전을 7번 빠르게 탭** → 개발자 모드 → 고급에 휴대폰이 실제로 인식하는 **SHA-1**이 보입니다. 이 값이 Google Cloud의 Android 클라이언트 중 하나와 같아야 합니다.
   - Android 클라이언트 하나에는 SHA-1 하나만 들어갑니다. 앱 서명 키·업로드 키·내부 앱 공유 인증서마다 **클라이언트를 따로** 만드세요(기존 클라이언트의 SHA-1을 바꾸지 말 것). 같은 프로젝트면 클라이언트 ID 앞자리 숫자가 모두 같습니다.
3. **업로드 키 SHA-1** `19:22:1C:D8:41:D8:76:81:85:79:F8:4D:A9:89:D4:E0:0E:8F:10:E9`도 등록 (개인용 APK가 이 키를 씀). **내부 앱 공유**를 쓰면 Play가 별도 테스트 인증서로 다시 서명하므로, 앱 무결성 → **내부 앱 공유** 탭의 인증서 SHA-1도 Android 클라이언트로 등록하세요 (업로드 키는 README 2번의 키 교체 작업에서 이미 했다면 생략, 내부 앱 공유 인증서는 따로 등록)
4. 예전 개발용 키(`BA:0D:3D:…`) 클라이언트는 새 APK에서 로그인 확인 후 삭제
5. 등록·수정은 바로 적용되지 않을 수 있습니다(몇 분에서 몇 시간). 직후에 계정을 골라도 창이 닫히면(1.1.1부터 ‘로그인이 끝나지 않았습니다’ 또는 앱 미등록 안내가 뜸) 잠시 뒤 다시 시도하세요. 휴대폰의 Google Play 서비스 **캐시 삭제**가 도움이 될 수 있고, 앱 데이터 삭제나 재설치는 필요 없습니다.

### ②-1 노트 뷰어 Pro 인앱 상품 (0.30.0부터) 👤
앱은 Google Play의 일회성 상품 **`pro`** 하나를 팝니다(구독 아님). 상품 ID는 앱 코드(`Billing.java`의 `PRODUCT`)와 같아야 합니다.
1. **결제 프로필(판매자 계정)**: 설정 → 결제 프로필 → 만들기·인증. 결제 프로필이 없으면 상품을 만들 수 없습니다.
   - 한국 개발자가 유료 앱·인앱 상품을 팔면 **설정 → 개발자 계정 → 계정 세부정보**에 한국 판매자 정보를 넣습니다([도움말](https://support.google.com/googleplay/android-developer/answer/6223646)). 개인 계정은 연락처 전화번호, 사업자 계정은 사업자등록번호·통신판매업 신고번호·신고 기관 — 한국 사용자에게 앱 설명 아래에 표시됩니다. 통신판매업 신고 의무(소규모 면제 여부)는 직접 확인하세요.
   - 수익 창출 앱은 스토어 등록정보에 **개발자 주소**가 표시되고, EU에서는 디지털 서비스법(DSA) ‘판매자(trader)’로 연락처가 공개될 수 있습니다(개인 계정이면 공개될 정보를 미리 확인).
2. 결제 권한(`com.android.vending.BILLING`, Billing Library가 넣음)이 들어간 **1.0.0 이상 AAB를 한 번 업로드**해야 상품 메뉴가 열립니다(내부 테스트로 충분).
3. Play로 수익 창출 → 제품 → **일회성 제품** → 일회성 제품 만들기
   - 제품 ID: `pro` (나중에 바꿀 수 없음)
   - 이름: `노트 뷰어 Pro` / 설명: `Word·한글 문서, 노트 폴더·Google 계정 여러 개, 다른 클라우드와 GitHub` (언어별 번역 추가)
   - **구매 옵션** 하나(구매/Buy, 이전 버전과 호환되는 기본 옵션)에 가격 **₩4,900** (다른 나라 가격은 자동 환산 → 필요하면 조정). 앱은 이 기본 구매 옵션의 가격을 보여 주고 그것으로 결제합니다.
   - **활성화**
4. **라이선스 테스트**: 설정 → 라이선스 테스트 → 본인 Gmail 추가(휴대폰 Play 스토어에 로그인된 계정). Play 테스트 트랙에서 설치하는 것이 가장 확실하며, 직접 설치한 APK도 같은 패키지 이름·버전 코드로 Play에 올라가 있고 그 휴대폰의 Play 계정이 라이선스 테스터이면 결제를 시험할 수 있습니다([라이선스 테스트](https://developer.android.com/google/play/billing/test)). 결제는 실제 청구 없이 ‘테스트 카드, 항상 승인’으로 시험합니다. 업로드 키로 서명한 개인용 APK는 Play 버전(앱 서명 키)과 서명이 달라 결제가 안 될 수 있으니, 결제 시험은 Play 테스트 트랙에서 받은 앱으로 하세요.
5. (선택, 권장) 수익 창출 설정 → **라이선스** → base64 공개 키를 복사해 개발자에게 전달 → `android/app/build.gradle`의 `play_license_key`에 넣으면 구매 서명을 기기에서 확인합니다. 공개 키라 비밀이 아닙니다.
6. 환불: Play Console 주문 관리에서 **환불하면서 권한도 회수**(‘구매 권한 회수’ 선택)해야 Pro가 꺼집니다. 환불만 하고 권한을 유지하면 Pro는 그대로입니다. 앱은 다음에 열려 Google Play 보유 조회에 성공할 때 반영합니다.

### ③ 비공개 테스트 (개인 계정 필수 조건)
- 비공개 테스트 트랙 만들기 → 같은 AAB → 테스터 **12명 이상**이 참여 신청하고 **14일 연속** 유지
- 드라이브 권한은 프로덕션(인증 전) 상태라 테스트 사용자 등록은 필요 없음. 테스터는 연결할 때 ‘확인되지 않은 앱’ 경고를 넘기면 됨 (인증 전에는 전체 최대 100명)

### ④ 프로덕션 액세스 신청 → 정식 출시
- 14일 뒤 대시보드에서 **프로덕션 액세스 신청** (테스트 경험에 대한 질문에 답변)
- ⚠️ **프로덕션 출시는 Google 드라이브 권한 인증(5번)이 끝난 뒤에** 하세요(Google이 보안 평가(CASA)를 요청하면 그것까지). 인증 전에는 연결할 때마다 ‘확인되지 않은 앱’ 경고가 뜨고 전체 사용자가 100명으로 묶여서, 공개하면 101번째 사용자부터 연결이 막힙니다.
- 승인 후 프로덕션 트랙에 출시 → 심사(보통 수일)

---

## 5. 정식 출시: Google 드라이브 권한 인증 → [`oauth-verification.md`](oauth-verification.md) (B안으로 결정)
<!-- 참고용 비교표 -->
앱은 `drive.readonly`(Google이 **제한된 범위**로 분류)를 씁니다.
| 선택 | 누가 쓸 수 있나 | 해야 할 일 |
|---|---|---|
| A. 인증 없이 프로덕션(현재) | 처음 연결한 사람 기준 최대 100명, ‘확인되지 않은 앱’ 경고 | 없음 |
| B. 인증 (+ Google이 요청하면 보안 평가 CASA) | 누구나 | OAuth 인증 신청(시연 영상, 범위 설명은 `data-safety.md` 아래). CASA 대상·등급·주기는 Google의 심사 통지대로 |
| C. `drive.file` + 파일 선택기로 변경 | 누구나 | 심사 가벼움. 대신 앱 구조 변경(폴더 자동 감지·백그라운드 동기화 방식 재설계) |

비공개 테스트(③)까지는 A로 충분합니다. 프로덕션(④)을 누구나 쓰게 열려면 B 또는 C가 필요합니다.
