# Handoff: status and next steps

Last updated: 2026-12-10 (chapter challenges, weighted geography and Combinatorics Island). Update this file whenever you stop working.

## Current website

- The map has seven continents and two islands. The combinatorics field and its eight books moved
  from Foundations onto Combinatorics Island. Discrete Mathematics stays on Tutorial Island.
  Concrete Mathematics now leads to Stanley, in addition to the existing road to Flajolet–Sedgewick.
- Book territory scales with chapter count, XP and curriculum links. Outgoing prerequisite links
  carry the most weight. A field's era scales book radius from 1.00 (mid-20th century) to 1.30
  (ancient). Select a settlement to see the boundary of its patch of land.
- Chapters with banks require a perfect two- or three-question attempt to clear. Missing banks are
  marked in the chapter list. Previous saved XP, chapter ids and exports retain their format.
  Run `node site/tests/questions.test.cjs` to see current coverage. Full tutorial coverage includes
  35 primary-field books plus five books cross-listed in tutorial fields (40 books, 523 chapters).
  All 119 chapters of the eight combinatorics books and all six Pugh chapters also have banks.
  West belongs to both selections. Across the catalog, 48 books have playable challenges for
  all 640 of their chapters, with 1,645 distinct question prompts. The remaining scored chapters
  await authoring.
- Invite-only account software is in `server/` (Node 24, persistent SQLite) and the online part of
  the friends panel. Public hosting requires an HTTPS origin and a persistent volume. The
  previously published private Claude artifact is a separate build. A share code still works
  offline. Chapter progress stays on the device, and server friends see only a player's explicitly
  shared nickname, title, level and total XP.

- New accounts require an operator-issued link by default. Set `ATLAS_REGISTRATION=public` and restart
  to enable signup from the ordinary site URL. Set it to `invite` to return to invitations. Run `node server/index.mjs invite` on the host
  using the running server's database and canonical origin. Invites expire after seven days.
  A successful signup consumes one invite atomically. Existing accounts use the usual login.

## Verification of this website build

- Catalog build, all chapter bank checks, synthetic map geometry checks, and actual island membership
  passed. The complete site served by the Node application passed 62 desktop/mobile Chromium checks.
- Eight server integration tests passed, including invite expiry, simultaneous redemption and persistence across restart. Two isolated Chromium
  sessions passed signup, login, friendship transitions and profile sharing/revocation. The production
  Docker image built and answered its health endpoint.
- The standalone offline HTML was tested from a local HTTP server with zero auxiliary requests, on
  desktop and mobile Chromium. The Cloud browser blocks direct file navigation by policy.
  Public HTTPS deployment and physical phone testing are still pending.

## Earlier planner verification

- Website baseline `ac3b013`. A clean catalog rebuild produced the totals below. All staged books
  already have scores and roads. The user confirmed that `weil` should stay on hold until its title
  is identified. Silverman and Cartan still need complete chapter lists.
- App baseline `65730dc`, tested with synthetic data on Linux. Swift Core (using a Combine shim)
  passed 110 checks, the phone passed 26, and the release ZIP passed 3. The embedded 178-book phone
  catalog matched the Mac catalog on that branch.
- In mobile Chromium, logging 25 minutes on the synthetic Jones Polynomial project and completing
  one item earned 15 XP in the desktop core. Re-importing the queue after restart kept it at 15.
  Marking a second item complete on the phone while cancelling it on the desktop kept it cancelled
  and showed “Status changed on Mac” with the item name. Both queues emptied after acknowledgement.
  The same checks passed with the packaged Apps Script and a simulated Drive transport, including
  loss of the server reply before a retry. Real macOS, Android and Google Drive remain untested
  in this run.

## Done

- **Data**: 435 books, 432 with chapter XP (5,451 stages, 245,557 XP), 55 fields in 5 eras,
  550 roads (none held), 55 unlock rules, 357 quests (none held). Still without chapters: `silver`
  (Silverman, *Complex Variables*), `weil` (title unclear), `cartan` (*Differential Calculus*) — only
  partial TOCs found. `weil` is also the only book without a road.
- **additions-5** (2026-12-10): 201 staged books scored (2,753 chapters, 121,213 XP), including the
  36 tutorial-island books (482 chapters, 9,793 XP; 10–30 XP per chapter). Category lines added.
  Label fixes noted in each book's notes: `apostol-c1` intro parts 2–4 merged into stage 0,
  `polya` Part Ia–Ic merged into Part I, `engelking` intro relabelled 0. Nine of the staging files it
  used were still untracked when scored (bbi-metric, bridson-haefliger, davenport-mnt, egno-tensor,
  gromov-metric, heinonen-metric, iwaniec-kowalski, papadopoulos-metric, sontag-mct).
- **additions-6** (2026-12-10): the last 56 staged books (operator-alg, geom-top, spectral incl.
  Reed–Simon I–IV, statistics, symplectic, numerical, quantum-alg, logic, …), 624 chapters, 31,480 XP.
  `reed-simon-3` is one heavy stage (XI, 90 XP).
- **Roads for additions-5/-6** (2026-12-10): 298 roads (243 next, 43 prereq, 12 bridge) at the end of
  `data/roads.txt`, grouped by field: study order inside each field, tutorial books into the core fields,
  a few bridges. Every staged file in `data/staging/toc/` is now scored.
- **List page** `index.html`: search (title, author, field, chapter titles), field chips, per-book
  stages, roads in/out with links, era and unlock condition per field.
- **Mac/phone app** (branch `winter-planner`, last checked `65730dc`): renamed to Math Atlas for users
  (bundle id, storage and sync names unchanged); catalog-linked projects lock per-chapter XP; Atlas map
  home on Mac; pixel Atlas on the phone; roads, eras, unlocks, quests and next-challenge logic in Core.
  Linux checks: Core 110/110, phone `test-mobile.mjs` 26/26 (with `Tests/mobile-fixture.json`).
  **Not verified**: SwiftUI build and screens on a real Mac, Android device, Google Drive sync.
  The phone quests UI is marked partial.

## In progress

- **Website** `site/` (the user's current priority: "처음에는 일단 사이트로 구현해보자"). See `site/README.md`.
  - **Working (covered by `site/tests/site.test.cjs`)**:
    - Full-screen canvas map with no page scroll. Zoom by wheel (anchored at the cursor), pinch,
      buttons and keys; pan by drag and arrows; fit with `0`. The zoom snaps to whole device pixels.
    - Level of detail: continents and field names when far, field names (plus requirement and
      "곧 도착" plaques) in the middle, author/title labels and mini cover banners when near.
      Plaques do not overlap each other or the HUD; the fit view keeps clear of the HUD.
    - Deterministic world: 7 continents (Foundations, Algebra, Representations, Analysis,
      Geometry & Topology, Number Theory, Applied Mathematics) plus **Tutorial Island** and **Combinatorics Island**.
      All 55 fields are placed; empty fields show a building site and a "곧 도착" plaque.
      The map has coasts, shallows and waves, lakes, rivers, hills, mountains, forests, province
      borders, bridges and ferries, settlements in their era's style, frame, cartouche, compass,
      scale bar, ships and a sea serpent.
    - Status on the map: cleared books get a flag, in-progress books a bobbing marker (still under
      reduced motion), the road ahead is red and gold, and locked fields sit under fog with a padlock,
      signpost and requirement plaque.
    - Pixel 9-slice HUD (level, XP bar, title, short "다음:" challenge). Panels: book (stages
      list, Start / next-chapter challenge, roads in/out with authors), field (era, requirement
      bars, rank, suggestions, books), quest log (tutorial checklist, next challenges, quests,
      per-field ranks and special titles collapsed, title picker grouped by kind), bookshelf, field
      list fallback, data (export/import/reset).
    - Toasts: +XP, level up, unlock, quest/rank/title, "권장 선행 미충족" once per locked field.
      Also search (books, authors, chapter titles, fields), road tooltip, minimap.
    - Progress in localStorage. XP is locked at clear time and earned once. `last` remembers the last
      book touched, so a returning player starts in that region; a new player starts on the Tutorial
      Island with the tutorial card (skippable).
    - Phone (390×844): bottom sheets, 44px toolbar targets, compact tutorial card. Dark mode uses the
      night palette.
    - Covers: `covers/<id>.png` when listed, else procedural covers; gold check and ribbon overlays.
  - **Parchment look (2026-12-10)**: the user asked for a map like an old medieval map on brown paper.
    - Paper grain, stains and a fold.
    - Ink coastlines with hachures and ripple lines.
    - Portolan rhumb lines from two compass roses with a fleur-de-lis.
    - Molehill mountains, ink trees and hatched lakes.
    - Province borders hand-tinted by era.
    - Settlements: unexplored ones in faint pencil, red pennants for cleared books, red pins for books
      in progress.
    - Locked fields: terra incognita with a dragon, a wax seal and a red requirement ribbon.
    - Labels as ribbon and halo text; parchment UI with wax-seal buttons; candle-lit dark mode.
    - A repeating sea-paper tile fills the screen beyond the map at every zoom, so the far view has no
      empty background, and the screen edge looks worn.
  - **Artifact host**: the site is published as a private Claude artifact.
    - In-page dialogs instead of `confirm()`.
    - Progress copy to the clipboard, with a select-to-copy fallback.
    - Import from a file or from pasted text.
    - No remote fetch; friend codes are copy/paste only.
    - `<meta name="claude:search">` follows `<title>`.
  - **Friends** (`js/friends.js`, see `site/README.md`):
    - Local profile and share codes (`MA1.`).
    - Strict validation; compare view; map pennants and footprints (toggle per friend); friends on the
      book panel.
    - Social titles; export and reset include friends.
    - **No live sync**: codes must be re-shared to update. A backend option is future work.
  - Previous run: `site/tests/site.test.cjs` passed 57/57 in Chromium over localhost after adding an
    offline compass favicon. Desktop and phone layouts used synthetic progress. See `site/README.md`
    for the server URL and browser executable options.
  - **Not verified**:
    - Safari/Firefox and real phones (only Chromium with phone emulation).
    - Screen reader output (aria labels and the list fallback exist but were not tried with VoiceOver
      or NVDA).
    - Trackpad pinch on macOS (handled as ctrl+wheel, not tried on a device).
  - **Known gaps / ideas**:
    - Settlement sprites are 16×14 (towers and huts smaller), not 24px.
    - Labels are skipped rather than moved when they collide.
    - Night map is quite dark at the far zoom.
    - The base map is regenerated on every load (about 2 s in Chromium).
- **Pixel covers**: 140 books have a pixelated real cover (`site/covers/`, sources in `data/covers.csv`);
  Dummit–Foote uses the 3rd-edition cover the user supplied. Covers too plain to recognise (bare cloth
  bindings) are skipped automatically and get the site's drawn cover. The user said the icons need not
  match the exact edition, so no per-book review is needed; fix only covers that are clearly wrong.

## Tutorial island and titles (added 2026-12-09)

- User: "칭호도 더 늘려보고, 미적분학, 이산수학 등 교양서적도 추가하자. 약간 튜토리얼 느낌".
- New tutorial fields (open from the start): calculus, proofs, discrete, ode, prob-intro.
- Titles: 5 rank titles per field (입문자 → 정복자), one special title per field, more quests,
  and a 6-step tutorial quest chain. 215 quests generated; 9 held until tutorial books are scored.
- Done 2026-12-10: the intro books below are scored in additions-5. Was: research agent collecting TOCs for intro books (Stewart, Spivak, Apostol, Strang,
  OpenStax, Velleman, Hammack, Rosen, Epp, Concrete Mathematics, Boyce–DiPrima, Ross, Blitzstein–Hwang …)
  into `data/staging/toc/`. Then: score them (intro chapters mostly 10–25 XP), add roads from the
  tutorial island to the core fields, and make linear algebra / basic analysis / elementary number
  theory / set theory recommend tutorial XP first (soft locks).

## arXiv field expansion (added 2026-12-09)

- User: "전공 서적도 더 서칭해보고 없는 책들 더 채워" with the arXiv math category list.
- 18 new fields added (categories.txt, unlocks.txt with soft unlocks and special titles):
  classical-ode, combinatorics, dynamical, general-math, history, info-theory, logic, math-phys,
  metric-geom, analytic-nt, numerical, operator-alg, optimization, quantum-alg, spectral, statistics,
  symplectic, geom-top. arXiv categories already covered map to existing keys (AG→alg-geom,
  AT→alg-top, AP→pde, CT→category, AC→commutative, CV→complex/scv/riemann-surfaces, DG→diff-geom,
  FA→functional, GN→point-set, GR→group-theory/finite-groups, KT→k-theory/homological,
  NT→elem-nt/alg-nt/modular/analytic-nt, PR→probability, RT→rep-*, RA→rings).
- The new-field and tutorial batches were scored in additions-5 and additions-6. Their roads are in
  `data/roads.txt`. Revisit field unlock thresholds after observing real use.

## Online hosting (added 2026-12-10)

- The website is published as a **private Claude artifact** (owner-only until the user shares it from claude.ai):
  slug `36bf53e5-8562-47ce-a95c-c63c248e8d01`, https://claude.ai/artifact/7m77oPH9tSFKozevGRYoqr .
  Version 3 (2026-12-10) = world-continent layout + friends + host fixes, commit `4628dc7`. Version 2 = parchment map, commit `bc093c7`, plus the meta tag. Version 1 was commit `b285d02` (last version passing `site.test.cjs`, before the parchment restyle),
  with `<meta name="claude:search">` added and `tests/`, `README.md` left out.
- Republish: copy `site/` without `tests/` and `README.md`, then `publish_files` with slug and base_version
  (`mode: "replace"` if files were removed). Only the artifact's owner account can publish; Codex cannot.
- Artifact host limits: no alert/confirm/prompt, no downloads (offer a Copy button), only plain `#name`
  hashes (friend codes = copy/paste), no remote fetch, localStorage per viewer and browser.
- Custom domain: Claude/Codex cannot buy one. Options if the user wants it: GitHub Pages or Cloudflare Pages
  from `site/`, plus the user's own domain via DNS (needs the user's account and payment).

## World layout (added 2026-12-10)

`site/js/world.js` places provinces like a world map (`placeWorld`): a small deterministic force layout.
- Closeness of fields = hand-made `NEAR` table (weights 1–4) + roads between books of two fields + books listed
  under two fields (`affinity`). Edit `NEAR` to move fields; every new field should get a few `NEAR` pairs.
- Provinces cling to their continent; each continent is anchored near its start point (`sx`, `sy` in `AREAS`);
  related fields pull together (weaker across seas, so bridging fields sit on facing coasts).
- Sea between continents: 120/150/190/250 art px for continent closeness ≥6/≥3/≥1/0.
- Continent titles: `c.label` (above or below, whichever covers less land), used in `view.js`.

## Next

1. Connect the Node service to a persistent public HTTPS host for invite-only registration.
   Collect map and challenge feedback from desktop and phone players and extend the remaining banks.
2. Covers: replace only ones the user points out as clearly wrong (exact editions not needed).
3. Tune unlock thresholds and quest conditions after real use.
4. Score `silver` and `cartan` once full TOCs are found. Keep `weil` unscored until identified.
5. Later (user's plan): bring the website's map/UI back into the phone and Mac apps.

## Open questions for the user (app)

- Should a "refresh XP from catalog" action exist for already-linked books?
- When a project switches to a different book, should completed chapters be cleared?
- Should the phone page size (now large because the catalog is embedded) be reduced by loading the
  catalog separately?
