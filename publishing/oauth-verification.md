# 정식 출시: Google 드라이브 권한 인증 (B안)

앱이 쓰는 `drive.readonly`는 Google의 **제한된 범위(restricted scope)**입니다. 누구나 쓰게 하려면 ①·②를 통과해야 하고, ③은 Google이 요청할 때 받습니다. Drive 안내는 제한된 데이터를 **서버에 저장하거나 전송하는** 앱에 보안 평가를 요구한다고 설명합니다([Drive 제한된 범위](https://developers.google.com/workspace/drive/api/guides/api-specific-auth)). 이 앱은 서버가 없지만, 최종 판단은 Google의 심사 통지를 따르세요.

| 단계 | 내용 | 기간(대략) |
|---|---|---|
| ① 브랜드 인증 | 앱 이름·로고·홈페이지·개인정보처리방침 확인 | 수일 |
| ② 범위(데이터 액세스) 인증 | 왜 `drive.readonly`가 필요한지 설명 + 시연 영상 | 수 주 |
| ③ 보안 평가 (CASA) | **Google이 메일로 요청할 때만**. 요청되면 인증 기관의 앱 보안 평가(등급·갱신 주기는 통지대로) | 수 주, 유료일 수 있음 |

OAuth 동의 화면은 2026-11-18부터 **프로덕션(인증 전)**입니다. 누구나 "확인되지 않은 앱" 경고를 넘기면 연결할 수 있지만, **프로젝트 전체(Android + 웹 클라이언트 합산) 최대 100명**까지입니다. 웹 버전 사용자도 이 한도를 쓰므로, 인증 전에는 웹 버전을 널리 알리지 마세요(Play 테스터가 막힐 수 있음).

프로젝트의 OAuth 클라이언트: Android 클라이언트(Google Play 서비스)와 **웹 애플리케이션 클라이언트**(JavaScript 원본 `https://lunarjg.github.io`, 리디렉션 URI `https://lunarjg.github.io/noteviewer/app/`). 둘 다 `drive.readonly`만 요청합니다.

> **왜 `drive.file`(가벼운 심사)로 바꾸지 않나요?**
> `drive.file`은 앱이 직접 만든 파일이나 사용자가 파일 하나하나 고른 파일만 열 수 있습니다. 폴더를 골라도 그 안의 파일 권한은 생기지 않습니다.
> 노트 앱이 새로 백업한 노트를 자동으로 찾아 동기화하는 이 앱의 핵심 기능이 동작하지 않으므로 B안을 택했습니다.

---

## ① 브랜드 인증 — Google Cloud → [브랜딩](https://console.cloud.google.com/auth/branding)
| 항목 | 값 |
|---|---|
| 앱 이름 | `노트 뷰어` (Play 스토어 이름과 같게) |
| 사용자 지원 이메일 | `jgbusiness0123@gmail.com` (프로젝트에 이 계정이 소유자/편집자로 있어야 선택 가능) |
| 앱 로고 | `publishing/assets/oauth-logo-120.png` (120×120) |
| 애플리케이션 홈페이지 | `https://lunarjg.github.io/noteviewer/` |
| 개인정보처리방침 | `https://lunarjg.github.io/noteviewer/privacy.html` |
| 서비스 약관 | (선택) 비워 둠 |
| 승인된 도메인 | `lunarjg.github.io` |
| 개발자 연락처 | `jgbusiness0123@gmail.com` |

### 도메인 소유 확인 (승인된 도메인에 필요) 👤
1. [Google Search Console](https://search.google.com/search-console) → 속성 추가 → **URL 접두어** → `https://lunarjg.github.io/`
2. 확인 방법 **HTML 파일** → `google로시작하는이름.html` 파일 다운로드
3. 그 파일을 `lunarjg.github.io` 저장소 **맨 위 폴더**에 올리기 (파일 이름만 알려 주시면 제가 올려 드릴 수 있어요) → Search Console에서 "확인"
4. 브랜딩 화면의 승인된 도메인이 "확인됨"으로 바뀝니다. Search Console과 Google Cloud는 **같은 Google 계정**으로 로그인해야 합니다.

---

## ② 데이터 액세스 — Google Cloud → [데이터 액세스](https://console.cloud.google.com/auth/scopes)
- 범위: `https://www.googleapis.com/auth/drive.readonly` 한 개만 (다른 범위 추가하지 않기)
- **범위 사용 이유** (영어로 입력):
  ```
  Note Viewer is a read-only viewer (an Android app, and the same app as a web version at
  https://lunarjg.github.io/noteviewer/app/) for handwritten notes that note-taking apps
  (e.g. GoodNotes) automatically back up to Google Drive as PDFs. It also shows Word (.docx)
  and Hangul (.hwpx, .hwp) files kept in the same folders, converting them to PDF on the device.
  (In the Android app a one-time Google Play purchase, "Note Viewer Pro", adds Word/Hangul files and
  more folders and Google accounts; without it, and in the web version, the app shows the PDFs of
  one folder. Drive access and its use are the same either way.)

  The user picks one or more backup folders once (the app suggests likely folders by looking at the names
  and locations of folders and recently changed PDFs), or, if they want, all of My Drive. The app then lists that folder and its
  subfolders, downloads the PDFs, .docx, .hwpx and .hwp files to show them on the phone, and reads Drive's changes list
  (when the user opens or refreshes the app, and in the background) so that notebooks the note
  app creates or updates later appear automatically. The changes list cannot be limited to one
  folder, so it also reports metadata (name, type, size, parent, modification time) of changes
  elsewhere in the user's Drive; the app only uses it on the device to tell whether an item is
  inside the chosen folders and then discards it - it is never stored or sent anywhere. File
  contents are read only inside the chosen folders.

  Narrower scopes do not work for this: drive.file only covers files the app created or files
  the user picks one by one, and picking a folder does not grant access to the files inside it.
  The backup files are created by another app, and new notebooks keep appearing, so the user
  would have to re-select every notebook after every backup. drive.metadata.readonly cannot
  download the file content.

  Data handling: users may also connect other clouds (NAVER MYBOX, WebDAV); Google user data is never sent to them. The app has no server. PDFs and Word/Hangul documents (converted to PDF on the device, never
  uploaded), folder names, the account email and name, a
  chapter list the app derives on the device from a PDF's text (for PDFs without bookmarks), a
  per-page fingerprint (one number per page, used to mark pages that changed since the version
  the user last opened), and
  (if the user turns on optional handwriting search) text recognized from note pages are processed
  and stored only on the user's device (excluded from Android backup; in the web version, only in
  that browser's storage, with a short-lived access token and no refresh token). Handwriting the
  user adds on top of pages is stored only on the device and is never written to Drive (the app
  needs no write scope). The project has two OAuth clients: an Android client (Google Play
  services) and a Web application client (JavaScript origin https://lunarjg.github.io, redirect
  URI https://lunarjg.github.io/noteviewer/app/), both requesting only drive.readonly.
  Files leave the device only when the user explicitly exports pages to Downloads or taps Share
  and picks a receiving app in the system share sheet; the app never sends Drive data anywhere
  on its own. Google user data is never sent to the developer, nor to any third party other
  than an app the user picks when sharing, is not used for ads, and is not used to train AI/ML
  models. Handwriting search uses Google ML Kit's pre-trained on-device model from Google Play
  services; page images and recognized text never leave the phone. ML Kit may send Google its own
  diagnostics (device/app info, performance metrics) that contain no Drive data. Users can connect
  more than one Google account; each account grants drive.readonly separately through its own
  consent screen and can be disconnected (revoked) on its own. The app never creates, modifies or
  deletes Drive files.
  ```
- **시연 영상** (YouTube **일부 공개**로 올리고 링크 입력), 1~3분, 영어 자막 또는 앱 언어를 English로:
  1. 앱 첫 화면 → 설정 → **연결** 탭
  2. Google 계정 선택 → **동의 화면**: 앱 이름 "노트 뷰어"와 "Google Drive 파일 보기" 권한이 보이게 잠시 멈춤
  3. 노트 폴더 선택 → 노트 목록이 나타남 → 노트 열기, 페이지 넘기기
  4. (태블릿/웹에서 드라이브 폴더에 PDF 하나를 새로 올림) → 앱에서 아래로 당겨 동기화 → 새 노트가 나타남 = `drive.readonly`가 필요한 이유
  5. (녹화하는 휴대폰은 Pro를 켠 상태: 라이선스 테스터 계정으로 구매) 설정 → **노트 폴더 추가 → 다른 Google 계정 추가…** → 계정 선택 화면 → 그 계정의 **동의 화면** → 폴더 선택 → 서재에 두 폴더가 보임
  6. 설정 → **필기 검색 (베타)** 켜기 → 설명 창 → 노트 안에서 손글씨 단어를 검색해 찾는 장면
  7. 추가한 계정 옆 **연결 해제** (계정 하나만 해제)
  8. 설정 → 맨 위 계정의 연결 해제 → 확인 문구(드라이브 접근 권한 해제)가 보이게 → 이어서 https://myaccount.google.com/connections 에서 노트 뷰어가 사라진 것을 보여 줌 (권한 철회)
  9. 웹 버전(https://lunarjg.github.io/noteviewer/app/)에서 설정 → 연결 → Google 동의 화면: **주소창에 client_id가 보이게** 잠시 멈춤 → 폴더 선택 → 노트 열기

## 게시 상태 전환
- ✅ 2026-11-18 완료: [대상](https://console.cloud.google.com/auth/audience) → **앱 게시** (테스트 → 프로덕션). 인증 제출은 위 내용을 준비한 뒤 같은 화면에서 진행
- 인증이 끝날 때까지 일반 사용자는 "확인되지 않은 앱" 경고를 보고, 사용자 수 제한이 있습니다.

---

## ③ 보안 평가 (CASA)
- 범위 심사 중 Google이 **CASA(Cloud Application Security Assessment)** 를 요청하면 받습니다(요청이 오기 전에 미리 기관과 계약하지 마세요). 요청되면 보통 **Tier 2**입니다.
- 메일 안내에 따라 App Defense Alliance의 인증 평가 기관 중 하나를 고르고, 기관 안내대로 앱(APK)을 제출해 검사를 받습니다. 지적 사항을 고친 뒤 기관이 Google에 확인서(LOV)를 보내면 끝납니다.
- 비용은 기관·등급마다 다르고, 다시 받는 주기는 Google의 통지를 따릅니다. 요청을 받으면 기관 견적을 비교하세요.
- 웹 클라이언트가 있으므로 평가 범위에 웹 버전(lunarjg.github.io/noteviewer/app/)도 들어갈 수 있습니다(웹 스캔).
- **lunarjg.github.io 블로그에 분석·댓글·외부 스크립트를 켜지 않기**: 웹 버전과 같은 출처라 그런 스크립트는 Drive 토큰·노트·필기를 읽을 수 있습니다. 켜야 하면 웹 버전을 별도 출처로 옮길 것.
- 제출 자료로 [`security.md`](security.md)(공격 시험 결과와 보완 내역)를 활용할 수 있습니다. 앱에 서버가 없다는 점(Google 사용자 데이터가 기기 밖으로 나가지 않음. GitHub는 사용자가 추가한 공개 저장소를 로그인 없이 읽기만 함)을 강조하세요.

## 심사 중 자주 받는 요청
- 홈페이지에 앱 설명과 개인정보처리방침 링크가 보여야 함 → 이미 반영됨
- 개인정보처리방침에 **Limited Use** 문구 → 반영됨 (5항)
- 동의 화면·홈페이지의 앱 이름은 `노트 뷰어`, 스토어 제목은 `노트 뷰어: PDF 노트 리더` (앞부분이 같아 일치로 봄). 심사에서 지적되면 스토어 제목을 `노트 뷰어`로 줄이세요
- 메일 문의에는 같은 스레드로 답장 (보통 며칠 안에 회신 필요)
