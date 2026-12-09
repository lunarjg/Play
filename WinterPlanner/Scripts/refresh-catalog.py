"""Copy the textbook catalog from math-book-atlas into the Mac app and the Android page.

Usage: python3 Scripts/refresh-catalog.py [path/to/math-book-atlas/catalog.json]
       python3 Scripts/refresh-catalog.py --check   # verify the mobile copy matches Resources

Writes Resources/catalog.json (full copy, bundled in the app) and rewrites the compact
<script id="catalogData"> block inside Mobile/Index.html. The default source is
../math-book-atlas/catalog.json next to the WinterPlanner folder.
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESOURCE = ROOT / "Resources" / "catalog.json"
PAGE = ROOT / "Mobile" / "Index.html"
BLOCK = re.compile(r'(<script type="application/json" id="catalogData">)(.*?)(</script>)', re.S)


def validate(c):
    assert c.get("version", 0) >= 2, "catalog version must be 2 or later"
    keys = {k["key"] for k in c["categories"]}
    ids = [b["id"] for b in c["books"]]
    assert len(ids) == len(set(ids)), "duplicate book ids"
    known = set(ids)
    for r in c.get("roads", []):
        assert r["from"] in known and r["to"] in known, f"road with unknown book {r}"
        assert r["kind"] in ("prereq", "next", "bridge"), f"unknown road kind {r}"
    eras = {e["key"] for e in c.get("eras", [])}
    for k in c["categories"]:
        if k.get("era") and k["era"] not in eras:
            print(f"note: field {k['key']} names unknown era {k['era']}; it gets the default style")
    for u in c.get("unlocks", []):
        if u.get("field") not in keys:
            print(f"note: unlock for unknown field {u.get('field')} is ignored")
    quests = [q.get("id") for q in c.get("quests", [])]
    assert len(quests) == len(set(quests)), "duplicate quest ids"
    for item in c.get("unlocks", []) + c.get("quests", []):
        assert isinstance(item.get("requires", []), list), f"requires must be a list in {item}"
        for group in item.get("requires", []):
            assert isinstance(group, list), f"each requirement group must be a list in {item}"
    for b in c["books"]:
        assert all(k in keys for k in b["categories"]), f"unknown category in {b['id']}"
        ns = [s["n"] for s in b["stages"]]
        assert len(ns) == len(set(ns)), f"duplicate stage numbers in {b['id']}"
        for s in b["stages"]:
            assert isinstance(s["n"], int) and isinstance(s["xp"], int) and 0 <= s["xp"] <= 10000
            assert isinstance(s["label"], str) and isinstance(s["title"], str)


def compact(c):
    """The phone needs only what search, linking and chapter display use."""
    return {
        "version": c["version"],
        "categories": [{key: k[key] for key in ("key", "en", "ko", "era", "origin") if k.get(key)}
                       for k in c["categories"]],
        "eras": [{key: e[key] for key in ("key", "en", "ko", "years", "style") if e.get(key)}
                 for e in c.get("eras", [])],
        "roads": [[r["from"], r["to"], r["kind"], r.get("why") or ""] for r in c.get("roads", [])],
        "unlocks": c.get("unlocks", []),
        "quests": c.get("quests", []),
        "books": [
            {
                "id": b["id"], "title": b["title"], "author": b["author"],
                "edition": b.get("edition") or "", "categories": b["categories"],
                "stages": [[s["label"], s["title"], s["xp"]]
                           for s in sorted(b["stages"], key=lambda s: s["n"])],
            }
            for b in c["books"]
        ],
    }


def embedded(c):
    text = json.dumps(compact(c), ensure_ascii=False, separators=(",", ":"), sort_keys=True)
    # Keep the JSON inert inside HTML.
    return text.replace("<", "\\u003c").replace(">", "\\u003e").replace("&", "\\u0026")


def inject(html, c):
    assert len(BLOCK.findall(html)) == 1, "Index.html needs exactly one catalogData block"
    return BLOCK.sub(lambda m: m.group(1) + embedded(c) + m.group(3), html)


def main():
    if sys.argv[1:] == ["--check"]:
        c = json.loads(RESOURCE.read_text(encoding="utf-8"))
        html = PAGE.read_text(encoding="utf-8")
        if inject(html, c) != html:
            sys.exit("Mobile/Index.html catalog is stale. Run Scripts/refresh-catalog.py.")
        print("Catalog copies match:", len(c["books"]), "books")
        return
    source = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT.parent / "math-book-atlas" / "catalog.json"
    raw = source.read_text(encoding="utf-8")
    c = json.loads(raw)
    validate(c)
    RESOURCE.write_text(json.dumps(c, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    PAGE.write_text(inject(PAGE.read_text(encoding="utf-8"), c), encoding="utf-8")
    scored = sum(1 for b in c["books"] if b["stages"])
    print(f"Catalog v{c['version']}: {len(c['books'])} books ({scored} scored), "
          f"{len(c['categories'])} fields -> {RESOURCE.relative_to(ROOT)}, {PAGE.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
