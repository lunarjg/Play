# Math Atlas: notes for agents continuing this work

This file is the handoff record for any coding agent (Codex, Claude Code, …) picking up the work.
Read it first, then `math-book-atlas/README.md` for data formats and `math-book-atlas/HANDOFF.md`
for the current status and next steps. Keep `HANDOFF.md` up to date when you stop.

## What this is

A study game for an undergraduate/graduate math major. Real textbooks are scored chapter by chapter
with XP; fields of mathematics are regions on a pixel-art world map; books are settlements joined by
roads (prerequisite / next book / cross-field bridge); fields unlock as you earn XP; quests give titles.

It started as "Winter Planner" (a macOS + phone planner) and is being reshaped into **Math Atlas**.
Current plan from the user: **build it as a website first**, then the phone app and the Mac app later.

## Where things live

| Branch | Contents |
|---|---|
| `claude/friendly-hopper-ofbvjq` | `math-book-atlas/`: the data (books, chapter XP, roads, eras, unlocks, quests), the build, the list page, the pixel covers and the **website** in `math-book-atlas/site/`. |
| `winter-planner` | The Swift/SwiftUI Mac app + phone web page (`WinterPlanner/`). Has the Math Atlas rename, Atlas map (pixel), roads, unlocks and quests in Core, partly on the phone. Paused while the website is built. |
| `main` | Not ours to change. |

## Standing rules from the user

- Never commit directly to `main`.
- Never use real personal schedules or research data in tests; fixtures must be synthetic.
- Report steps that need a real device or account approval (Mac build/UI, Android device, Google Drive
  sync) separately from mock/automated test results. Say plainly what was not verified.
- Commit in small, well-described steps and keep `math-book-atlas/HANDOFF.md` current so another agent
  can continue.
- User-facing replies are in Korean; repository docs may be Korean or English.

## How to build and check

```bash
cd math-book-atlas
python3 build.py          # validates data, writes books.csv, chapter-xp.csv, math-books.sqlite,
                          # catalog.json, index.html and site/catalog.js
```

The build fails loudly on: unknown book or field ids, duplicate chapter numbers, road loops, unknown
road kinds, unlock rules referring to unknown fields, unlock thresholds above the XP a field holds,
and fields unreachable from the starting ones.

- List page: open `math-book-atlas/index.html` (self-contained).
- Website: open `math-book-atlas/site/index.html` (works from `file://`; no build step, no runtime CDN).
  Tests: see `math-book-atlas/site/tests/` (Playwright, Chromium).
- Mac/phone app (branch `winter-planner`): see `WinterPlanner/README.md` and `WinterPlanner/VERIFICATION.md`.
  On Linux the Core checks can be compiled with a Swift toolchain by copying `Sources/Core/*.swift` and
  `Tests/CoreChecks.swift`, replacing `import Combine` with a tiny `ObservableObject`/`@Published` shim
  (test-only), then `swiftc -parse-as-library … -o CoreChecks && ./CoreChecks`.
  Phone checks: `node WinterPlanner/Scripts/test-mobile.mjs WinterPlanner/Tests/mobile-fixture.json`.

## Sources that worked / did not (for finding tables of contents)

Worked: zbMATH API, Crossref `works?filter=isbn:…,type:book-chapter` (rate-limited, wait seconds
between calls), ProofWiki "Book:" pages, Yes24 `#infoset_toc`, Cambridge TOC PDFs
(`assets.cambridge.org`), Göttingen library TOC scans (`gbv.de/dms/…pdf`), Princeton University Press
book pages, author-hosted PDFs, Open Library (covers).
Blocked or not to be used: Springer Link (bot check), Wiley, AMS bookstore, Kyobo, Cloudflare-protected
catalogs, archive.org lending, the Wayback Machine, unofficial PDF copies.
