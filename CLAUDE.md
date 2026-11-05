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
While Codex is unavailable (usage limit), an adversarial reviewer agent stands in; when the owner
says Codex works again, run the Codex adversarial review on every range below, fix what is real,
and clear this list:
- 1.20.0 — `972eefb..0572104` (Word → PDF conversion): the first Codex run stopped at capacity; rerun
(1.19.0 and 1.21.0 were reviewed by Codex in 1.22.0; their findings are fixed, see `publishing/security.md`.)

## Project facts
- Web app in `goodnotes-viewer/` (vanilla ES modules, no build), bundled into the Android app
  (`android/`, WebView + JS bridge `GNVNative`). Strings: `goodnotes-viewer/js/i18n.js`.
- Local test server: `cd goodnotes-viewer && npx http-server -p 8765 -s -c-1 .`;
  Playwright: `import { chromium } from '/opt/node22/lib/node_modules/playwright/index.mjs'`.
- CI (`.github/workflows/android.yml`) builds and signs with the upload key from GitHub
  Secrets and publishes `NoteViewer.apk` / `NoteViewer.aab` on the `apk` branch.
  Upload key SHA-1: `19:22:1C:D8:41:D8:76:81:85:79:F8:4D:A9:89:D4:E0:0E:8F:10:E9`.
- Bump `versionCode`/`versionName` (`android/app/build.gradle`), `APP_VERSION`
  (`goodnotes-viewer/js/config.js`) and `VERSION` (`goodnotes-viewer/sw.js`) together.
