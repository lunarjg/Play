"""Turn book cover images into small pixel-art icons for the Math Atlas site.

Usage:
  python3 tools/pixel_covers.py fetch RAW_DIR      # download covers (Open Library) into RAW_DIR, outside the repo
  python3 tools/pixel_covers.py pixel RAW_DIR      # write site/covers/<id>.png and data/covers.csv

Only the pixel icons are kept in the repository; the downloaded originals stay in RAW_DIR.
A book with no cover found keeps the site's procedural cover.
"""
import csv, json, re, sys, time, urllib.parse, urllib.request
from pathlib import Path

from PIL import Image, ImageEnhance, ImageFilter, ImageStat

ROOT = Path(__file__).resolve().parent.parent
W, H = 48, 64
MIN_DETAIL = 6.5  # grey-level std-dev; plainer covers (bare cloth bindings) use the site's drawn cover instead
UA = {"User-Agent": "MathAtlas/0.1 (study map; cover thumbnails)"}


def isbns_for(book):
    found = re.findall(r"97[89]\d{10}", " ".join([book["source"], book["notes"], book["edition"]]))
    sel = ROOT / "data/staging/crossref-selection.txt"
    for line in sel.read_text(encoding="utf-8").splitlines():
        parts = line.split("|")
        if parts[0] == book["id"] and len(parts) > 5:
            found += [i for i in parts[5].split(",") if i]
    zb = ROOT / "data/staging/zb" / f"{book['id']}.json"
    if zb.exists():
        for rec in json.loads(zb.read_text(encoding="utf-8")):
            found += [i.replace("-", "") for i in rec.get("isbn", [])]
    seen = []
    for i in found:
        if i not in seen:
            seen.append(i)
    return seen


def get(url, timeout=30):
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


def fetch(raw):
    raw.mkdir(parents=True, exist_ok=True)
    books = json.loads((ROOT / "catalog.json").read_text(encoding="utf-8"))["books"]
    log_path = raw / "fetch-log.json"
    log = json.loads(log_path.read_text()) if log_path.exists() else {}
    for b in books:
        if b["id"] in log and log[b["id"]].get("file"):
            continue
        entry, data = {"isbns": isbns_for(b)}, None
        for isbn in entry["isbns"]:
            url = f"https://covers.openlibrary.org/b/isbn/{isbn}-L.jpg?default=false"
            try:
                data = get(url)
                if len(data) > 2000:
                    entry.update(method="isbn", isbn=isbn, url=url)
                    break
                data = None
            except Exception:
                data = None
            time.sleep(1.5)
        if "url" not in entry:
            author = re.split(r"[,;&]| and ", b["author"])[0].strip()
            q = urllib.parse.urlencode({"title": b["title"], "author": author, "limit": 5,
                                        "fields": "key,title,author_name,cover_i,first_publish_year"})
            try:
                docs = json.loads(get("https://openlibrary.org/search.json?" + q))["docs"]
                doc = next((d for d in docs if d.get("cover_i")), None)
                if doc:
                    url = f"https://covers.openlibrary.org/b/id/{doc['cover_i']}-L.jpg"
                    data = get(url)
                    entry.update(method="search", url=url, ol=doc["key"], ol_title=doc.get("title"))
            except Exception as e:
                entry["error"] = str(e)[:120]
            time.sleep(1.5)
        if "url" in entry and data:
            f = raw / f"{b['id']}.jpg"
            f.write_bytes(data)
            entry["file"] = f.name
        log[b["id"]] = entry
        log_path.write_text(json.dumps(log, ensure_ascii=False, indent=1))
        print(b["id"], entry.get("method", "none"), flush=True)


def pixelate(src):
    src = src.convert("RGB")
    # Thicken thin strokes (title letters, rules) so they survive the downscale.
    k = max(3, int(src.width / W * 0.45) | 1)
    src = src.filter(ImageFilter.MinFilter(k))
    im = src.resize((W, H), Image.BOX)
    im = ImageEnhance.Color(im).enhance(1.35)
    im = ImageEnhance.Contrast(im).enhance(1.1)
    return im.quantize(colors=20, method=Image.Quantize.MAXCOVERAGE, dither=Image.Dither.NONE).convert("RGB")


def pixel(raw):
    out = ROOT / "site/covers"
    out.mkdir(parents=True, exist_ok=True)
    log = json.loads((raw / "fetch-log.json").read_text())
    overrides = {}
    ov_path = raw / "overrides.json"  # {"id": {"file": "...", "source": "..."}} for covers supplied by hand
    if ov_path.exists():
        overrides = json.loads(ov_path.read_text())
    rows = []
    for bid, e in sorted(log.items()):
        e = {**e, **overrides.get(bid, {})}
        if not e.get("file"):
            continue
        icon = pixelate(Image.open(raw / e["file"]))
        target = out / f"{bid}.png"
        if ImageStat.Stat(icon.convert("L")).stddev[0] < MIN_DETAIL and e.get("method") != "manual":
            target.unlink(missing_ok=True)
            continue
        icon.save(target, optimize=True)
        rows.append({"book_id": bid, "method": e.get("method", "manual"), "isbn": e.get("isbn", ""),
                     "openlibrary": e.get("ol", ""), "source": e.get("source") or e.get("url", ""),
                     "checked": ""})
    with open(ROOT / "data/covers.csv", "w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0]))
        w.writeheader()
        w.writerows(rows)
    print(f"{len(rows)} pixel covers")


if __name__ == "__main__":
    cmd, raw = sys.argv[1], Path(sys.argv[2])
    {"fetch": fetch, "pixel": pixel}[cmd](raw)
