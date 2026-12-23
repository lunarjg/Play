# 노트 뷰어 — iPad 굿노트 → 갤럭시 자동 동기화 뷰어

iPad 굿노트의 **자동 백업(Google 드라이브, PDF)** 을 읽어서 안드로이드 휴대폰에서 굿노트와 비슷한 화면으로 보여 주는 웹앱(PWA)입니다.
굿노트 유료 크로스플랫폼 기능 없이, 무료 자동 백업 기능만 사용합니다.

```
iPad 굿노트 ──(자동 백업, PDF)──▶ Google 드라이브 ──(읽기 전용)──▶ 이 뷰어 (갤럭시)
```

## 기능

- 굿노트 스타일 **문서 화면**: 표지 썸네일 격자/목록, 폴더 구조 그대로, 날짜·이름 정렬
- **자동 동기화**: 앱을 열 때와 5분마다 드라이브를 확인해 변경된 노트를 새로 받음. 수정된 노트에는 파란 점 표시
- **오프라인 보기**: 받아 둔 노트는 인터넷 없이도 열림 (Wi-Fi에서만 자동 다운로드 옵션)
- **노트 보기 화면**: 세로 연속 스크롤, 두 손가락 확대/축소, 두 번 탭해서 확대, 페이지 번호 표시
- **썸네일 / 책갈피 / 개요** 시트, 페이지 책갈피, 마지막으로 본 페이지 기억
- 플래너 PDF의 **내부 링크(탭) 이동** 지원
- 노트 안에서 검색, 저장된 모든 노트의 본문 검색 (타이핑한 텍스트만 해당, 손글씨는 제외)
- 즐겨찾기, 다크 모드, 휴대폰에 있는 PDF 직접 가져오기
- 홈 화면에 설치하면 일반 앱처럼 전체 화면으로 실행

## 📱 안드로이드 앱으로 쓰기 (추천)

웹사이트를 따로 올릴 필요 없이 APK를 설치해서 쓰는 방법입니다. `android/` 폴더가 이 웹앱을 그대로 담은 안드로이드 앱이고,
GitHub Actions가 코드가 바뀔 때마다 APK를 자동으로 빌드해 저장소의 **`apk` 브랜치**에 올립니다 (GitHub 알림 메일이 가지 않도록 릴리스는 만들지 않습니다).

1. **iPad 굿노트:** 설정 → 클라우드 및 백업 → 자동 백업 → Google 드라이브, 형식 **PDF**
2. **APK 설치:** 휴대폰에서 GitHub에 로그인 → 이 저장소의 브랜치를 **`apk`**로 바꾸고 → `NoteViewer.apk` → 다운로드 → 설치
   (처음 한 번 "출처를 알 수 없는 앱 설치"를 허용해야 합니다)
3. **Google Cloud에 앱 등록 (무료, PC에서 하는 것이 편함)**
   1. [새 프로젝트 만들기](https://console.cloud.google.com/projectcreate)
   2. [Google Drive API](https://console.cloud.google.com/apis/library/drive.googleapis.com) → **사용**
   3. [OAuth 동의 화면](https://console.cloud.google.com/auth/branding) → 대상 **외부**
   4. [대상(Audience)](https://console.cloud.google.com/auth/audience) → **테스트 사용자 → + Add users** → 휴대폰에서 쓰는 Gmail 추가 → 저장
      (빠뜨리면 로그인할 때 "Access blocked: … has not completed the Google verification process" 오류가 납니다.
      앱은 "테스트" 상태로 두고, 7일쯤 지나 연결이 풀리면 앱에서 **연결**만 다시 누르세요.)
   5. [클라이언트](https://console.cloud.google.com/auth/clients) → **클라이언트 만들기** → 유형 **Android**
      - 패키지 이름: `io.github.lunarjg.noteviewer`
      - SHA-1 인증서 지문: `19:22:1C:D8:41:D8:76:81:85:79:F8:4D:A9:89:D4:E0:0E:8F:10:E9` (GitHub Secrets에 있는 서명 키)
4. 앱 실행 → **연결** → Google 계정 선택 → 끝. 굿노트 백업 폴더가 자동으로 선택됩니다.

앱에서는 추가로 다음이 됩니다.
- 로그인이 자동으로 유지됨 (1시간마다 조용히 갱신, 화면 이동 없음)
- 파일 앱·드라이브·카카오톡 등에서 PDF를 **공유 / 다른 앱으로 열기 → 노트 뷰어**로 바로 열기
- **PDF로 저장**하면 휴대폰의 다운로드 폴더에 저장
- 뒤로 가기 버튼이 시트/대화상자부터 닫음

> 서명 키는 저장소에 없고 GitHub Secrets(`UPLOAD_*`)에만 있습니다. GitHub Actions가 그 키로 APK와 Play용 AAB를 서명합니다 (`publishing/README.md` 2번).
> 직접 빌드: `cd android && ./gradlew assembleRelease` (Android SDK 필요, 키가 없으면 서명되지 않은 APK가 나옴)

## 🌐 웹앱으로 쓰기 (PWA)

## 설정 (처음 한 번, 약 10분)

### 1. iPad 굿노트: 자동 백업 켜기
굿노트 **설정 → 클라우드 및 백업 → 자동 백업** 켜기 → **Google 드라이브** 선택 → 파일 형식 **PDF**.
(드라이브에 `GoodNotes` 같은 폴더가 생기고 노트가 PDF로 올라갑니다.)

### 2. 이 뷰어를 인터넷에 올리기 (GitHub Pages, 무료)
1. 이 저장소의 **Settings → Pages** → Source: `Deploy from a branch`, Branch: `main` / `(root)` → Save
2. 잠시 후 주소가 생깁니다: `https://<GitHub아이디>.github.io/<저장소이름>/goodnotes-viewer/`

> 비공개 저장소는 무료 요금제에서 GitHub Pages를 쓸 수 없습니다. 이 경우 저장소를 공개로 바꾸거나 이 폴더만 별도의 공개 저장소에 올리세요.
> 이 폴더에는 개인 정보가 없으며, 노트는 Google 드라이브와 휴대폰에만 저장됩니다.

### 3. Google OAuth 클라이언트 ID 만들기 (무료)
1. [Google Cloud 콘솔](https://console.cloud.google.com/projectcreate)에서 새 프로젝트 만들기
2. [Google Drive API](https://console.cloud.google.com/apis/library/drive.googleapis.com) → **사용**
3. [OAuth 동의 화면](https://console.cloud.google.com/auth/branding) 구성 → 대상 **외부** → [대상(Audience)](https://console.cloud.google.com/auth/audience)의 **테스트 사용자**에 본인 Gmail 추가
4. [클라이언트](https://console.cloud.google.com/auth/clients) → **클라이언트 만들기** → 유형 **웹 애플리케이션**
   - 승인된 JavaScript 원본: `https://<GitHub아이디>.github.io`
   - 승인된 리디렉션 URI: `https://<GitHub아이디>.github.io/<저장소이름>/goodnotes-viewer/` (끝의 `/`까지 정확히)
5. 만들어진 **클라이언트 ID**(`…apps.googleusercontent.com`) 복사

> 앱 설정 → 고급 → **리디렉션 URI**를 누르면 정확한 주소를 복사할 수 있습니다.
>
> 앱은 **테스트** 상태로 두세요. 드라이브 읽기 권한은 Google이 "제한된 범위"로 분류해서, 심사 없이 프로덕션으로 게시하면 오히려 막힐 수 있습니다. 7일쯤 지나 로그인이 풀리면 다시 연결하면 됩니다.

### 4. 휴대폰에서 연결
1. 갤럭시의 Chrome(또는 삼성 인터넷)에서 위 주소 열기
2. **설정** 버튼 → 클라이언트 ID 붙여넣기 → **저장하고 Google 드라이브 연결**
3. 굿노트 백업 폴더가 자동으로 선택됩니다 (여러 개면 직접 선택)
4. Chrome 메뉴(⋮) → **홈 화면에 추가 / 앱 설치**

클라이언트 ID를 매번 입력하기 번거로우면 `js/config.js`의 `DEFAULT_CLIENT_ID`에 넣어 두세요. (클라이언트 ID는 비밀 정보가 아닙니다.)

## 동작 방식 / 참고

- 권한은 `drive.readonly`(읽기 전용)만 요청합니다. 뷰어는 드라이브의 파일을 수정하거나 삭제하지 않습니다.
- 서버 없이 브라우저에서 Google API를 직접 호출합니다. 로그인 토큰은 1시간마다 만료되며, 앱을 열 때 자동으로(화면 깜빡임 정도로) 갱신됩니다.
- iPad에서 필기한 내용은 굿노트가 백업을 올린 뒤(보통 몇 분 이내)에 휴대폰에 나타납니다. iPad 굿노트가 백그라운드에서 오래 닫혀 있으면 백업이 늦어질 수 있습니다.
- 읽기 전용 뷰어입니다. 휴대폰에서 필기하거나 굿노트로 되돌려 보낼 수는 없습니다.
- 연결 전에는 **샘플 노트** 폴더로 화면을 미리 볼 수 있습니다.

## 파일 구조

```
goodnotes-viewer/
├── index.html            앱 화면
├── css/app.css           굿노트/iOS 스타일
├── js/app.js             문서·즐겨찾기·검색·설정 화면, 동기화
├── js/viewer.js          노트 보기 (확대/축소, 썸네일, 검색, 링크)
├── js/drive.js           Google 드라이브 로그인/목록/다운로드
├── js/store.js           설정·오프라인 저장소 (localStorage, IndexedDB)
├── js/pdf.js, ui.js, icons.js, config.js
├── sw.js, manifest.webmanifest   오프라인/홈 화면 설치
├── vendor/pdfjs/         PDF.js 4.10 (Apache-2.0)
└── demo/                 샘플 노트 PDF

android/                  위 폴더를 그대로 담는 안드로이드 앱 (WebView + Google 로그인)
.github/workflows/android.yml   APK 자동 빌드 → apk 브랜치
```

로컬에서 실행: `npx http-server goodnotes-viewer` 후 `http://localhost:8080` (드라이브 연결을 테스트하려면 이 주소도 OAuth 클라이언트의 원본/리디렉션 URI에 추가).
