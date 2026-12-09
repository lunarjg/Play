# math-book-atlas: data and build

Everything the site and apps show comes from the text files in `data/`, compiled by `build.py`.
Edit the text files, run `python3 build.py`, commit both the inputs and the regenerated outputs.

## XP rule

- One stage = one numbered chapter (or section/part when that is how the book is divided).
- **25 XP = a basic chapter of a first course.** Typical ranges: 15–30 introductory, 30–45 core
  undergraduate, 45–60 graduate core, 60–75 heavy chapters; part-level stages of huge books up to 90.
- XP is earned once per stage. Each stage carries a one-line Korean reason (`why`).
- Excluded: preface, unnumbered/motivational introductions, bibliography, index, answers, appendices.
  Numbered preliminary chapters (e.g. chapter 0) are kept.
- Tables of contents must be checked against a real source; the source URL and any caveat
  ("기억에 따름" = chapter numerals from memory, unverified section titles, other edition) go in the notes.

## Input files (`data/`)

| File | Format |
|---|---|
| `books-v1.csv`, `chapters-v1.csv` | The first 60-book list (CSV). |
| `additions-N.txt` | Later books. `@book id \| edition \| source \| notes [\| status]` updates a v1 book; `@new id \| title \| author \| edition \| source \| notes` adds one. Following lines: `label \| chapter title \| XP \| reason`. Labels may be numbers, Roman numerals (I–XX), `0`, `Part II`, `1.1`; their numbers must be unique within a book. |
| `categories.txt` | `@tutorial key,…` marks the tutorial island (general-education fields open from the start; catalog sets `tutorial: true`); `@era key \| 한국어 \| English \| years \| drawing style`; `@cat key \| 한국어 \| English \| era \| origin note`; then `book id \| field1, field2` (first = primary field, which gets the book's XP on the map); `@listed id,…` marks books from the user's original list. |
| `roads.txt` | `from \| to \| kind \| reason`, kind = `prereq` (read `from` first), `next` (natural continuation), `bridge` (to another field). Roads touching books not yet listed are held back automatically. No loops allowed. |
| `unlocks.txt` | `@unlock field \| requirements \| reason` and `@quest id \| name \| requirements \| title reward \| description`. Requirements: `,` = AND, `/` = OR; atoms `field:XP`, `book:id` (all stages cleared), `regions:N` (fields with any XP), `any:XP` (some field ≥ XP), `xp:N` (total). Empty = open from the start. Locks are soft (recommendations, never blocking). |
| `unlocks.txt` (titles) | `@tutorial-quest` = a quest in the tutorial chain (ordered as written, `kind: tutorial`, `step`). `@rank fraction \| title template \| text` generates a title per field at that fraction of the field's total XP (`{ko}` = field name, `kind: rank`). `@fieldtitle field \| fraction \| title \| text` adds a field-specific title (`kind: field`). Quests whose field has too few scored books yet are held back and listed by the build. |
| `covers.csv` | Written by `tools/pixel_covers.py`: where each pixel cover came from. |
| `staging/` | Raw research: `toc/<id>.txt` (verified TOCs, header `@book id \| title \| authors \| edition \| categories \| source \| notes` then `label \| title`), `zb/` (zbMATH), `crossref/`, `crossref-selection.txt`. |

## Outputs

`books.csv`, `chapter-xp.csv`, `math-books.sqlite` (tables eras, categories, books, book_categories,
chapters, roads, FTS5 `search` with trigram tokenizer), `catalog.json`, `index.html` (list page built
from `page.html`), `site/catalog.js` (`window.CATALOG = …` for the website).

`catalog.json` (version 2): `xpRule`, `eras[]`, `categories[] {key, ko, en, era, origin}`,
`books[] {id, title, author, edition, categories[], scope, status, notes, source, totalXP,
cover {series, image?}, stages[] {n, label, title, xp, why}}`, `roads[] {from, to, kind, why}`,
`unlocks[] {field, requires, why}`, `quests[] {id, kind (quest|tutorial|rank|field), name, requires, title, why, step?, field?, level?}`.
`requires` is a list of AND-groups, each a list of OR-atoms such as `{"field": key, "xp": n}`,
`{"book": id}`, `{"regions": n}`, `{"any": n}`, `{"xp": n}`.

## Pixel covers

```bash
python3 tools/pixel_covers.py fetch /some/folder/outside/the/repo   # Open Library, by ISBN then title/author
python3 tools/pixel_covers.py pixel /same/folder                      # site/covers/<id>.png (48x64, ≤20 colours)
python3 build.py                                                      # links cover.image in the catalog
```

Only the pixel icons are committed, never the downloaded originals. `overrides.json` in the raw folder
can point a book at a hand-supplied cover image. Books without a cover get a procedural cover on the site.
Open Library covers may show a different edition; `covers.csv` has a `checked` column for review.
