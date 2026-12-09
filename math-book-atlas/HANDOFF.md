# Handoff: status and next steps

Last updated: 2026-12-09. Update this file whenever you stop working.

## Done

- **Data**: 178 books, 175 with chapter XP (2,074 stages, 92,764 XP), 32 fields in 5 eras,
  251 roads, 32 unlock rules, 11 quests. Still without chapters: `silver` (Silverman, *Complex
  Variables*), `weil` (title unclear), `cartan` (*Differential Calculus*) — only partial TOCs found.
- **List page** `index.html`: search (title, author, field, chapter titles), field chips, per-book
  stages, roads in/out with links, era and unlock condition per field.
- **Mac/phone app** (branch `winter-planner`, last pushed `5dd2d94`): renamed to Math Atlas for users
  (bundle id, storage and sync names unchanged); catalog-linked projects lock per-chapter XP; Atlas map
  home on Mac; pixel Atlas on the phone; roads, eras, unlocks, quests and next-challenge logic in Core.
  Linux checks: Core 110/110, phone `test-mobile.mjs` 26/26 (with `Tests/mobile-fixture.json`).
  **Not verified**: SwiftUI build and screens on a real Mac, Android device, Google Drive sync.
  The phone quests UI is marked partial.

## In progress

- **Website** `site/` (the user's current priority: "처음에는 일단 사이트로 구현해보자"). Requirements:
  - Full-screen pixel-art world map (no page scroll); zoom by wheel / pinch / buttons / keys, pan by
    drag/arrows; crisp integer pixel scaling; level of detail by zoom.
  - Finer pixel resolution than the phone version (16×16–24×24 sprites).
  - Map decorated like a real map: continents/islands per area, coastlines, sea, rivers, lakes,
    mountains, forests, province borders, bridges; compass rose, cartouche, scale bar.
  - Each field drawn in the style of its era (ancient, early modern/baroque, 19th c., belle époque,
    mid-20th c.) inside the overall medieval-map frame.
  - Settlements per book sized by XP; cleared = flag, in progress = marker, unexplored faded;
    "road ahead" from cleared books highlighted; locked fields under fog with padlock + requirement.
  - Whole UI in pixel style (panels, buttons, icons, HUD with level/XP/title), Galmuri font (OFL,
    vendored in `site/fonts/` with its licence).
  - Book panel with stage checklist, roads (with authors), Start/Clear; quest log; unlock/quest toasts;
    search; field list fallback; minimap; bookshelf of cleared books.
  - Progress stored locally (no accounts, no network) with export/import/reset.
  - Book icons: pixelated real covers from `site/covers/<id>.png` when present (see README), otherwise
    an original procedural cover in the series' colour family. No publisher logos reproduced.
  - Responsive: desktop and phone full-screen, bottom sheets on phone; keyboard and screen-reader access.
- **Pixel covers**: 140 books have a pixelated real cover (`site/covers/`, sources in `data/covers.csv`);
  Dummit–Foote uses the 3rd-edition cover the user supplied. Covers too plain to recognise (bare cloth
  bindings) are skipped automatically and get the site's drawn cover. The user said the icons need not
  match the exact edition, so no per-book review is needed; fix only covers that are clearly wrong.

## Next

1. Finish and test the website; show screenshots (desktop + phone, light + dark, zoom levels).
2. Covers: replace only ones the user points out as clearly wrong (exact editions not needed).
3. Tune unlock thresholds and quest conditions after real use.
4. Score `silver`, `weil`, `cartan` once full TOCs are found (`weil`: ask the user which book).
5. Later (user's plan): bring the website's map/UI back into the phone and Mac apps.

## Open questions for the user (app)

- Should a "refresh XP from catalog" action exist for already-linked books?
- When a project switches to a different book, should completed chapters be cleared?
- Should the phone page size (now large because the catalog is embedded) be reduced by loading the
  catalog separately?
