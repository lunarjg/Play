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
| (최악 가정) 스크립트가 이미 실행 중일 때 fetch·이미지·WebSocket·form으로 토큰 전송 | 공격 서버에 도달한 요청 0건 |

## 보완한 것
- **Content-Security-Policy** (index/privacy/licenses + 앱이 내려주는 모든 파일 헤더): 우리 스크립트만 실행, 네트워크는 Google 드라이브 API·썸네일만.
- **앱(WebView) 네트워크 허용 목록**: www.googleapis.com, oauth2.googleapis.com, *.googleusercontent.com 외의 요청은 403.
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

## 사용자 조치가 필요한 남은 위험
- **개발용 서명 키(`android/app/noteviewer.keystore`)와 비밀번호가 저장소에 있음.** 저장소를 볼 수 있는 사람은 같은 서명의 가짜 업데이트 APK를 만들 수 있습니다.
  Play 버전은 별도의 업로드 키·Play 앱 서명 키를 쓰므로 영향이 없습니다. 저장소를 공개하거나 다른 사람을 초대하기 전에 키를 교체하세요 (README의 "보안 주의").
