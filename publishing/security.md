# 보안 점검 기록 (1.10.1)

앱은 서버가 없습니다. 노트는 Google 드라이브와 휴대폰 안에만 있으므로, 다른 사용자의 정보를 빼낼 수 있는 길은
① 악성 콘텐츠(PDF·파일 이름)로 앱 안에서 스크립트를 실행해 드라이브 토큰을 빼내기,
② 같은 휴대폰의 악성 앱이 공유(Intent)로 공격하기,
③ 저장소·알림·로그에서 새어 나가기 뿐입니다. 이 세 가지를 공격자 입장에서 시험했습니다.

## 시험한 공격 (scratchpad의 `sec/attack1.mjs`, `sec/attack2.mjs`로 재현)
| 공격 | 결과 |
|---|---|
| 드라이브 파일·폴더 이름, 계정 이름, PDF 본문·목차에 `<img onerror>`, `<svg onload>`, `<iframe>` 삽입 → 19개 화면 순회 | 실행 0건 (모두 글자로 표시) |
| PDF 안의 `javascript:`, `intent:`, `file:` 링크 | 링크로 만들어지지 않음 |
| 주소(#/doc/…, #/docs/…), OAuth 오류 값에 스크립트 삽입 | 실행 0건 |
| (최악 가정) HTML이 화면에 들어간 경우: 인라인 스크립트, 이벤트 속성, `javascript:` 링크, 외부 iframe, form 전송 | CSP가 모두 차단 |
| (최악 가정) 스크립트가 이미 실행 중일 때 fetch·이미지·WebSocket·form으로 토큰 전송 | 공격 서버에 도달한 요청 0건. 단, 1.10.4까지는 같은 Google 도메인의 업로드 API(공격자 드라이브로 업로드)와 WebRTC가 열려 있었음 → 1.11.0에서 막음 (아래) |

## 보완한 것
- **Content-Security-Policy** (index/privacy/licenses + 앱이 내려주는 모든 파일 헤더): 우리 스크립트만 실행, 네트워크는 Google 드라이브 API·썸네일만.
- **앱(WebView) 네트워크 허용 목록**: www.googleapis.com은 **GET `/drive/v3/…`만**(업로드 등 다른 API 불가), oauth2.googleapis.com은 `/revoke`만, *.googleusercontent.com은 읽기만. 나머지는 403. WebRTC 객체는 앱 시작 때 제거.
- **외부 링크**: 사용자가 직접 탭했을 때만, http/https/mailto만, 브라우저 앱(BROWSABLE)으로만 엽니다. 스크립트가 외부 페이지로 보내는 것은 불가.
- **JS 브리지 축소**: 쓰지 않던 `openExternal` 제거. 다운로드 저장은 PDF/PNG/ZIP과 맞는 확장자만.
- **공유받은 파일**: 다른 앱의 `content://`만 받음. `file://`나 이 앱 자신의 provider는 거부 (앱 비공개 파일을 "가져오기"로 꺼내는 공격 차단). WebView의 content:// 접근도 끔.
- **잠금 화면 알림**: 노트 이름은 잠금 해제 후에만 표시.
- **웹 OAuth state**: `Math.random()` → `crypto.getRandomValues` (로그인 CSRF·토큰 주입 방지).
- 인라인 이벤트 속성 제거, 드라이브 썸네일은 googleusercontent.com 주소만 사용.

## 확인했지만 문제없음
- 토큰·노트는 앱 전용 저장소에만 있음. 로그에 토큰 출력 없음. SSL 오류 무시 코드 없음. WebView 디버깅 꺼짐(릴리스).
- `/bg/`, `/shared/`, `/assets/` 경로는 앱 내부 WebView에서만 열리고 경로 조작 불가.
- PDF.js 4.10.38 (CVE-2024-4367 수정 이후 버전) + `isEvalSupported: false`.
- GitHub Actions: push에서만 실행(외부 PR로 실행 불가), 비밀값은 환경 변수로만 전달.

## 서명 키 교체 (1.10.3)
- 저장소에 들어 있던 개발용 키(`android/app/noteviewer.keystore`)와 비밀번호를 **삭제**했습니다. 이제 저장소에는 어떤 서명 키도 없습니다.
- 새 키(RSA 4096)는 GitHub Secrets에만 두고, CI가 빌드할 때만 꺼냈다가 바로 지웁니다. 키가 없으면 빌드가 멈춥니다(서명 안 된/엉뚱한 키의 APK가 나가지 않음).
- 남은 일(👤): Google Cloud에 새 SHA-1 등록 → 기존 앱 삭제 후 새 APK 설치 → 예전 키의 Android 클라이언트 삭제 (README 2번).
  이 세 단계를 마치면 git 기록에 남은 예전 키로는 설치된 앱을 덮어쓸 수도, 드라이브 로그인을 받을 수도 없습니다.

## 리뷰어 5명 교차 검토 (1.11.0)
보안·Android·웹 로직·정책·UX 관점의 독립 리뷰 후, 재현·확인된 것만 고쳤습니다.
- 보안: 네트워크 허용 목록을 메서드·경로까지 제한, WebRTC 제거, 공유 파일 300MB 상한, Android 백업·기기 이전에서 앱 데이터 제외(`allowBackup=false` + `data_extraction_rules.xml`),
  CI의 외부 Action을 커밋 SHA로 고정, 연결 해제 시 Google에 권한 철회 요청 + 백그라운드 파일 삭제, 프로필 사진 정보 요청 중단.
- Android: 인증 콜백이 종료된 화면에서 실행되던 충돌, WebView 상태 복원 실패 시 빈 화면, 백그라운드 동기화 index 경합, 앱 사용 중 중복 다운로드, 작업 중단 신호 무시, 내보내기 도중 종료 시 남는 파일, 잘못된 공유 인텐트로 인한 충돌.
- 남은 참고 사항: 웹 버전을 `*.github.io`에 올릴 경우 같은 사용자 사이트의 다른 페이지와 저장소(origin)를 공유하므로 전용 도메인을 쓰세요. 서명 키를 GitHub "Environment"에 넣어 특정 브랜치에서만 쓰게 제한하는 방법도 있지만, 비공개 저장소에서는 GitHub Pro(유료)가 필요합니다. 저장소에 쓰기 권한이 본인뿐이면 지금 방식(저장소 Secrets)으로 충분합니다.

## 1.12.0 추가 기능 점검
- **필기 검색**: 새 브리지 메서드 `ocr(id, base64Jpeg)` 하나. 입력은 이미지(JPEG) 문자열뿐이며 16MB를 넘으면 거부하고, 디코딩에 실패하면 오류만 돌려줍니다.
  결과는 `JSONObject.quote`로 감싸 문자열로만 페이지에 전달되므로 스크립트로 해석되지 않습니다. 인식된 글자는 화면에 넣을 때 모두 이스케이프합니다.
  ML Kit는 Google Play 서비스 안에서 돌고, WebView의 네트워크 허용 목록·CSP는 바뀌지 않았습니다.
- **두 페이지 보기·어두운 페이지**: 화면 배치와 CSS만 바뀌어 보안 영향이 없습니다.

## 1.13.0 추가 기능 점검
- **홈 화면 위젯**: `ResumeWidget` 리시버는 시스템이 위젯 갱신을 보내야 해서 exported입니다(APPWIDGET_UPDATE만 받음). 위젯 내용은 페이지가 `setWidget`으로 넘긴 값만 쓰며, 항목 3개·이름 200자·표지 2MB로 자르고 노트 id는 정해진 문자만 허용합니다.
- **위젯 탭(`OPEN_NOTE` 인텐트)**: MainActivity가 exported라 다른 앱도 이 인텐트를 보낼 수 있지만, 하는 일은 앱 안에서 그 노트로 이동하는 것뿐입니다. id는 정규식으로 검사하고 페이지는 1~100000으로 제한하며, 값은 `JSONObject`로 만들어 `takeOpenNote`로 문자열로만 넘깁니다.
- **여러 계정**: `addAccount`는 시스템 계정 선택 화면만 띄우고(`GET_ACCOUNTS` 권한 없음), 고른 계정에 대해 Google 동의 화면을 거쳐 토큰을 받습니다. 토큰 요청은 계정 이름을 지정해서(`setAccount`) 다른 계정의 토큰과 섞이지 않습니다. 백그라운드 확인도 계정마다 따로 토큰·변경 기록을 씁니다.
- **ML Kit**: Google Play 서비스의 글자 인식(1.12.0). 새로 추가된 권한은 없습니다.

## 1.14.0 추가 기능 점검
- **자동 목차**: 새 권한·브리지·네트워크 없음. PDF에서 읽은 제목은 `esc()`로 이스케이프해 화면에 넣습니다. 결과는 기기의 IndexedDB(`texts` 저장소, `toc:<id>`)에만 보관하고, 오프라인 사본 삭제·필기 검색 끄기 때 함께 지웁니다.

## 1.15.0 추가 기능 점검 (GitHub 공개 저장소)
- **로그인·토큰 없음**: 공개 저장소만 읽고, GitHub 계정·OAuth·토큰을 쓰지 않습니다. 새 Android 권한도 없습니다.
- **네트워크 허용 목록**: 페이지가 직접 부를 수 있는 GitHub 주소는 `api.github.com`의 `GET /repos/…`(이름이 바뀐 저장소의 `/repositories/…` 포함)뿐입니다. CSP: 앱(WebView) 헤더에는 api.github.com만 추가했고, 웹 버전용 meta CSP에는 raw.githubusercontent.com·media.githubusercontent.com도 있습니다(브라우저에는 /gh 경로가 없음). 앱 안에서는 두 정책이 함께 적용돼 api.github.com만 열립니다.
  파일은 앱 내부 경로 `/gh?u=…`를 거쳐 받으며, 앱(`GitHub.isFileUrl`)이 다음 형식만 허용합니다: `raw.githubusercontent.com/<owner>/<repo>/<커밋 SHA>/…`,
  `media.githubusercontent.com/media/<owner>/<repo>/<커밋 SHA>/…`(Git LFS), `github.com/<owner>/<repo>/releases/download/<tag>/<file>`. 쿼리 문자열과 `.`·`..` 경로 조각은 거부합니다. 500MB가 넘는 파일은 받지 않고, 150MB가 넘는 GitHub 파일은 자동으로 미리 받지 않습니다.
  리디렉션은 직접 따라가며 `github.com`·`api.github.com`·`*.githubusercontent.com`으로만 갈 수 있습니다(최대 6번).
- **받은 데이터**: 저장소·파일 이름은 모두 `esc()`로 이스케이프해 화면에 넣고, 노트 id는 해시(`gh:` + 영숫자)라 링크·위젯·파일 이름에 경로 문자가 들어가지 않습니다.
  저장소당 PDF 2000개, 릴리스 파일 100개, 백그라운드 응답 16MB로 제한합니다.
- **요청 한도**: 로그인 없는 호출은 GitHub가 네트워크(IP)당 시간당 약 60회로 제한합니다. 앱 화면은 15분마다(저장소가 많으면 더 드물게, 시간당 약 30회 이내; 당겨서 새로고침은 30초마다),
  백그라운드는 30분 이상 간격으로(시간당 약 20회 이내, 앱이 화면에 있으면 쉼) 저장소당 1번, 릴리스도 따라가는 저장소는 2번 확인하고, 바뀌었을 때만 파일 목록을 1번 더 읽습니다.
  저장소는 10개까지 추가할 수 있습니다. 한도에 걸리면 앱 화면은 GitHub가 알려 준 시각(1분~1시간)까지, 백그라운드는 1시간 동안 호출하지 않습니다.
  한 저장소의 오류는 다른 저장소 확인을 막지 않고, 같은 노트에 대한 알림은 앱을 열 때까지 다시 울리지 않습니다. 백그라운드 요청은 User-Agent를 `NoteViewer (Android)`로 보내 기기 모델을 알리지 않습니다.
- **남은 위험**: 스크립트가 주입되면 아무 공개 저장소의 릴리스 파일 다운로드 횟수로 소량의 정보를 흘릴 수 있는 경로가 이론상 있습니다(CSP와 이스케이프가 1차 방어선). GitHub의 PDF는 다른 사람이 만든 파일이므로 PDF.js `isEvalSupported:false`를 그대로 쓰고, 저장소·파일 이름의 이스케이프를 `<b>` 같은 이름으로 시험했습니다.
