# Note Viewer (노트 뷰어) — working rules

## Every update gets a 4-reviewer pass (the owner's standing request)
Whenever you change the app (a feature, a fix, a version bump with code changes), before the
APK is handed over:
1. Commit and push the change, then start **4 independent reviewer agents in parallel**, each
   reviewing the diff since the last reviewed commit (`git diff <last reviewed>..HEAD`):
   - **Android & security**: `android/` (bridge methods, intents, widget, SyncWorker, manifest),
     anything a hostile PDF/file name or another app could abuse, compile risks (no local SDK —
     CI compiles), crashes, lifecycle.
   - **Web logic**: `goodnotes-viewer/js` correctness — migrations of stored data, races,
     regressions for the single-folder/single-account case, XSS (escape everything that reaches
     innerHTML), stale data. Reproduce with Playwright where possible.
   - **UX, accessibility & i18n**: 5 languages (ko, en, ja, zh, es) at 360/384 px, tablet and
     foldable widths, light/dark, wording, touch targets (≥ 40 px), screen readers, Android
     widget/resources.
   - **Policy & docs**: `goodnotes-viewer/privacy.html` (+ the public copy in the
     `lunarjg/lunarjg.github.io` repo, `noteviewer/`), `publishing/*.md` (Data safety, OAuth
     verification, store listing, security log), Google Play / Google API User Data policy.
2. Verify each finding against the code (reproduce when possible); fix only what is real,
   test, commit, push, wait for CI, then send the APK (and AAB when relevant).
3. **Last, an adversarial Codex review** (the owner's request): run OpenAI Codex through the
   codex-plugin-cc companion script in adversarial-review mode on the same diff, e.g.
   `node <codex-plugin-cc>/plugins/codex/scripts/codex-companion.mjs adversarial-review --base <last reviewed> --wait "<focus>"`
   (clone https://github.com/openai/codex-plugin-cc; install `@openai/codex`; the owner logs in with
   `codex login --device-auth`). Verify its findings like the others and fix what is real.
4. Tell the owner in Korean what the reviewers found, what was fixed, and what was left and why.

## Codex reviews still owed
None: everything through 0.31.0 was reviewed by Codex (findings fixed, see `publishing/security.md`).
If Codex is unavailable again, an adversarial reviewer agent stands in and the skipped ranges are
listed here until Codex reviews them.

## Project facts
- Web app in `goodnotes-viewer/` (vanilla ES modules, no build), bundled into the Android app
  (`android/`, WebView + JS bridge `GNVNative`). Strings: `goodnotes-viewer/js/i18n.js`.
- Local test server: `cd goodnotes-viewer && npx http-server -p 8765 -s -c-1 .`;
  Playwright: `import { chromium } from '/opt/node22/lib/node_modules/playwright/index.mjs'`.
- CI (`.github/workflows/android.yml`) builds and signs with the upload key from GitHub
  Secrets and publishes `NoteViewer.apk` / `NoteViewer.aab` on the `apk` branch.
  Upload key SHA-1: `19:22:1C:D8:41:D8:76:81:85:79:F8:4D:A9:89:D4:E0:0E:8F:10:E9`.
  Play app signing (hybrid, three keys, each its own Android OAuth client): deployment `09:85:28:95:…:2D:D5`,
  hybrid classical `A0:98:0A:09:…:80:79`, hybrid PQC `65:77:5D:46:…:11:53` (see `publishing/play-console.md`).
- Bump `versionCode`/`versionName` (`android/app/build.gradle`), `APP_VERSION`
  (`goodnotes-viewer/js/config.js`) and `VERSION` (`goodnotes-viewer/sw.js`) together.
