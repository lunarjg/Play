// Automatic table of contents for PDFs without one (no bookmarks): found on the phone from
// - a printed contents page ("목차 / Contents" with "title …… 12" lines), mapped to PDF pages;
// - chapter headings: lines near the top of a page in a clearly bigger font, or numbered like
//   "3강", "제2장", "Chapter 4", "第3章" (repeated running headers are ignored);
// - with handwriting search on, the same rules on the recognized handwriting.

const CHAPTER = [
  /^(chapter|chap\.|part|section|unit|lesson|lecture|week|module)\s*[\dIVXLC]+\b/i,
  /^제?\s*\d+\s*(장|강|편|부|절|과|단원|주차|교시|회)(\s|$|[.:·])/,
  /^第?\s*[\d一二三四五六七八九十百]+\s*(章|節|节|講|讲|課|课|部|編|编|回)/,
  /^(capítulo|cap\.|tema|parte|lección|unidad)\s*\d+/i,
];
const NUMBERED = /^(\d+(\.\d+){0,2}|[IVX]+)[.)]?\s+\S/;
const CONTENTS = /^(목차|차례|contents|table of contents|目次|目录|目錄|índice|indice|sumario)$/i;
const ENTRY = /^(.*?\S)\s*(?:[.·…_\-–—]{2,}\s*|\s{2,}|\s)(\d{1,4})$/;

const squash = (s) => s.toLowerCase().replace(/\s+/g, '');
const MAX_ENTRIES = 400; // contents lines kept (bounds the work and the list)
const MAX_LINE = 200; // longer "lines" are never contents entries (and would slow the pattern)
const MAX_ITEMS = 3000; // text pieces read per page (the top ones; headings are near the top)
const key = (s) => squash(s.slice(0, MAX_LINE));
const isChapter = (s) => CHAPTER.some((re) => re.test(s));

/**
 * Text lines of a page, top to bottom: [{text, size, y, runs}] with y as a fraction of the page
 * height and runs = [[size, characters]] of the pieces the line is made of.
 */
async function pageLines(page) {
  const vp = page.getViewport({ scale: 1 });
  const tc = await page.getTextContent();
  const items = [];
  for (const it of tc.items) {
    if (!it.str || !it.str.trim()) continue;
    const size = it.height || Math.hypot(it.transform[2], it.transform[3]);
    const [x, y] = vp.convertToViewportPoint(it.transform[4], it.transform[5]);
    items.push({ str: it.str, size, x, y });
  }
  items.sort((a, b) => a.y - b.y || a.x - b.x);
  const lines = [];
  for (const it of items.slice(0, MAX_ITEMS)) {
    const last = lines[lines.length - 1];
    if (last && Math.abs(it.y - last.vy) < Math.max(it.size, last.size) * 0.5) {
      last.parts.push(it);
      last.size = Math.max(last.size, it.size);
    } else {
      lines.push({ vy: it.y, size: it.size, parts: [it] });
    }
  }
  return lines.map((l) => ({
    text: l.parts.sort((a, b) => a.x - b.x).map((p) => p.str).join(' ').replace(/\s+/g, ' ').trim(),
    size: l.size,
    y: vp.height ? l.vy / vp.height : 0,
    runs: l.parts.map((p) => [p.size, p.str.trim().length]),
    // the line without smaller side text (a date next to a title)
    title: l.parts.filter((p) => p.size >= l.size * 0.8).map((p) => p.str).join(' ').replace(/\s+/g, ' ').trim(),
  })).filter((l) => l.text);
}

/** Median of a {value: count} histogram. */
function median(hist) {
  let total = 0;
  for (const n of hist.values()) total += n;
  let seen = 0;
  for (const v of [...hist.keys()].sort((a, b) => a - b)) {
    seen += hist.get(v);
    if (seen * 2 > total) return v;
  }
  return 0;
}
const count = (hist, v, n = 1) => { const k = Math.round(v * 10) / 10; hist.set(k, (hist.get(k) || 0) + n); };

/** "Contents" pages near the front: [{title, printed}] (printed page numbers). */
function contentsEntries(pages) {
  const out = [];
  const limit = Math.min(pages.length, Math.max(6, Math.ceil(pages.length * 0.15)));
  for (let i = 0; i < limit; i++) {
    const lines = pages[i];
    const head = lines.findIndex((l) => CONTENTS.test(l.text.replace(/\s+/g, ' ').trim()));
    if (head < 0) continue;
    // This page and the ones right after it, while they keep looking like contents.
    for (let k = i; k < Math.min(pages.length, i + 6); k++) {
      const found = [];
      for (const l of pages[k].slice(k === i ? head + 1 : 0)) {
        if (l.text.length > MAX_LINE || out.length + found.length >= MAX_ENTRIES) continue;
        const m = l.text.match(ENTRY);
        if (m && m[1].length >= 2 && !/^\d+$/.test(m[1])) found.push({ title: m[1].replace(/[\s.·…_\-–—]+$/, '').slice(0, 120), printed: +m[2], from: k });
      }
      if (found.length < 2 && k > i) break;
      out.push(...found);
    }
    if (out.length >= 2) return out;
  }
  return [];
}

/** Printed page number → PDF page index, from page labels or from where the titles appear. */
function mapContents(entries, pages, labels) {
  if (labels) {
    const at = new Map(labels.map((l, i) => [String(l).trim(), i]));
    const mapped = entries.map((e) => ({ ...e, page: at.has(String(e.printed)) ? at.get(String(e.printed)) : -1 }));
    if (mapped.filter((e) => e.page >= 0).length >= entries.length * 0.6) return mapped.filter((e) => e.page >= 0);
  }
  // Offset between printed numbers and PDF pages, voted by titles found at the top of a page.
  const votes = new Map();
  const after = entries.length ? entries[entries.length - 1].from + 1 : 0;
  const tops = pages.map((lines) => lines.slice(0, 6).map((l) => squash(l.text.slice(0, MAX_LINE)))); // once, not per entry
  for (const e of entries.slice(0, 60)) { // enough votes to settle the offset
    const want = squash(e.title).slice(0, 24);
    for (let i = after; i < pages.length && want.length >= 3; i++) {
      if (tops[i].some((t) => t.includes(want))) {
        votes.set(i - e.printed, (votes.get(i - e.printed) || 0) + 1);
        break;
      }
    }
  }
  const best = [...votes.entries()].sort((a, b) => b[1] - a[1])[0];
  if (!best || best[1] < Math.min(2, entries.length)) return [];
  return entries.map((e) => ({ ...e, page: e.printed + best[0] })).filter((e) => e.page >= 0 && e.page < pages.length);
}

/**
 * Headings found on the pages themselves. body: the ordinary text size; seen: how many pages
 * each top line appears on (running headers repeat on many pages and are not chapters).
 */
function headings(pages, body, seen) {
  const repeated = (t) => pages.length >= 4 && seen.get(key(t)) >= Math.max(3, pages.length * 0.3);
  const out = [];
  pages.forEach((lines, page) => {
    let best = null;
    lines.forEach((l, k) => {
      if (l.y > 0.45 || l.text.length < 2 || l.text.length > 80 || /^[\d\s./:-]+$/.test(l.text) || repeated(l.text)) return;
      const ratio = l.size / body;
      const chapter = isChapter(l.text);
      // A numbered chapter title counts when it stands out, or opens the page.
      const score = chapter && (ratio >= 1.05 || k === 0) ? ratio + 1 : NUMBERED.test(l.text) && ratio >= 1.2 ? ratio + 0.3 : ratio >= 1.35 ? ratio : 0;
      if (score && (!best || score > best.score)) best = { title: l.title || l.text, page, score, level: chapter || ratio >= 1.8 ? 0 : 1 };
    });
    if (best) out.push(best);
  });
  // The same title on the next pages (a slide continued) counts once.
  return out.filter((h, k) => !k || squash(h.title) !== squash(out[k - 1].title));
}

/** Headings in recognized handwriting: big writing near the top, or numbered like a chapter. */
function inkHeadings(ink, n) {
  const heights = new Map();
  for (let i = 0; i < n; i++) for (const l of (ink.pages[i] && ink.pages[i].l) || []) if (l.b) count(heights, l.b[3] * 1000);
  const body = (median(heights) || 1) / 1000;
  const out = [];
  for (let i = 0; i < n; i++) {
    const lines = (ink.pages[i] && ink.pages[i].l) || [];
    let best = null;
    for (const l of lines) {
      if (!l.b || typeof l.t !== 'string' || l.b[1] > 0.35 || l.t.length < 2 || l.t.length > 60) continue;
      const ratio = l.b[3] / body;
      const score = isChapter(l.t) ? ratio + 1 : ratio >= 1.5 && l.b[1] < 0.25 ? ratio : 0;
      if (score && (!best || score > best.score)) best = { title: l.t, page: i, score, level: isChapter(l.t) ? 0 : 1, ink: true };
    }
    if (best) out.push(best);
  }
  return out;
}

/**
 * [{title, page, level}] for a document without bookmarks (empty when nothing convincing).
 * ink: saved handwriting recognition of this note (or null).
 */
export async function detectToc(doc, { ink = null, onProgress, isCancelled } = {}) {
  // Kept per page: every line where a contents page may be (the front), elsewhere only the
  // lines in the top part, where headings are. Text sizes and repeated lines are counted on the way.
  const front = Math.min(doc.numPages, Math.max(6, Math.ceil(doc.numPages * 0.15)) + 6);
  const pages = [];
  const sizes = new Map();
  const seen = new Map();
  for (let i = 1; i <= doc.numPages; i++) {
    if (isCancelled && isCancelled()) return null;
    let lines = [];
    try { lines = await pageLines(await doc.getPage(i)); } catch { /* unreadable page */ }
    // Ordinary text size: per character of every run (a title sharing a line with a small date
    // must not make the whole line look like body text).
    for (const l of lines) for (const [size, n] of l.runs) count(sizes, size, Math.min(n, 40));
    const top = lines.filter((l) => l.y <= 0.45).slice(0, 40);
    for (const t of new Set(top.map((l) => key(l.text)))) seen.set(t, (seen.get(t) || 0) + 1);
    const keep = i <= front ? lines.slice(0, 400) : top;
    for (const l of keep) delete l.runs;
    pages.push(keep);
    if (onProgress && (i < 10 || i % 5 === 0 || i === doc.numPages)) onProgress(i, doc.numPages);
  }
  let labels = null;
  try { labels = await doc.getPageLabels(); } catch { /* none */ }
  if (isCancelled && isCancelled()) return null;
  const printed = contentsEntries(pages);
  if (printed.length >= 3) {
    const mapped = mapContents(printed, pages, labels);
    if (mapped.length >= 3) {
      return mapped.map((e) => ({ title: e.title, page: e.page, level: isChapter(e.title) || /^\d+[.)]?\s/.test(e.title) && !/^\d+\.\d/.test(e.title) ? 0 : 1 }));
    }
  }
  const found = headings(pages, median(sizes) || 1, seen);
  if (ink) {
    const have = new Set(found.map((h) => h.page));
    for (const h of inkHeadings(ink, doc.numPages)) if (!have.has(h.page)) found.push(h);
    found.sort((a, b) => a.page - b.page);
  }
  // A heading on most pages with nothing standing out is just ordinary text.
  if (found.length < 2 && doc.numPages > 3) return [];
  return found.map(({ title, page, level }) => ({ title, page, level }));
}
