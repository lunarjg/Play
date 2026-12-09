#!/usr/bin/env python3
"""Build the chapter-XP atlas from the files in data/.

Inputs
  data/books-v1.csv, data/chapters-v1.csv  first atlas (51 books)
  data/additions-*.txt                       chapter lists added later
  data/categories.txt                        fields and book-to-field mapping

Outputs (next to this script)
  books.csv, chapter-xp.csv, math-books.sqlite, catalog.json, index.html
"""
import csv, json, re, sqlite3, sys
from pathlib import Path

ROMAN = {r: i for i, r in enumerate(
    "I II III IV V VI VII VIII IX X XI XII XIII XIV XV XVI XVII XVIII XIX XX".split(), 1)}
ROOT = Path(__file__).resolve().parent
DATA = ROOT / "data"


def read_csv(path):
    with open(path, encoding="utf-8-sig", newline="") as f:
        return list(csv.DictReader(f))


def parse_categories():
    cats, eras, book_cats, listed = {}, {}, {}, set()
    tutorial = []
    for raw in (DATA / "categories.txt").read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("@era "):
            key, ko, en, years, style = [p.strip() for p in line[5:].split("|")]
            eras[key] = {"key": key, "ko": ko, "en": en, "years": years, "style": style}
        elif line.startswith("@cat "):
            key, ko, en, era, origin = ([p.strip() for p in line[5:].split("|")] + [""] * 2)[:5]
            if era and era not in eras:
                sys.exit(f"unknown era {era} for category {key}")
            cats[key] = {"key": key, "ko": ko, "en": en, "era": era, "origin": origin}
        elif line.startswith("@tutorial "):
            tutorial += [p.strip() for p in line[10:].split(",")]
        elif line.startswith("@listed "):
            listed.update(p.strip() for p in line[8:].split(","))
        else:
            bid, keys = [p.strip() for p in line.split("|")]
            book_cats[bid] = [k.strip() for k in keys.split(",")]
    for bid, keys in book_cats.items():
        for k in keys:
            if k not in cats:
                sys.exit(f"unknown category {k} for {bid}")
    for k in tutorial:
        if k not in cats:
            sys.exit(f"unknown tutorial field {k}")
    for k in tutorial:
        cats[k]["tutorial"] = True
    return cats, eras, book_cats, listed


class Held(Exception):
    """A quest whose field threshold is above the XP its books hold today."""


def parse_unlocks(cats, book_ids, field_xp):
    """data/unlocks.txt: field unlocks, quests, tutorial quests and field titles.

    Requirements are AND groups (",") of OR atoms ("/"). Unlock rules must be satisfiable; quests that
    are not yet (their field has too few scored books) are held back and listed.
    """
    unlocks, quests, held, ranks, field_titles = [], [], [], [], []
    path = DATA / "unlocks.txt"
    if not path.exists():
        return unlocks, quests, held

    def atom(text, n, strict):
        k, _, v = text.strip().partition(":")
        k, v = k.strip(), v.strip()
        if k == "book":
            if v not in book_ids:
                sys.exit(f"unlocks.txt:{n}: unknown book {v}")
            return {"book": v}
        if not v.isdigit():
            sys.exit(f"unlocks.txt:{n}: bad requirement {text!r}")
        if k in ("regions", "any", "xp"):
            return {k: int(v)}
        if k not in cats:
            sys.exit(f"unlocks.txt:{n}: unknown field {k}")
        if int(v) > field_xp.get(k, 0):
            if strict:
                sys.exit(f"unlocks.txt:{n}: {k} needs {v} XP but its books hold only {field_xp.get(k, 0)}")
            raise Held(k)
        return {"field": k, "xp": int(v)}

    def reqs(text, n, strict=False):
        return [[atom(a, n, strict) for a in g.split("/")] for g in text.split(",") if g.strip()]

    step = 0
    for n, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        kind, _, rest = line.partition(" ")
        parts = [p.strip() for p in rest.split("|")]
        try:
            if kind == "@unlock":
                field, cond, why = parts
                if field not in cats:
                    sys.exit(f"unlocks.txt:{n}: unknown field {field}")
                unlocks.append({"field": field, "requires": reqs(cond, n, strict=True), "why": why})
            elif kind in ("@quest", "@tutorial-quest"):
                qid, name, cond, title, why = parts
                q = {"id": qid, "kind": "quest", "name": name, "requires": reqs(cond, n),
                     "title": title, "why": why}
                if kind == "@tutorial-quest":
                    step += 1
                    q.update(kind="tutorial", step=step)
                quests.append(q)
            elif kind == "@rank":
                frac, title, why = parts
                ranks.append((float(frac), title, why))
            elif kind == "@fieldtitle":
                key, frac, title, why = parts
                if key not in cats:
                    sys.exit(f"unlocks.txt:{n}: unknown field {key}")
                field_titles.append((key, float(frac), title, why))
            else:
                sys.exit(f"unlocks.txt:{n}: unknown line")
        except Held as h:
            held.append(f"{parts[0]} ({h.args[0]})")
    ids = [q["id"] for q in quests]
    if len(ids) != len(set(ids)):
        sys.exit("unlocks.txt: duplicate quest id")

    # Field titles are generated for every field that has scored books.
    def need(key, frac):
        return max(10, min(field_xp[key], -(-int(field_xp[key] * frac * 100) // 500) * 5))

    for key, c in cats.items():
        if not field_xp.get(key):
            continue
        for i, (frac, title, why) in enumerate(ranks, 1):
            quests.append({"id": f"rank-{key}-{i}", "kind": "rank", "field": key, "level": i,
                           "name": title.format(ko=c["ko"]), "requires": [[{"field": key, "xp": need(key, frac)}]],
                           "title": title.format(ko=c["ko"]), "why": why.format(ko=c["ko"])})
    for key, frac, title, why in field_titles:
        if field_xp.get(key):
            quests.append({"id": f"title-{key}", "kind": "field", "field": key, "name": title,
                           "requires": [[{"field": key, "xp": need(key, frac)}]], "title": title, "why": why})
        else:
            held.append(f"title-{key} ({key})")

    missing = set(cats) - {u["field"] for u in unlocks}
    if missing:
        sys.exit("unlocks.txt: no @unlock for " + ", ".join(sorted(missing)))
    # Every field must be reachable from the open ones.
    open_, rules = set(), {u["field"]: u["requires"] for u in unlocks}
    while True:
        new = {f for f, groups in rules.items() if f not in open_ and
               all(any(a.get("field") in open_ for a in g) for g in groups)}
        if not new:
            break
        open_ |= new
    if set(rules) - open_:
        sys.exit("unlocks.txt: unreachable fields " + ", ".join(sorted(set(rules) - open_)))
    return unlocks, quests, held


SERIES = [  # (key, pattern) checked against edition + source + notes; first match wins
    ("gtm", r"\bGTM\b|Graduate Texts in Math"), ("utm", r"Undergraduate Texts in Math|\bUTM\b"),
    ("universitext", r"Universitext"), ("grundlehren", r"Grundlehren|Classics in Mathematics"),
    ("lnm", r"\bLNM\b|Lecture Notes in Math"), ("ams", r"\bAMS\b|Graduate Studies in Math|Chelsea"),
    ("cup", r"\bCUP\b|Cambridge|LMS"), ("princeton", r"Princeton"), ("dover", r"Dover"),
    ("oup", r"\bOUP\b|Oxford"), ("academic", r"Academic Press|North-Holland|Elsevier"),
    ("birkhauser", r"Birkh"), ("springer", r"Springer"), ("pearson", r"Pearson|Prentice|Addison"),
    ("wiley", r"Wiley"), ("mcgraw", r"McGraw"),
]


def cover_series(b):
    text = " ".join([b.get("edition", ""), b.get("source", ""), b.get("notes", "")])
    if re.search(r"[가-힣]", b.get("title", "")):
        return "korean"
    for key, pat in SERIES:
        if re.search(pat, text):
            return key
    return "plain"


def parse_roads(known):
    """data/roads.txt: from | to | kind | why. Roads touching books not yet listed are held back."""
    roads, held, seen = [], [], set()
    path = DATA / "roads.txt"
    if not path.exists():
        return roads, held
    for n, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        src, dst, kind, why = [p.strip() for p in line.split("|")]
        if kind not in ("prereq", "next", "bridge"):
            sys.exit(f"roads.txt:{n}: unknown kind {kind}")
        if src == dst or (src, dst) in seen:
            sys.exit(f"roads.txt:{n}: self or duplicate road {src} -> {dst}")
        seen.add((src, dst))
        if src in known and dst in known:
            roads.append({"from": src, "to": dst, "kind": kind, "why": why})
        else:
            held.append(f"{src}->{dst}")
    # The map lays books out by road depth, so the roads must not loop.
    out = {}
    for src, dst in seen:
        out.setdefault(src, []).append(dst)
    state = {}

    def visit(node, trail):
        state[node] = 1
        for nxt in out.get(node, []):
            if state.get(nxt) == 1:
                sys.exit("roads.txt: loop " + " -> ".join(trail + [node, nxt]))
            if not state.get(nxt):
                visit(nxt, trail + [node])
        state[node] = 2
    for node in list(out):
        if not state.get(node):
            visit(node, [])
    return roads, held


def parse_additions():
    """Yield (header, chapters) blocks from data/additions-*.txt."""
    blocks = []
    for path in sorted(DATA.glob("additions-*.txt")):
        cur = None
        for n, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            if line.startswith("@book ") or line.startswith("@new "):
                kind, rest = line.split(" ", 1)
                parts = [p.strip() for p in rest.split("|")]
                if kind == "@book":
                    bid, edition, source, notes, status = (parts + [""] * 5)[:5]
                    cur = {"new": False, "id": bid, "edition": edition, "source": source,
                           "notes": notes, "status": status}
                else:
                    bid, title, author, edition, source, notes = (parts + [""] * 6)[:6]
                    cur = {"new": True, "id": bid, "title": title, "author": author,
                           "edition": edition, "source": source, "notes": notes}
                cur["file"] = path.name
                cur["chapters"] = []
                blocks.append(cur)
                continue
            parts = [p.strip() for p in line.split("|")]
            if cur is None or len(parts) != 4:
                sys.exit(f"{path.name}:{n}: bad chapter line: {raw}")
            label, title, xp, reason = parts
            m = re.match(r"^(\d+)$", label)
            num = int(m.group(1)) if m else ROMAN.get(label)
            cur["chapters"].append({"label": label, "num": num,
                                    "title": title, "xp": int(xp), "reason": reason})
    return blocks


def main():
    cats, eras, book_cats, listed = parse_categories()
    books = {r["book_id"]: dict(r) for r in read_csv(DATA / "books-v1.csv")}
    order = list(books)
    chapters = {}
    for r in read_csv(DATA / "chapters-v1.csv"):
        chapters.setdefault(r["book_id"], []).append(
            {"label": r["chapter"], "num": int(r["chapter"]), "title": r["title"],
             "xp": int(r["xp"]), "reason": r["reason_ko"], "edition": r["edition"],
             "source": r["source"]})

    for b in parse_additions():
        bid = b["id"]
        if b["new"]:
            if bid in books:
                sys.exit(f"{bid} already exists")
            books[bid] = {"book_id": bid, "title": b["title"], "author": b["author"],
                          "edition": b["edition"], "scope": "분야별 목록", "status": "",
                          "stages": "", "total_xp": "", "notes": b["notes"], "source": b["source"]}
            order.append(bid)
        else:
            if bid not in books:
                sys.exit(f"{bid} not in books-v1")
            if chapters.get(bid):
                sys.exit(f"{bid} already has chapters")
            books[bid]["edition"] = b["edition"] or books[bid]["edition"]
            books[bid]["source"] = b["source"]
            books[bid]["notes"] = b["notes"]
            if b.get("status"):
                books[bid]["status"] = b["status"]
        if b["chapters"]:
            seq = 0
            rows = []
            for c in b["chapters"]:
                seq += 1
                rows.append(dict(c, num=c["num"] if c["num"] is not None else seq,
                                 edition=books[bid]["edition"], source=b["source"]))
            nums = [r["num"] for r in rows]
            if len(nums) != len(set(nums)):
                sys.exit(f"{bid}: duplicate chapter numbers")
            chapters[bid] = rows

    for bid in listed:
        if bid not in books:
            sys.exit(f"listed id {bid} unknown")
        if "분야별 목록" not in books[bid]["scope"]:
            books[bid]["scope"] += " · 분야별 목록"

    out_books = []
    for bid in order:
        b = books[bid]
        rows = chapters.get(bid, [])
        if bid not in book_cats:
            sys.exit(f"no category for {bid}")
        if rows:
            b["status"] = "목차 대조·XP 산정"
            b["stages"] = len(rows)
            b["total_xp"] = sum(r["xp"] for r in rows)
        else:
            b["stages"], b["total_xp"] = "", ""
            if not b["status"] or b["status"] == "목차 대조·XP 산정":
                b["status"] = "목차 미확인"
        b["category"] = book_cats[bid][0]
        b["categories"] = ";".join(book_cats[bid])
        out_books.append(b)
    waiting = [bid for bid in book_cats if bid not in books]
    if waiting:
        print(f"분야만 등록되고 아직 목록에 없는 책 {len(waiting)}권: {', '.join(waiting)}")

    # CSV
    bcols = ["book_id", "title", "author", "edition", "category", "categories", "scope",
             "status", "stages", "total_xp", "notes", "source"]
    with open(ROOT / "books.csv", "w", encoding="utf-8-sig", newline="") as f:
        w = csv.DictWriter(f, fieldnames=bcols, extrasaction="ignore")
        w.writeheader()
        w.writerows(out_books)
    ccols = ["book_id", "edition", "book", "author", "category", "chapter", "label", "title",
             "xp", "reason_ko", "source"]
    flat = []
    for b in out_books:
        for r in chapters.get(b["book_id"], []):
            flat.append({"book_id": b["book_id"], "edition": b["edition"], "book": b["title"],
                         "author": b["author"], "category": b["category"], "chapter": r["num"],
                         "label": r["label"], "title": r["title"], "xp": r["xp"],
                         "reason_ko": r["reason"], "source": r["source"]})
    with open(ROOT / "chapter-xp.csv", "w", encoding="utf-8-sig", newline="") as f:
        w = csv.DictWriter(f, fieldnames=ccols)
        w.writeheader()
        w.writerows(flat)

    # SQLite
    db = ROOT / "math-books.sqlite"
    if db.exists():
        db.unlink()
    con = sqlite3.connect(db)
    con.executescript("""
      PRAGMA foreign_keys=ON;
      CREATE TABLE eras (key TEXT PRIMARY KEY, name_ko TEXT NOT NULL, name_en TEXT NOT NULL, years TEXT, style TEXT);
      CREATE TABLE categories (key TEXT PRIMARY KEY, name_ko TEXT NOT NULL, name_en TEXT NOT NULL, position INTEGER NOT NULL,
        era TEXT REFERENCES eras(key), origin TEXT);
      CREATE TABLE books (book_id TEXT PRIMARY KEY, title TEXT NOT NULL, author TEXT, edition TEXT,
        category TEXT NOT NULL REFERENCES categories(key), scope TEXT, status TEXT, stages INTEGER,
        total_xp INTEGER, notes TEXT, source TEXT);
      CREATE TABLE book_categories (book_id TEXT REFERENCES books(book_id), category TEXT REFERENCES categories(key),
        PRIMARY KEY(book_id, category));
      CREATE TABLE chapters (book_id TEXT NOT NULL REFERENCES books(book_id), edition TEXT, book TEXT, author TEXT,
        chapter INTEGER NOT NULL, label TEXT, title TEXT NOT NULL, xp INTEGER NOT NULL CHECK(xp>0), reason_ko TEXT,
        source TEXT, PRIMARY KEY(book_id, edition, chapter));
      CREATE TABLE roads (src TEXT NOT NULL REFERENCES books(book_id), dst TEXT NOT NULL REFERENCES books(book_id),
        kind TEXT NOT NULL CHECK(kind IN ('prereq','next','bridge')), why TEXT, PRIMARY KEY(src, dst));
      CREATE VIRTUAL TABLE search USING fts5(book_id UNINDEXED, text, tokenize='trigram');
    """)
    con.executemany("INSERT INTO eras VALUES (?,?,?,?,?)",
                    [(e["key"], e["ko"], e["en"], e["years"], e["style"]) for e in eras.values()])
    con.executemany("INSERT INTO categories VALUES (?,?,?,?,?,?)",
                    [(c["key"], c["ko"], c["en"], i, c["era"] or None, c["origin"])
                     for i, c in enumerate(cats.values())])
    con.executemany("INSERT INTO books VALUES (?,?,?,?,?,?,?,?,?,?,?)",
                    [(b["book_id"], b["title"], b["author"], b["edition"], b["category"], b["scope"],
                      b["status"], b["stages"] or None, b["total_xp"] or None, b["notes"], b["source"])
                     for b in out_books])
    con.executemany("INSERT INTO book_categories VALUES (?,?)",
                    [(b["book_id"], k) for b in out_books for k in b["categories"].split(";")])
    con.executemany("INSERT INTO chapters VALUES (?,?,?,?,?,?,?,?,?,?)",
                    [(r["book_id"], r["edition"], r["book"], r["author"], r["chapter"], r["label"],
                      r["title"], r["xp"], r["reason_ko"], r["source"]) for r in flat])
    roads, held = parse_roads({b["book_id"] for b in out_books})
    field_xp = {}
    for b in out_books:
        field_xp[b["category"]] = field_xp.get(b["category"], 0) + int(b["total_xp"] or 0)
    unlocks, quests, held_quests = parse_unlocks(cats, {b["book_id"] for b in out_books}, field_xp)
    con.executemany("INSERT INTO roads VALUES (?,?,?,?)",
                    [(r["from"], r["to"], r["kind"], r["why"]) for r in roads])
    for b in out_books:
        text = " ".join([b["title"], b["author"], b["edition"]] +
                        [cats[k]["ko"] + " " + cats[k]["en"] for k in b["categories"].split(";")] +
                        [r["title"] for r in chapters.get(b["book_id"], [])])
        con.execute("INSERT INTO search VALUES (?,?)", (b["book_id"], text))
    con.commit()
    con.close()

    # Catalog for the planner and the page
    catalog = {
        "version": 2,
        "xpRule": "장/절 클리어 XP는 한 번만 적립. 25 XP가 기초 전공 장의 기준.",
        "eras": list(eras.values()),
        "categories": list(cats.values()),
        "books": [{
            "id": b["book_id"], "title": b["title"], "author": b["author"], "edition": b["edition"],
            "categories": b["categories"].split(";"), "scope": b["scope"], "status": b["status"],
            "notes": b["notes"], "source": b["source"], "totalXP": b["total_xp"] or 0,
            "cover": {"series": cover_series(b), **({"image": f"covers/{b['book_id']}.png"}
                      if (ROOT / "site/covers" / f"{b['book_id']}.png").exists() else {})},
            "stages": [{"n": r["num"], "label": r["label"], "title": r["title"], "xp": r["xp"],
                        "why": r["reason"]} for r in chapters.get(b["book_id"], [])],
        } for b in out_books],
        "roads": roads,
        "unlocks": unlocks,
        "quests": quests,
    }
    (ROOT / "catalog.json").write_text(json.dumps(catalog, ensure_ascii=False, separators=(",", ":")),
                                       encoding="utf-8")

    # The game site loads the catalog as a script so it also works from file://.
    site = ROOT / "site"
    site.mkdir(exist_ok=True)
    (site / "catalog.js").write_text(
        "window.CATALOG=" + json.dumps(catalog, ensure_ascii=False, separators=(",", ":")) + ";\n",
        encoding="utf-8")

    if held_quests:
        print("보류된 도전 과제(분야 책이 아직 부족):", ", ".join(held_quests))
    template = (ROOT / "page.html").read_text(encoding="utf-8")
    payload = json.dumps(catalog, ensure_ascii=False, separators=(",", ":")).replace("</", "<\\/")
    (ROOT / "index.html").write_text(template.replace("/*CATALOG*/null", payload), encoding="utf-8")

    scored = [b for b in out_books if b["stages"]]
    print(f"books {len(out_books)}, scored {len(scored)}, stages {len(flat)}, "
          f"xp {sum(r['xp'] for r in flat)}, roads {len(roads)} (held {len(held)}), unlocks {len(unlocks)}, quests {len(quests)} (held {len(held_quests)}), unscored {[b['book_id'] for b in out_books if not b['stages']]}")


if __name__ == "__main__":
    main()
