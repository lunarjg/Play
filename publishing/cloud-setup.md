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
2. **Scoped access** → **Full Dropbox** (사용자가 고른 GoodNotes 폴더를 읽어야 하므로 App folder로는 안 됨) → 이름 `Note Viewer`(다른 앱과 겹치면 `Note Viewer (lunarjg)`; 다른 회사 상표나 "Drop…"으로 시작하는 이름은 안 됨. 이름이 다르면 앱의 연결 해제 안내와 개인정보처리방침의 ‘Note Viewer’도 바꿔야 함)
3. **Settings** 탭
   - **App key**를 복사 (비밀값이 아님. App secret은 쓰지 않습니다)
   - **OAuth 2 → Redirect URIs**에 `io.github.lunarjg.noteviewer://dropbox/auth` 추가
     (콘솔이 이 형식을 받지 않으면 알려 주세요. `db-<App key>://1/connect` 형식으로 바꾸겠습니다)
   - **Allow public clients (Implicit Grant & PKCE)**: Allow
   - **Development users → Enable additional users** 클릭 (안 하면 개발자 본인 계정만 연결되고 심사자도 연결할 수 없음)
4. **Permissions** 탭: `account_info.read`, `files.metadata.read`, `files.content.read`만 체크 → Submit
5. **Branding**(선택): 앱 아이콘, 웹사이트 `https://lunarjg.github.io/noteviewer/`
6. 연결한 사용자가 **50명**이 되면 **2주 안에 Production 승인**을 받아야 합니다(못 받으면 새 연결이 막히고, 연결을 끊어도 풀리지 않음). 승인 요청은 50명 이후에 심사됩니다. 신청할 때 Full Dropbox가 필요한 이유를 적으세요: "다른 앱(GoodNotes 자동 백업)이 만든 폴더를 사용자가 골라 읽어야 해서 App folder로는 불가, 읽기 범위 3개만 사용". **Production 이후에는 앱 이름을 바꿀 수 없습니다.**

App key를 알려 주시거나 `android/app/build.gradle`의 `resValue 'string', 'dropbox_app_key', ''`에 넣고 push 하면 Dropbox가 켜진 빌드가 만들어집니다.
