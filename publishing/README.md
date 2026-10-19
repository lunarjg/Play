# 노트 뷰어 (Note Viewer) — Google Play 출시 가이드

Google 드라이브에 백업된 PDF 노트를 휴대폰에서 보기 좋게 보는 앱.

| 항목 | 값 |
|---|---|
| 앱 이름 | 노트 뷰어 / Note Viewer (기기 언어에 따라) |
| 스토어 제목 (추천) | `노트 뷰어: 드라이브 PDF 노트` / `Note Viewer: Drive PDF Notes` |
| 패키지 이름 | `io.github.lunarjg.noteviewer` (출시 후 변경 불가) |
| 카테고리 | 생산성 (Productivity) |
| 가격 | 첫 출시는 **무료** 권장 (유료화는 아래 8번) |

이 폴더에는 출시에 필요한 문서가 모여 있습니다.
- **[`play-console.md`](play-console.md): Play Console 화면별 입력값 — 실제 등록은 이 문서를 따라 하면 됩니다**
- [`store-listing.md`](store-listing.md): 스토어 등록 문구 (한국어·영어·일본어·중국어·스페인어) + 출시 노트
- [`assets/`](assets/): 그래픽 이미지(1024×500)와 휴대폰 스크린샷(1080×1920, 한국어·영어 각 6장)
- [`security.md`](security.md): 보안 점검 기록
- [`data-safety.md`](data-safety.md): 데이터 보안 양식 답변
- [`make-upload-key.sh`](make-upload-key.sh): 업로드 키 생성 스크립트
- 개인정보처리방침과 오픈소스 라이선스는 앱 안에 들어 있습니다 ([`../goodnotes-viewer/privacy.html`](../goodnotes-viewer/privacy.html), [`licenses.html`](../goodnotes-viewer/licenses.html)).

---

## 체크리스트

### 1. Google Play 개발자 계정
- [ ] [Play Console](https://play.google.com/console/signup) 가입: 개인 계정, 등록비 1회 25달러, 신원 확인
- [ ] **개인 계정의 신규 앱은 정식 출시 전에 비공개 테스트를 해야 합니다: 테스터 12명 이상이 14일 이상 참여.**
  지인 12명의 Gmail을 미리 모아 두세요.

### 2. 업로드 키와 자동 빌드
Play에는 APK가 아니라 **AAB(App Bundle)**를 올리고, 업로드 키로 서명해야 합니다.
- [ ] 내 컴퓨터에서 `publishing/make-upload-key.sh` 실행 → `noteviewer-upload.jks` 생성
  - `.jks` 파일과 비밀번호는 비밀번호 관리자 등에 **안전하게 보관**하세요. 저장소에는 절대 올리지 마세요 (`.gitignore`로 막아 둠).
- [ ] 스크립트가 알려 주는 4개 값을 GitHub **Settings → Secrets and variables → Actions**에 등록
  - `UPLOAD_KEYSTORE_BASE64`, `UPLOAD_KEYSTORE_PASSWORD`, `UPLOAD_KEY_ALIAS`, `UPLOAD_KEY_PASSWORD`
- [ ] 이후 푸시하면 Actions가 APK와 함께 **`NoteViewer-play-bundle` (AAB)**도 만듭니다. 이 AAB를 Play Console에 올립니다.
- 새 버전을 올릴 때마다 `android/app/build.gradle`의 `versionCode`를 1씩 올리세요.

> **보안 주의:** 개발용 키(`android/app/noteviewer.keystore`)는 비밀번호와 함께 저장소에 들어 있습니다. 저장소를 볼 수 있는 사람은 이 키로 같은 앱인 척하는 APK를 만들 수 있습니다.
> 저장소를 **공개하기 전에** 이 키를 저장소에서 빼고(GitHub Secrets로 옮기기), Google Cloud에 등록한 개발용 SHA-1도 새 키 것으로 바꾸세요. Play 버전은 업로드 키와 Play 앱 서명 키를 쓰므로 영향이 없습니다.
>
> 참고: 지금 휴대폰에 설치된 APK는 개발용 키로 서명돼 있어서, Play 버전과 서명이 다릅니다.
> Play 버전으로 옮길 때는 기존 앱을 삭제하고 설치해야 합니다. 개인용 APK 빌드는 계속 개발용 키를 씁니다.

### 3. Google Cloud (로그인·드라이브 권한)
사용자는 앱에서 **연결** 버튼만 누르면 됩니다. 사용자가 Cloud 설정을 할 필요는 없습니다.
대신 개발자의 Cloud 프로젝트에 앱을 등록해 두어야 합니다.
- [ ] 같은 프로젝트의 [클라이언트](https://console.cloud.google.com/auth/clients)에 **Android 클라이언트를 추가**합니다. 패키지 이름은 위와 같습니다.
  - Play Console → **테스트 및 출시 → 앱 무결성**에 나오는 **앱 서명 키 SHA-1** (Play가 사용자에게 배포할 때 쓰는 키)
  - `make-upload-key.sh`가 출력한 **업로드 키 SHA-1**
  - 개발용 키 SHA-1 `BA:0D:3D:03:53:F2:0F:D5:79:B5:B7:DC:FA:9A:A2:97:53:48:64:49`는 기존 클라이언트 그대로 둡니다.
- [ ] [브랜딩](https://console.cloud.google.com/auth/branding): 앱 이름 `노트 뷰어`, 지원 이메일, **개인정보처리방침 URL**, 앱 홈페이지 URL, 승인된 도메인
- [ ] 로고는 아래 4번의 심사를 신청할 때 함께 올립니다. 로고를 올리면 브랜드 인증 심사가 필요해집니다.

### 4. 드라이브 권한 심사 — 가장 중요한 결정
앱은 `drive.readonly` 권한을 씁니다. Google은 이것을 **제한된 범위(restricted scope)**로 분류합니다.

| 방법 | 가능한 사용자 | 비용·시간 |
|---|---|---|
| A. 테스트 상태 유지 | 직접 등록한 테스트 사용자 최대 100명 | 없음. 7일마다 다시 연결 필요 |
| B. 앱 인증 + 보안 평가(CASA) | 제한 없음 | 인증 심사(수 주) + **매년** 외부 보안 평가 비용 |
| C. `drive.file` 권한 + 파일 선택기로 구조 변경 | 제한 없음 | 심사 가벼움. 대신 코드 변경 필요, 자동 동기화 방식 재설계 |

- 비공개 테스트(1번의 12명·14일)는 **A**로 충분합니다. 테스터 Gmail을 [대상 → 테스트 사용자](https://console.cloud.google.com/auth/audience)에도 추가하세요.
- 정식 출시 전에 **B 또는 C**를 정해야 합니다. 개인 개발자에게는 C가 현실적입니다. C는 다음 개발 단계로 남겨 두었습니다.

### 5. 개인정보처리방침 공개 URL
Play Console과 Google Cloud 모두 **누구나 열 수 있는 URL**이 필요합니다.
- [ ] `goodnotes-viewer/privacy.html`의 `[문의 이메일 주소]` / `[contact email]`을 실제 연락처로 바꾸기
- [ ] 공개 위치에 올리기. 예: 별도의 **공개** GitHub 저장소에 `privacy.html`만 올리고 GitHub Pages 켜기, 또는 Google Sites
  - 이 저장소는 비공개라 여기서는 GitHub Pages를 무료로 쓸 수 없습니다.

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
