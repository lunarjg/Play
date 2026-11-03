# 다른 클라우드 연동 준비 👤

| 클라우드 | 앱 등록 | 상태 |
|---|---|---|
| Microsoft OneDrive | 필요 ([`onedrive-setup.md`](onedrive-setup.md)) | 클라이언트 ID를 넣기 전까지 숨겨짐 |
| Dropbox | 필요 (아래) | App key를 넣기 전까지 숨겨짐 |
| 네이버 MYBOX | **필요 없음** (사용자가 MYBOX에서 개인 액세스 토큰을 만들어 붙여 넣음) | 항상 켜짐 |
| WebDAV (Nextcloud, ownCloud, Synology, pCloud, Koofr 등) | **필요 없음** (서버 주소·사용자 이름·앱 비밀번호) | 항상 켜짐 |
| iCloud Drive, Google 포토 등 | 공개 API가 없어 연결할 수 없음 | — |
| Box | 앱 비밀(client secret)이 필요해 서버 없는 앱에서는 안전하게 쓸 수 없음 | — |

## Dropbox 앱 등록 (약 3분, 무료)
1. https://www.dropbox.com/developers/apps → **Create app**
2. **Scoped access** → **Full Dropbox** (사용자가 고른 GoodNotes 폴더를 읽어야 하므로 App folder로는 안 됨) → 이름 `Note Viewer`(다른 앱과 겹치면 `Note Viewer for GoodNotes` 등)
3. **Settings** 탭
   - **App key**를 복사 (비밀값이 아님. App secret은 쓰지 않습니다)
   - **OAuth 2 → Redirect URIs**에 `io.github.lunarjg.noteviewer://dropbox/auth` 추가
     (콘솔이 이 형식을 받지 않으면 알려 주세요. `db-<App key>://1/connect` 형식으로 바꾸겠습니다)
   - **Allow public clients (Implicit Grant & PKCE)**: Allow
4. **Permissions** 탭: `account_info.read`, `files.metadata.read`, `files.content.read`만 체크 → Submit
5. **Branding**(선택): 앱 아이콘, 웹사이트 `https://lunarjg.github.io/noteviewer/`
6. 사용자 500명이 넘기 전에 **Production 승인 신청**(Settings → Production status → Apply). 그 전에는 개발 모드로 500명까지 쓸 수 있습니다.

App key를 알려 주시거나 `android/app/build.gradle`의 `resValue 'string', 'dropbox_app_key', ''`에 넣고 push 하면 Dropbox가 켜진 빌드가 만들어집니다.
