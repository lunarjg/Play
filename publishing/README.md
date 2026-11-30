# 노트 뷰어 (Note Viewer) — Google Play 출시 가이드

Google 드라이브에 백업된 PDF 노트를 휴대폰에서 보기 좋게 보는 앱.

| 항목 | 값 |
|---|---|
| 앱 이름 | 노트 뷰어 / Note Viewer (기기 언어에 따라) |
| 스토어 제목 (추천) | `노트 뷰어: PDF 노트 리더` / `Note Viewer: PDF Notes Reader` |
| 패키지 이름 | `io.github.lunarjg.noteviewer` (출시 후 변경 불가) |
| 카테고리 | 생산성 (Productivity) |
| 가격 | 첫 출시는 **무료** 권장 (유료화는 아래 8번) |

이 폴더에는 출시에 필요한 문서가 모여 있습니다.
- **[`play-console.md`](play-console.md): Play Console 화면별 입력값 — 실제 등록은 이 문서를 따라 하면 됩니다**
- [`store-listing.md`](store-listing.md): 스토어 등록 문구 (한국어·영어·일본어·중국어·스페인어) + 출시 노트
- [`assets/`](assets/): 그래픽 이미지(1024×500)와 휴대폰 스크린샷(1080×1920, 한국어·영어 각 6장)
- [`security.md`](security.md): 보안 점검 기록
- [`onedrive-setup.md`](onedrive-setup.md): OneDrive 연동을 켜기 위한 Microsoft 앱 등록 방법 👤
- [`cloud-setup.md`](cloud-setup.md): Dropbox 등록 방법과 클라우드별 등록 필요 여부 👤
- [`data-safety.md`](data-safety.md): 데이터 보안 양식 답변
- [`make-upload-key.sh`](make-upload-key.sh): 업로드 키 생성 스크립트
- 개인정보처리방침과 오픈소스 라이선스는 앱 안에 들어 있습니다 ([`../goodnotes-viewer/privacy.html`](../goodnotes-viewer/privacy.html), [`licenses.html`](../goodnotes-viewer/licenses.html)).

---

## 체크리스트

### 1. Google Play 개발자 계정
- [ ] [Play Console](https://play.google.com/console/signup) 가입: 개인 계정, 등록비 1회 25달러, 신원 확인
- [ ] **개인 계정의 신규 앱은 정식 출시 전에 비공개 테스트를 해야 합니다: 테스터 12명 이상이 14일 이상 참여.**
  지인 12명의 Gmail을 미리 모아 두세요.

### 2. 서명 키와 자동 빌드
저장소에는 **서명 키가 없습니다**. 키는 GitHub Secrets에만 있고, 그 키 하나가 Play용 AAB(업로드 키)와 개인용 APK를 함께 서명합니다.
- [x] 업로드 키 생성 (`noteviewer-upload.jks`, RSA 4096) — 파일과 비밀번호는 따로 전달됨. **비밀번호 관리자 등에 함께 보관**하세요.
  - SHA-1 `19:22:1C:D8:41:D8:76:81:85:79:F8:4D:A9:89:D4:E0:0E:8F:10:E9`
  - 새로 만들고 싶으면 내 컴퓨터에서 `publishing/make-upload-key.sh`를 실행하면 됩니다.
- [x] GitHub **Settings → Secrets and variables → Actions**에 4개 등록: `UPLOAD_KEYSTORE_BASE64`, `UPLOAD_KEYSTORE_PASSWORD`, `UPLOAD_KEY_ALIAS`, `UPLOAD_KEY_PASSWORD`
  - 등록 전에는 Actions 빌드가 "Add the UPLOAD_… secrets" 오류로 멈춥니다 (키 없이 서명된 APK가 나가지 않도록).
- [x] `main` 또는 개발 브랜치(`ccr-ff5c327f-uj60to`)에 `android/`·`goodnotes-viewer/`·워크플로 변경을 push하면 Actions가 서명한 `NoteViewer.apk`와 **`NoteViewer.aab`**를 저장소의 **`apk` 브랜치**에 올립니다(다른 브랜치는 빌드만 하고 올리지 않음, Actions 아티팩트는 3일만 보관). Play Console에 올리기 전에 `apk` 브랜치의 커밋 메시지 ‘NoteViewer APK from <커밋>’이 출시할 커밋과 같은지, 앱 버전(`versionCode`)이 맞는지 확인하세요.
- 새 버전을 올릴 때마다 `android/app/build.gradle`의 `versionCode`를 1씩 올리세요.

> **키 교체에 따른 일회성 작업 (예전 개발용 키는 1.10.3에서 폐기):**
> 1. Google Cloud → 클라이언트 → **Android 클라이언트 추가**: 패키지 `io.github.lunarjg.noteviewer`, SHA-1 = 위의 새 키 지문
> 2. 휴대폰의 기존 노트 뷰어를 **삭제**하고 새 APK를 설치 (서명이 달라서 덮어쓰기 설치가 안 됨). 드라이브 노트는 다시 동기화되고, 휴대폰에서 직접 가져온 PDF와 읽던 위치는 사라집니다.
> 3. 새 버전에서 로그인이 되는 것을 확인한 뒤, 예전 개발용 키(SHA-1 `BA:0D:3D:…:64:49`)로 만든 Android 클라이언트를 **삭제**
>
> 예전 키는 git 기록에 남아 있지만, 위 3번까지 마치면 그 키로 만든 앱은 휴대폰에 설치된 앱을 덮어쓸 수도, 드라이브 로그인을 받을 수도 없습니다.

### 3. Google Cloud (로그인·드라이브 권한)
사용자는 앱에서 **연결** 버튼만 누르면 됩니다. 사용자가 Cloud 설정을 할 필요는 없습니다.
대신 개발자의 Cloud 프로젝트에 앱을 등록해 두어야 합니다.
- [ ] 같은 프로젝트의 [클라이언트](https://console.cloud.google.com/auth/clients)에 **Android 클라이언트를 추가**합니다. 패키지 이름은 위와 같습니다.
  - Play Console → **테스트 및 출시 → 앱 무결성**에 나오는 **앱 서명 키 SHA-1** (Play가 사용자에게 배포할 때 쓰는 키)
  - `make-upload-key.sh`가 출력한 **업로드 키 SHA-1**
  - 예전 개발용 키 SHA-1 `BA:0D:3D:…:64:49`의 클라이언트는 **삭제**합니다 (2번 키 교체 작업 3단계, 그 키는 git 기록에 남아 있음).
- [ ] [브랜딩](https://console.cloud.google.com/auth/branding): 앱 이름 `노트 뷰어`, 지원 이메일, **개인정보처리방침 URL**, 앱 홈페이지 URL, 승인된 도메인
- [ ] 로고는 아래 4번의 심사를 신청할 때 함께 올립니다. 로고를 올리면 브랜드 인증 심사가 필요해집니다.

### 4. 드라이브 권한 심사 — 가장 중요한 결정
앱은 `drive.readonly` 권한을 씁니다. Google은 이것을 **제한된 범위(restricted scope)**로 분류합니다.

| 방법 | 가능한 사용자 | 비용·시간 |
|---|---|---|
| A. 인증 없이 프로덕션(2026-11-18부터 현재 상태) | 처음 연결한 사람 기준 최대 100명. 연결할 때 ‘확인되지 않은 앱’ 경고 | 없음 |
| B. 앱 인증 (+ Google이 요청하면 보안 평가 CASA) | 제한 없음 | 인증 심사(수 주). CASA는 Google의 통지가 오면 그 등급·주기대로(유료일 수 있음) |
| C. `drive.file` 권한 + 파일 선택기로 구조 변경 | 제한 없음 | 심사 가벼움. 대신 코드 변경 필요, 자동 동기화 방식 재설계 |

- 비공개 테스트(1번의 12명·14일)는 **A**로 충분합니다. 테스트 사용자 등록은 필요 없고, 테스터에게 연결할 때 ‘확인되지 않은 앱’ 경고에서 ‘고급 → 노트 뷰어(으)로 이동’을 누르라고 알려 주세요.
- **정식 출시는 B로 진행합니다** → [`oauth-verification.md`](oauth-verification.md).
  C는 조사 결과 맞지 않습니다: `drive.file`은 앱이 직접 만들었거나 사용자가 파일 하나하나 고른 파일만 열 수 있어서, 노트 앱이 새로 백업한 노트를 자동으로 찾는 이 앱의 핵심 기능이 동작하지 않습니다 (폴더를 골라도 그 안의 파일 권한은 생기지 않음).

### 5. 개인정보처리방침 공개 URL
Play Console과 Google Cloud 모두 **누구나 열 수 있는 URL**이 필요합니다.
- [x] 연락처: `jgbusiness0123@gmail.com`
- [x] 공개 위치 (GitHub Pages, `lunarjg.github.io` 저장소의 `noteviewer/` 폴더)
  - 홈페이지: https://lunarjg.github.io/noteviewer/
  - 개인정보처리방침: https://lunarjg.github.io/noteviewer/privacy.html
  - 방침을 고치면 `goodnotes-viewer/privacy.html`과 위 저장소의 사본을 함께 고치세요.

### 6. 스토어 등록정보
- [x] 제목·간단한 설명·자세한 설명 (5개 언어): [`store-listing.md`](store-listing.md)
- [ ] 앱 아이콘 512×512 PNG: `goodnotes-viewer/icons/icon-512.png`
- [x] 그래픽 이미지 1024×500: `assets/feature-graphic-ko.png`, `-en.png`
- [x] 휴대폰 스크린샷 6장 (1080×1920, 9:16): `assets/phone-ko/`, `assets/phone-en/` — 샘플 노트로 찍은 실제 앱 화면
- [ ] 스크린샷과 설명에 **다른 회사의 로고·앱 화면·상표를 크게 넣지 않기**

### 7. 앱 콘텐츠 (Play Console → 정책 → 앱 콘텐츠)
- [ ] 개인정보처리방침 URL (5번)
- [ ] 데이터 보안: [`data-safety.md`](data-safety.md)
- [ ] 광고: 없음
- [ ] 콘텐츠 등급 설문: 사용자 생성 콘텐츠 공유 없음, 폭력 등 없음 → 전체이용가 예상
- [ ] 타겟 연령: 13세 이상 권장 (아동 대상 앱이 아님)
- [ ] 앱 액세스: "일부 기능은 Google 계정 로그인이 필요합니다. 로그인 없이도 '샘플 노트' 폴더로 모든 보기 기능을 확인할 수 있습니다."

### 8. 유료화 (나중에)
- 유료 앱이나 인앱 결제를 하려면 Play Console의 **결제 프로필**, 국내 **사업자등록**과 **통신판매업 신고**, 부가세·종합소득세 신고가 필요합니다.
- 수수료: 연 매출 100만 달러까지 15%.
- 추천: 무료로 출시해 반응을 본 뒤, "Pro" 인앱 결제(예: 여러 드라이브 폴더, 필기 검색 등)를 검토하세요.

---

## 상표 관련 원칙
- 앱 이름·아이콘·스토어 제목에 **GoodNotes/굿노트 등 다른 앱 이름을 쓰지 않습니다.**
- 설명에서는 "GoodNotes 등 노트 앱의 PDF 자동 백업과 함께 사용할 수 있습니다" 정도로 **호환성만** 언급하고, 제휴 관계가 없다는 고지를 넣습니다 (앱 설정 하단에도 들어 있음).
- 출시 전에 색상·아이콘을 자기만의 디자인으로 다듬는 것을 권장합니다.

## 지원 언어
앱 화면: 한국어, English, 日本語, 简体中文, Español. 기기 언어를 따르고, 설정 → 언어에서 바꿀 수 있습니다. 지원하지 않는 언어는 영어로 표시됩니다.
- 번역은 `goodnotes-viewer/js/i18n.js` 한 파일에 모여 있습니다. 새 언어는 각 항목에 한 칸씩 추가하고 `LANGS`에 등록하면 됩니다.
- 개발자용 연결 설정 안내는 한국어와 영어만 있습니다.
- Play Console에서도 스토어 등록정보를 언어별로 추가하세요. 5개 언어 모두 `store-listing.md`에 있습니다.

## 남은 개발 과제 (추천 순서)
1. `drive.file` + 파일 선택기 방식 검토 (4번 C) — 누구나 쓰는 정식 출시를 원할 때
2. 태블릿 레이아웃 다듬기

브랜드 디자인(아이콘, "종이와 잉크" 색상, 서재 홈 화면, 페이지 슬라이더)은 1.5.0에서 자체 디자인으로 바꿨습니다.
