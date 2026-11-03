// Documents → PDF, on the device (nothing is uploaded). A Word document (.docx) is laid out by
// docx-preview in a hidden, script-less frame; the app then breaks it into pages itself (the
// browser's column layout does the breaking between lines), draws each page into a picture and
// writes a PDF: the picture of each page, with the page's text over it, invisible, at the same
// place. So search, chapters, highlights and everything else that reads PDF text keep working.
//
// Loaded only when a document is converted (see formats.js for what is shown in the library).

import JSZip from '../vendor/jszip/jszip.mjs';
import { renderAsync } from '../vendor/docx-preview/docx-preview.mjs';
import {
  PDFDocument, PDFName, PDFString, PDFHexString, PDFRawStream, pushGraphicsState, popGraphicsState,
  beginText, endText, setFontAndSize, setTextRenderingMode, setTextMatrix, showText, setCharacterSqueeze,
  concatTransformationMatrix, drawObject,
} from '../vendor/pdf-lib/pdf-lib.esm.min.js';
import { t } from './i18n.js';

const PT = 0.75; // PDF points per CSS pixel
const SCALE = 2.5; // picture pixels per CSS pixel (about 240 dpi)
const MAX_PAGE_PX = 1.4e7; // pixels in one page picture
const MAX_PAGES = 500;
const MAX_INPUT = 60 * 1024 * 1024;
const MAX_UNPACKED = 400 * 1024 * 1024;
const W_NS = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const PAGE_MARK = '\uE0F1';
const PAGES_MARK = '\uE0F2';
const BREAK_MARK = '_nvPageBreakBefore';

export class ConvertError extends Error {
  constructor(msg) {
    super(msg);
    this.name = 'ConvertError';
    this.convert = true; // (checked by the app without loading this module)
  }
}

let queue = Promise.resolve();
/**
 * A document (Blob) as a PDF Blob. One conversion runs at a time. onProgress(0…1) after each
 * page; signal stops it between pages.
 */
export function toPdf(blob, fmt, opts = {}) {
  const run = queue.then(() => convert(blob, fmt, opts));
  queue = run.catch(() => {});
  return run;
}

async function convert(blob, fmt, { onProgress, signal, title = '' } = {}) {
  if (fmt !== 'docx') throw new ConvertError(t('convUnsupported'));
  if (blob.size > MAX_INPUT) throw new ConvertError(t('convTooLarge'));
  const data = await prepareDocx(blob);
  const frame = document.createElement('iframe');
  // No scripts run in it; the app only lays the document out there and reads where things are.
  frame.setAttribute('sandbox', 'allow-same-origin');
  frame.setAttribute('aria-hidden', 'true');
  frame.setAttribute('inert', '');
  frame.tabIndex = -1;
  frame.style.cssText = 'position:fixed;left:-20000px;top:0;width:1400px;height:1400px;border:0;visibility:hidden;pointer-events:none';
  document.body.append(frame);
  try {
    const doc = frame.contentDocument;
    doc.open();
    doc.write('<!doctype html><html><head><meta charset="utf-8"></head><body style="margin:0;background:#fff"></body></html>');
    doc.close();
    const box = doc.createElement('div');
    doc.body.append(box);
    try {
      await renderAsync(data, box, doc.head, {
        inWrapper: false, breakPages: true, ignoreLastRenderedPageBreak: true, experimental: true,
        useBase64URL: true, renderComments: false, renderChanges: false, renderAltChunks: false,
      });
    } catch (e) {
      console.warn('docx render failed', e);
      throw new ConvertError(t('convBroken'));
    }
    await settle(doc);
    stop(signal);
    tidy(doc);
    await settle(doc);
    const css = [...doc.querySelectorAll('style')].map((s) => s.textContent).join('\n') + PAGE_CSS;
    const sections = [...doc.querySelectorAll('section.docx')];
    if (!sections.length) throw new ConvertError(t('convBroken'));
    const pages = [];
    for (const sec of sections) {
      await layoutSection(doc, sec, pages);
      if (pages.length > MAX_PAGES) throw new ConvertError(t('convTooLarge'));
      stop(signal);
    }
    const total = pages.length;
    const pdf = await PDFDocument.create();
    pdf.setTitle(title);
    pdf.setProducer('Note Viewer');
    pdf.setCreator('Note Viewer');
    const font = textFont(pdf);
    const canvas = document.createElement('canvas');
    let html = null;
    let htmlOf = null;
    let shift = 0;
    for (let i = 0; i < total; i++) {
      stop(signal);
      const pg = pages[i];
      if (pg.slice) { html = serialize(doc, pageSection(pg)); htmlOf = null; shift = pg.shift; }
      else {
        if (htmlOf !== pg.sec) { html = serialize(doc, pg.sec); htmlOf = pg.sec; }
        shift = pg.fullShift;
      }
      const png = await drawPage(canvas, pg, html, css, shift, i + 1, total);
      const page = pdf.addPage([pg.w * PT, pg.h * PT]);
      page.node.setXObject(PDFName.of('NVPage'), png.gray ? grayImage(pdf, png) : await pngImage(pdf, png.png));
      page.node.setFontDictionary(PDFName.of('NVText'), font);
      page.pushOperators(pushGraphicsState(), concatTransformationMatrix(pg.w * PT, 0, 0, pg.h * PT, 0, 0), drawObject('NVPage'), popGraphicsState());
      page.pushOperators(...textOps(pg, i + 1, total));
      if (onProgress) onProgress((i + 1) / total);
      await idle();
    }
    const bytes = await pdf.save({ useObjectStreams: false });
    return new Blob([bytes], { type: 'application/pdf' });
  } finally {
    frame.remove();
  }
}

function stop(signal) {
  if (signal && signal.aborted) throw new DOMException('Aborted', 'AbortError');
}
const idle = () => new Promise((r) => setTimeout(r, 0));
const frameTick = () => new Promise((r) => requestAnimationFrame(() => setTimeout(r, 0)));

/** Fonts and pictures loaded, and docx-preview's late measuring (tab stops, shapes) done. */
async function settle(doc) {
  await frameTick();
  await frameTick();
  try { await doc.fonts.ready; } catch { /* no font loading */ }
  await Promise.all([...doc.images].map((img) => (img.complete ? null : img.decode().catch(() => {}))));
}

// ---------------------------------------------------------------------- the document file
/**
 * Checked and adjusted before laying out: not too big when unpacked; page numbers in headers and
 * footers marked (each page gets its own number); "page break before" and "no space between
 * paragraphs of the same style" (two things docx-preview ignores) written out.
 */
async function prepareDocx(blob) {
  let zip;
  try { zip = await JSZip.loadAsync(blob); } catch { throw new ConvertError(t('convBroken')); }
  let unpacked = 0;
  zip.forEach((path, f) => { unpacked += (f._data && f._data.uncompressedSize) || 0; });
  if (unpacked > MAX_UNPACKED) throw new ConvertError(t('convTooLarge'));
  if (!zip.file('word/document.xml')) throw new ConvertError(t('convBroken'));
  const styles = await readStyles(zip);
  for (const path of Object.keys(zip.files)) {
    if (!/^word\/(header|footer)\d*\.xml$/i.test(path)) continue;
    const x = await readXml(zip, path);
    if (x && markFields(x)) zip.file(path, new XMLSerializer().serializeToString(x));
  }
  const body = await readXml(zip, 'word/document.xml');
  if (body && adjustBody(body, styles)) zip.file('word/document.xml', new XMLSerializer().serializeToString(body));
  return zip.generateAsync({ type: 'arraybuffer', compression: 'STORE' });
}

async function readXml(zip, path) {
  const f = zip.file(path);
  if (!f) return null;
  const x = new DOMParser().parseFromString(await f.async('string'), 'application/xml');
  return x.getElementsByTagName('parsererror').length ? null : x;
}

const wAttr = (el, name) => (el ? el.getAttributeNS(W_NS, name) ?? el.getAttribute('w:' + name) : null);
const wKids = (el, name) => (el ? [...el.children].filter((c) => c.namespaceURI === W_NS && c.localName === name) : []);
const wKid = (el, name) => wKids(el, name)[0] || null;
const isOn = (el) => !!el && !/^(0|false|off)$/i.test(wAttr(el, 'val') || '');

/** Paragraph styles: {id: {basedOn, pageBreakBefore, contextualSpacing}}, and the default one. */
async function readStyles(zip) {
  const x = await readXml(zip, 'word/styles.xml');
  const map = {};
  let def = null;
  if (!x) return { map, def };
  for (const s of x.getElementsByTagNameNS(W_NS, 'style')) {
    if (wAttr(s, 'type') !== 'paragraph') continue;
    const id = wAttr(s, 'styleId');
    if (!id) continue;
    const ppr = wKid(s, 'pPr');
    const pb = wKid(ppr, 'pageBreakBefore');
    const cs = wKid(ppr, 'contextualSpacing');
    map[id] = { basedOn: wAttr(wKid(s, 'basedOn'), 'val'), pb: pb ? isOn(pb) : undefined, cs: cs ? isOn(cs) : undefined };
    if (/^(1|true|on)$/i.test(wAttr(s, 'default') || '')) def = id;
  }
  return { map, def };
}
function styleFlag(styles, id, key) {
  for (let n = 0, cur = id; cur && n < 20; n++) {
    const s = styles.map[cur];
    if (!s) return false;
    if (s[key] !== undefined) return s[key];
    cur = s.basedOn;
  }
  return false;
}

function adjustBody(x, styles) {
  let changed = inheritHeaders(x);
  let marks = 0;
  const paras = [...x.getElementsByTagNameNS(W_NS, 'p')];
  const first = paras[0];
  for (const p of paras) {
    const ppr = wKid(p, 'pPr');
    const sid = wAttr(wKid(ppr, 'pStyle'), 'val') || styles.def;
    const own = wKid(ppr, 'pageBreakBefore');
    if (p !== first && !inTable(p) && (own ? isOn(own) : styleFlag(styles, sid, 'pb'))) {
      // a mark docx-preview keeps (a bookmark becomes <span id>); the paragraph then starts a page
      const mark = x.createElementNS(W_NS, 'w:bookmarkStart');
      mark.setAttributeNS(W_NS, 'w:id', String(900000 + marks++));
      mark.setAttributeNS(W_NS, 'w:name', BREAK_MARK);
      if (ppr) ppr.after(mark); else p.prepend(mark);
      changed = true;
    }
    // No space between two paragraphs of the same style that asks for it (lists, mostly).
    const prev = p.previousElementSibling;
    if (prev && prev.namespaceURI === W_NS && prev.localName === 'p') {
      const pppr = wKid(prev, 'pPr');
      const psid = wAttr(wKid(pppr, 'pStyle'), 'val') || styles.def;
      const csOwn = wKid(ppr, 'contextualSpacing');
      const cs = csOwn ? isOn(csOwn) : styleFlag(styles, sid, 'cs');
      if (psid === sid && cs) {
        setSpacing(x, prev, 'after');
        setSpacing(x, p, 'before');
        changed = true;
      }
    }
  }
  return changed;
}
/**
 * A section without its own header or footer (of a kind) shows the previous section's ("link to
 * previous" in Word); docx-preview would show none.
 */
function inheritHeaders(x) {
  let changed = false;
  const last = {};
  for (const sp of [...x.getElementsByTagNameNS(W_NS, 'sectPr')]) {
    for (const kind of ['headerReference', 'footerReference']) {
      const own = wKids(sp, kind);
      for (const type of ['default', 'first', 'even']) {
        const key = kind + ':' + type;
        const mine = own.find((r) => (wAttr(r, 'type') || 'default') === type);
        if (mine) last[key] = mine;
        else if (last[key]) {
          sp.prepend(last[key].cloneNode(true));
          changed = true;
        }
      }
    }
  }
  return changed;
}

function inTable(p) {
  for (let e = p.parentElement; e; e = e.parentElement) if (e.namespaceURI === W_NS && e.localName === 'tbl') return true;
  return false;
}
function setSpacing(x, p, side) {
  let ppr = wKid(p, 'pPr');
  if (!ppr) { ppr = x.createElementNS(W_NS, 'w:pPr'); p.prepend(ppr); }
  let sp = wKid(ppr, 'spacing');
  if (!sp) { sp = x.createElementNS(W_NS, 'w:spacing'); ppr.append(sp); }
  sp.setAttributeNS(W_NS, 'w:' + side, '0');
  sp.removeAttributeNS(W_NS, side + 'Autospacing');
}

/** PAGE / NUMPAGES fields in a header or footer: their shown text becomes a mark. */
function markFields(x) {
  let changed = false;
  const kind = (instr) => {
    const w = String(instr || '').trim().split(/\s+/)[0].toUpperCase();
    return w === 'PAGE' ? PAGE_MARK : w === 'NUMPAGES' || w === 'SECTIONPAGES' ? PAGES_MARK : null;
  };
  const setText = (texts, mark) => {
    texts.forEach((tx, i) => { tx.textContent = i === 0 ? mark : ''; });
    if (texts.length) changed = true;
  };
  for (const fs of [...x.getElementsByTagNameNS(W_NS, 'fldSimple')]) {
    const mark = kind(wAttr(fs, 'instr'));
    if (mark) setText([...fs.getElementsByTagNameNS(W_NS, 't')], mark);
  }
  const stack = [];
  for (const r of [...x.getElementsByTagNameNS(W_NS, 'r')]) {
    for (const c of r.children) {
      if (c.namespaceURI !== W_NS) continue;
      if (c.localName === 'fldChar') {
        const type = wAttr(c, 'fldCharType');
        if (type === 'begin') stack.push({ instr: '', result: false, texts: [] });
        else if (type === 'separate' && stack.length) stack[stack.length - 1].result = true;
        else if (type === 'end' && stack.length) {
          const fld = stack.pop();
          const mark = kind(fld.instr);
          if (mark) setText(fld.texts, mark);
        }
      } else if (c.localName === 'instrText' && stack.length) {
        stack[stack.length - 1].instr += c.textContent;
      } else if (c.localName === 't' && stack.length && stack[stack.length - 1].result) {
        stack[stack.length - 1].texts.push(c);
      }
    }
  }
  return changed;
}

// ---------------------------------------------------------------------- after laying out
const SERIF = /바탕|batang|명조|myeongjo|궁서|gungsuh|times|cambria|georgia|garamond|palatino|book antiqua|century|mincho|明朝|song|宋|serif/i;
const MONO = /courier|consolas|mono|d2coding|menlo|lucida console/i;
function withFallback(family) {
  const f = String(family || '').trim();
  if (!f || /(^|,)\s*(serif|sans-serif|monospace)\s*$/i.test(f) || /var\(/.test(f)) return f;
  const first = f.split(',')[0];
  return `${f}, ${MONO.test(first) ? 'monospace' : SERIF.test(first) && !/sans/i.test(first) ? 'serif' : 'sans-serif'}`;
}
// Symbol / Wingdings bullets (private-use characters) as ordinary characters.
const PUA = { 0xf0b7: '•', 0xf0a7: '▪', 0xf0a8: '□', 0xf0d8: '➢', 0xf0fc: '✓', 0xf076: '❖', 0xf06e: '■', 0xf06c: '●', 0xf071: '❑', 0xf0e0: '➔', 0xf0e8: '➔', 0xf0b2: '◆', 0xf0a4: '●', 0xf02d: '–', 0xf0be: '—' };
const fixPua = (s) => s.replace(/[\uF000-\uF0FF]/g, (c) => PUA[c.charCodeAt(0)] || '•');

/** Fonts the phone may not have fall back to the right kind; bullets drawn with symbol fonts show. */
function tidy(doc) {
  for (const st of doc.querySelectorAll('style')) {
    let s = st.textContent;
    s = s.replace(/font-family:\s*["']?(Symbol|Wingdings)[^;}\n]*;?/gi, '');
    s = s.replace(/(--docx-[\w-]+-font:\s*)([^;}\n]+)/g, (m, a, f) => a + withFallback(f));
    s = s.replace(/(font-family:\s*)([^;}\n]+)/g, (m, a, f) => a + withFallback(f));
    st.textContent = fixPua(s);
  }
  for (const el of doc.querySelectorAll('[style*="font-family"]')) {
    if (/symbol|wingdings/i.test(el.style.fontFamily)) el.style.fontFamily = '';
    else el.style.fontFamily = withFallback(el.style.fontFamily);
  }
  const tw = doc.createTreeWalker(doc.body, NodeFilter.SHOW_TEXT);
  for (let n = tw.nextNode(); n; n = tw.nextNode()) if (/[\uF000-\uF0FF]/.test(n.data)) n.data = fixPua(n.data);
  for (const a of doc.querySelectorAll('a[href]')) a.removeAttribute('href');
  for (const m of doc.querySelectorAll(`[id="${BREAK_MARK}"]`)) {
    const p = m.closest('p');
    if (p) p.style.breakBefore = 'column';
    m.removeAttribute('id');
  }
}

// Pages are cut from a column layout: the body text of a section flows through columns as wide as
// the page's text area, one column per page, with the page's side margins as the gap between them.
const PAGE_CSS = `
section.docx{display:block!important;position:relative;overflow:hidden;margin:0!important;box-shadow:none!important;background:#fff}
section.docx>header,section.docx>footer{position:absolute;margin:0!important}
.nv-flow{position:absolute;column-fill:auto;overflow:visible}
.nv-flow p[class*="heading"],.nv-flow p[class*="title"]{break-after:avoid}
.nv-flow tr{break-inside:avoid}
`;

const num = (v) => parseFloat(v) || 0;

async function layoutSection(doc, sec, pages) {
  const win = doc.defaultView;
  if (!doc.getElementById('nv-page-css')) {
    const st = doc.createElement('style');
    st.id = 'nv-page-css';
    st.textContent = PAGE_CSS;
    doc.head.append(st);
  }
  // No page size or margins in the file (some converters leave them out): A4, 2.5 cm margins.
  if (!sec.style.width) sec.style.width = '595.3pt';
  if (!sec.style.minHeight) sec.style.minHeight = '841.9pt';
  if (!sec.style.padding && !sec.style.paddingLeft) sec.style.padding = '72pt 72pt';
  const cs = win.getComputedStyle(sec);
  const W = sec.offsetWidth || 794;
  const H = toPx(win, sec.style.minHeight);
  const pl = num(cs.paddingLeft);
  const pr = num(cs.paddingRight);
  const pt = num(cs.paddingTop);
  const pb = num(cs.paddingBottom);
  const cw = Math.max(50, W - pl - pr);
  const ch = Math.max(50, H - pt - pb);
  const gap = pl + pr;
  sec.style.height = H + 'px';
  sec.style.minHeight = H + 'px';
  // Everything but headers and footers goes into the flow.
  const flow = doc.createElement('div');
  flow.className = 'nv-flow';
  for (const c of [...sec.children]) if (!/^(HEADER|FOOTER)$/.test(c.tagName)) flow.append(c);
  sec.append(flow);
  Object.assign(flow.style, { left: pl + 'px', top: pt + 'px', width: cw + 'px', height: ch + 'px', columnWidth: cw + 'px', columnGap: gap + 'px', columnCount: 'auto' });
  for (const hf of sec.querySelectorAll(':scope > header')) {
    // docx-preview pulls the header up into the top margin, to the header distance
    const top = Math.max(0, pt + lengthPx(win, hf.style.marginTop));
    Object.assign(hf.style, { left: pl + 'px', width: cw + 'px', top: top + 'px' });
  }
  for (const hf of sec.querySelectorAll(':scope > footer')) {
    Object.assign(hf.style, { left: pl + 'px', width: cw + 'px', top: H - pb + 'px' });
  }
  const sr = sec.getBoundingClientRect();
  const fr = flow.getBoundingClientRect();
  const step = cw + gap;
  const colOf = (x) => Math.max(0, Math.floor((x - fr.left + gap / 2) / step));
  // Text, by line, with the column (page) it is in.
  const runs = await textRuns(doc, flow, (r) => colOf(r.left));
  let last = 0;
  for (const r of runs) last = Math.max(last, r.k);
  for (const el of flow.querySelectorAll('img, svg, table, hr')) {
    for (const r of el.getClientRects()) if (r.width || r.height) last = Math.max(last, colOf(r.left + 1));
  }
  // A page element with nothing in it (what is left before a page break at the start of a
  // paragraph) isn't a page.
  if (!runs.length && !flow.querySelector('img, svg, table, hr') && pages.length) return;
  const count = last + 1;
  if (pages.length + count > MAX_PAGES) throw new ConvertError(t('convTooLarge'));
  const byPage = new Map();
  for (const r of runs) {
    if (!byPage.has(r.k)) byPage.set(r.k, []);
    byPage.get(r.k).push(r);
  }
  const hfRuns = {};
  for (const hf of sec.querySelectorAll(':scope > header, :scope > footer')) {
    const key = hf.tagName.toLowerCase() + ':' + (hf.dataset.nvHf || 'default');
    hf.dataset.nvKey = key;
    hfRuns[key] = await textRuns(doc, hf, () => 0);
  }
  const units = flowUnits(doc, flow, colOf, fr);
  const has = (k) => !!sec.querySelector(`:scope > [data-nv-key="${k}"]`);
  const startsSection = sec.dataset.nvFirst === '1';
  for (let k = 0; k < count; k++) {
    const n = pages.length + 1; // page number in the document
    const pick = (part) => {
      if (k === 0 && startsSection && has(part + ':first')) return part + ':first';
      if (n % 2 === 0 && has(part + ':even')) return part + ':even';
      return has(part + ':default') ? part + ':default' : null;
    };
    const show = [pick('header'), pick('footer')].filter(Boolean);
    const texts = [];
    for (const r of byPage.get(k) || []) texts.push({ ...r, x: r.left - fr.left - k * step + pl, y: r.top - sr.top });
    for (const key of show) for (const r of hfRuns[key] || []) texts.push({ ...r, x: r.left - sr.left, y: r.top - sr.top });
    // Only the blocks on this page are drawn (drawing the whole section for every page would make
    // long documents slow): from the first one, laid out again exactly where it was.
    const on = [];
    for (let i = 0; i < units.length; i++) if (units[i].k0 <= k && units[i].k1 >= k) on.push(i);
    const slice = on.length ? { units: on.map((i) => units[i]), lead: on[0] > 0, k0: units[on[0]].k0 } : null;
    pages.push({ sec, flow, w: W, h: H, shift: (k - (slice ? slice.k0 : 0)) * step, fullShift: k * step, show, texts, slice });
  }
}

/**
 * The blocks of the flow in order (paragraphs and tables of each article; an article with its own
 * columns is one block), each with the pages it is on, where it starts, and the list numbers
 * before it (lists number themselves with CSS counters, which would start again on a page drawn
 * from its own blocks).
 */
function flowUnits(doc, flow, colOf, fr) {
  const win = doc.defaultView;
  const rules = counterRules(doc);
  const values = {};
  for (const r of rules) if (r.root) for (const [name, v] of r.reset) values[name] = v;
  const apply = (el) => {
    for (const r of rules) {
      if (r.root || !el.matches(r.sel)) continue;
      for (const [name, v] of r.reset) values[name] = v;
      for (const [name, v] of r.inc) values[name] = (values[name] || 0) + v;
      for (const [name, v] of r.set) values[name] = v;
    }
  };
  const units = [];
  let k = 0;
  for (const c of flow.children) {
    const own = c.tagName === 'ARTICLE' && !c.style.columnCount && !win.getComputedStyle(c).columnCount.match(/^[2-9]/);
    for (const el of own ? [...c.children] : [c]) {
      const rects = [...el.getClientRects()].filter((r) => r.width || r.height);
      const k0 = rects.length ? colOf(rects[0].left + 1) : k;
      let k1 = k0;
      for (const r of rects) k1 = Math.max(k1, colOf(r.left + 1));
      const top = rects.length ? rects[0].top - fr.top : 0;
      const before = { ...values };
      if (rules.length) {
        if (el.matches('[class*="docx-num-"]')) apply(el);
        for (const d of el.querySelectorAll('[class*="docx-num-"]')) apply(d);
      }
      units.push({ el, parent: own ? c : null, k0, k1, top, mt: num(win.getComputedStyle(el).marginTop), counters: before });
      k = k1;
    }
  }
  return units;
}

/** docx-preview's counter rules: {sel, root, reset, inc, set} with [[name, value]] lists. */
function counterRules(doc) {
  if (doc.__nvCounters) return doc.__nvCounters;
  const parse = (v, dflt) => {
    const parts = String(v || '').trim().split(/\s+/);
    const out = [];
    for (let i = 0; i < parts.length; i++) {
      const name = parts[i];
      if (!name || name === 'none' || /^-?\d+$/.test(name)) continue;
      let n = dflt;
      if (/^-?\d+$/.test(parts[i + 1] || '')) n = parseInt(parts[++i], 10);
      if (/^docx-/.test(name)) out.push([name, n]);
    }
    return out;
  };
  const rules = [];
  for (const sheet of doc.styleSheets) {
    let list;
    try { list = sheet.cssRules; } catch { continue; }
    for (const r of list) {
      if (!r.style || !r.selectorText) continue;
      const reset = parse(r.style.counterReset, 0);
      const inc = parse(r.style.counterIncrement, 1);
      const set = parse(r.style.counterSet, 0);
      if (!reset.length && !inc.length && !set.length) continue;
      const root = /^:root$|^html$/i.test(r.selectorText.trim());
      const sel = r.selectorText.replace(/::?before|::?after|::?marker/g, '');
      try { if (!root) doc.body.matches(sel); } catch { continue; }
      rules.push({ sel, root, reset, inc, set });
    }
  }
  doc.__nvCounters = rules;
  return rules;
}

/** A section with only what one page shows: its header and footer, and the flow's blocks on it. */
function pageSection(pg) {
  const { sec, flow, slice } = pg;
  const out = sec.cloneNode(false);
  for (const c of sec.children) if (c !== flow && pg.show.includes(c.dataset.nvKey)) out.append(c.cloneNode(true));
  const f = flow.cloneNode(false);
  out.append(f);
  let parent = null;
  let into = f;
  slice.units.forEach((u, i) => {
    if (u.parent !== parent) {
      parent = u.parent;
      into = parent ? f.appendChild(parent.cloneNode(false)) : f;
    }
    const el = u.el.cloneNode(true);
    if (i === 0 && slice.lead) {
      // the space above the first block on its first page, and the list numbers so far
      const h = u.top - u.mt;
      const spacer = (u.el.ownerDocument).createElement('div');
      spacer.style.height = Math.max(0, h) + 'px';
      const sets = Object.entries(u.counters).map(([name, v]) => name + ' ' + v).join(' ');
      if (sets) spacer.style.counterSet = sets;
      into.append(spacer);
      if (h < 0.5) el.style.marginTop = '0';
    }
    into.append(el);
  });
  return out;
}

/** A CSS length (may be negative, may be calc()) in pixels. */
function lengthPx(win, len) {
  if (!len) return 0;
  const d = win.document.createElement('div');
  d.style.cssText = 'position:absolute;visibility:hidden;height:0';
  d.style.marginTop = len;
  win.document.body.append(d);
  const v = num(win.getComputedStyle(d).marginTop);
  d.remove();
  return v;
}

function toPx(win, len) {
  const d = win.document.createElement('div');
  d.style.cssText = 'position:absolute;visibility:hidden;height:' + len;
  win.document.body.append(d);
  const h = d.getBoundingClientRect().height;
  d.remove();
  return h || 1123;
}

/**
 * The text below `root` as runs on one line each: {t, left, right, top, h, size, k}. Where a line
 * ends inside a text node is found by halving (everything between two characters on the same line
 * is on that line), so long paragraphs cost a few measurements per line, not one per character.
 */
async function textRuns(doc, root, colOf) {
  const out = [];
  const range = doc.createRange();
  const win = doc.defaultView;
  const tw = doc.createTreeWalker(root, NodeFilter.SHOW_TEXT);
  let budget = 0;
  for (let node = tw.nextNode(); node; node = tw.nextNode()) {
    const s = node.data;
    if (!s.trim()) continue;
    const el = node.parentElement;
    if (!el) continue;
    const size = num(win.getComputedStyle(el).fontSize) || 14;
    const rectAt = (i) => {
      range.setStart(node, i);
      range.setEnd(node, i + 1);
      const rs = range.getClientRects();
      return rs.length ? rs[0] : null;
    };
    const same = (a, b) => a && b && Math.abs(a.top - b.top) < Math.max(2, a.height / 2) && colOf(a) === colOf(b) && b.left >= a.left - 1;
    let i = 0;
    while (i < s.length) {
      // skip characters that aren't drawn (spaces at line ends, collapsed space)
      let a = rectAt(i);
      while (i < s.length && (!a || (!a.width && /\s/.test(s[i])))) { i++; a = i < s.length ? rectAt(i) : null; }
      if (i >= s.length || !a) break;
      // the last character on a's line
      let lo = i;
      let hi = s.length - 1;
      const end = rectAt(hi);
      if (!same(a, end)) {
        let step = 1;
        while (lo + step < hi && same(a, rectAt(lo + step))) { lo += step; step *= 2; }
        let top = Math.min(hi, lo + step);
        while (top - lo > 1) {
          const mid = (lo + top) >> 1;
          if (same(a, rectAt(mid))) lo = mid; else top = mid;
        }
        hi = lo;
      }
      let b = rectAt(hi);
      let j = hi;
      while (j > i && (!b || !b.width)) b = rectAt(--j);
      const text = s.slice(i, hi + 1).replace(/[\u0000-\u001f]/g, ' ');
      if (text.trim()) out.push({ t: text, left: a.left, right: (b || a).right, top: Math.min(a.top, (b || a).top), h: Math.max(a.height, (b || a).height), size, k: colOf(a) });
      i = hi + 1;
      if (++budget % 400 === 0) await idle();
    }
  }
  return out;
}

// ---------------------------------------------------------------------- drawing pages
function serialize(doc, sec) {
  return new doc.defaultView.XMLSerializer().serializeToString(sec)
    // characters XML doesn't allow (the picture would fail to load)
    .replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\uFFFE\uFFFF]/g, '')
    .replace(/[\ud800-\udbff](?![\udc00-\udfff])|(^|[^\ud800-\udbff])[\udc00-\udfff]/g, '$1');
}
const escXml = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

async function drawPage(canvas, pg, html, css, shift, n, total) {
  const { w, h } = pg;
  const only = pg.show.map((k) => `[data-nv-key="${k}"]`).join(',');
  const pageCss = `.nv-flow{transform:translateX(-${shift}px)}[data-nv-key]{display:none!important}${only ? only + '{display:block!important}' : ''}`;
  const body = html.split(PAGE_MARK).join(String(n)).split(PAGES_MARK).join(String(total));
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}"><foreignObject x="0" y="0" width="${w}" height="${h}">`
    + `<div xmlns="http://www.w3.org/1999/xhtml" style="width:${w}px;height:${h}px;overflow:hidden;background:#fff"><style>${escXml(css + pageCss)}</style>${body}</div></foreignObject></svg>`;
  const img = new Image();
  img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg);
  try {
    await img.decode();
  } catch (e) {
    console.warn('page picture failed', e);
    throw new ConvertError(t('convBroken'));
  }
  let scale = SCALE;
  if (w * h * scale * scale > MAX_PAGE_PX) scale = Math.sqrt(MAX_PAGE_PX / (w * h));
  canvas.width = Math.max(1, Math.round(w * scale));
  canvas.height = Math.max(1, Math.round(h * scale));
  const g = canvas.getContext('2d', { alpha: false, willReadFrequently: true });
  g.fillStyle = '#fff';
  g.fillRect(0, 0, canvas.width, canvas.height);
  g.drawImage(img, 0, 0, canvas.width, canvas.height);
  const gray = await grayPage(canvas, g);
  if (gray) return gray;
  const blob = await new Promise((r) => canvas.toBlob(r, 'image/png'));
  if (!blob) throw new ConvertError(t('convBroken'));
  return { png: new Uint8Array(await blob.arrayBuffer()) };
}

/**
 * A page without colour (most text pages) as 8-bit gray rows, compressed: well under half the
 * size of the colour picture. Null when the page has colour (or the browser can't compress).
 */
async function grayPage(canvas, g) {
  if (typeof CompressionStream !== 'function') return null;
  const w = canvas.width;
  const h = canvas.height;
  const img = g.getImageData(0, 0, w, h).data;
  const px = new Uint32Array(img.buffer, img.byteOffset, w * h);
  const rows = new Uint8Array((w + 1) * h); // each row starts with PNG filter type 0 (none)
  for (let y = 0, i = 0, q = 0; y < h; y++) {
    q++;
    for (let x = 0; x < w; x++, i++) {
      const v = px[i];
      if (v === 0xffffffff) { rows[q++] = 255; continue; } // white (most of a page)
      const r = v & 255;
      const gg = (v >> 8) & 255;
      const b = (v >> 16) & 255;
      if (r - gg > 8 || gg - r > 8 || r - b > 8 || b - r > 8) return null;
      rows[q++] = (r * 77 + gg * 150 + b * 29) >> 8;
    }
  }
  const data = new Uint8Array(await new Response(new Blob([rows]).stream().pipeThrough(new CompressionStream('deflate'))).arrayBuffer());
  return { gray: data, w, h };
}

/**
 * A PNG from the canvas as a PDF image, without decoding it: its compressed rows are what PDF's
 * Flate filter with PNG predictors reads (8-bit RGB, not interlaced: what an opaque canvas gives).
 */
function grayImage(pdf, { gray, w, h }) {
  const dict = pdf.context.obj({
    Type: 'XObject', Subtype: 'Image', Width: w, Height: h, ColorSpace: 'DeviceGray', BitsPerComponent: 8,
    Filter: 'FlateDecode', DecodeParms: { Predictor: 15, Colors: 1, BitsPerComponent: 8, Columns: w }, Length: gray.length,
  });
  return pdf.context.register(PDFRawStream.of(dict, gray));
}

async function pngImage(pdf, b) {
  const dv = new DataView(b.buffer, b.byteOffset, b.byteLength);
  let p = 8;
  let w = 0;
  let h = 0;
  let type = -1;
  const parts = [];
  let len = 0;
  while (p + 8 <= b.length) {
    const n = dv.getUint32(p);
    const name = String.fromCharCode(b[p + 4], b[p + 5], b[p + 6], b[p + 7]);
    if (name === 'IHDR') {
      w = dv.getUint32(p + 8);
      h = dv.getUint32(p + 12);
      type = b[p + 17];
      if (b[p + 16] !== 8 || b[p + 20] !== 0 || (type !== 2 && type !== 6)) throw new ConvertError(t('convBroken'));
    } else if (name === 'IDAT') {
      parts.push(b.subarray(p + 8, p + 8 + n));
      len += n;
    } else if (name === 'IEND') break;
    p += 12 + n;
  }
  if (type === 6) return (await pdf.embedPng(b)).ref; // with transparency (not expected): the slow way
  const data = new Uint8Array(len);
  let o = 0;
  for (const c of parts) { data.set(c, o); o += c.length; }
  const dict = pdf.context.obj({
    Type: 'XObject', Subtype: 'Image', Width: w, Height: h, ColorSpace: 'DeviceRGB', BitsPerComponent: 8,
    Filter: 'FlateDecode', DecodeParms: { Predictor: 15, Colors: 3, BitsPerComponent: 8, Columns: w }, Length: len,
  });
  return pdf.context.register(PDFRawStream.of(dict, data));
}

/**
 * A font for invisible text: no glyphs, each character code is its Unicode value (UTF-16, two
 * bytes), every character 1 em wide; the text is stretched to the width it has on the page.
 */
function textFont(pdf) {
  const ctx = pdf.context;
  const lines = [];
  for (let hi = 0; hi < 256; hi++) {
    if (hi >= 0xd8 && hi <= 0xdf) continue;
    const x = hi.toString(16).padStart(2, '0');
    lines.push(`<${x}00> <${x}ff> <${x}00>`);
  }
  let ranges = '';
  for (let i = 0; i < lines.length; i += 100) {
    const part = lines.slice(i, i + 100);
    ranges += `${part.length} beginbfrange\n${part.join('\n')}\nendbfrange\n`;
  }
  const cmap = '/CIDInit /ProcSet findresource begin\n12 dict begin\nbegincmap\n'
    + '/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def\n/CMapName /Adobe-Identity-UCS def\n/CMapType 2 def\n'
    + `1 begincodespacerange\n<0000> <FFFF>\nendcodespacerange\n${ranges}endcmap\nCMapName currentdict /CMap defineresource pop\nend\nend`;
  const toUnicode = ctx.register(ctx.flateStream(cmap));
  const descriptor = ctx.register(ctx.obj({
    Type: 'FontDescriptor', FontName: 'NVText', Flags: 4, FontBBox: [0, -200, 1000, 800], ItalicAngle: 0,
    Ascent: 800, Descent: -200, CapHeight: 700, StemV: 80,
  }));
  const cid = ctx.register(ctx.obj({
    Type: 'Font', Subtype: 'CIDFontType2', BaseFont: 'NVText', FontDescriptor: descriptor, DW: 1000, CIDToGIDMap: 'Identity',
    CIDSystemInfo: { Registry: PDFString.of('Adobe'), Ordering: PDFString.of('Identity'), Supplement: 0 },
  }));
  return ctx.register(ctx.obj({ Type: 'Font', Subtype: 'Type0', BaseFont: 'NVText', Encoding: 'Identity-H', DescendantFonts: [cid], ToUnicode: toUnicode }));
}

function textOps(pg, n, total) {
  const ops = [pushGraphicsState(), beginText(), setTextRenderingMode(3)];
  for (const r of pg.texts) {
    const str = r.t.split(PAGE_MARK).join(String(n)).split(PAGES_MARK).join(String(total)).replace(/\s+$/, '');
    const codes = [];
    for (const ch of str) {
      const c = ch.codePointAt(0);
      if (c < 0x10000 && (c < 0xd800 || c > 0xdfff)) codes.push(c);
    }
    if (!codes.length || !codes.some((c) => c > 32)) continue;
    const size = Math.max(1, Math.min(r.size, r.h) * PT);
    const width = Math.max(1, (r.right - r.left) * PT);
    const squeeze = Math.max(1, Math.min(1000, (width / (codes.length * size)) * 100));
    const baseline = (pg.h - (r.y + r.h / 2 + Math.min(r.size, r.h) * 0.35)) * PT;
    ops.push(
      setFontAndSize('NVText', size), setCharacterSqueeze(squeeze), setTextMatrix(1, 0, 0, 1, r.x * PT, baseline),
      showText(PDFHexString.of(codes.map((c) => c.toString(16).padStart(4, '0')).join(''))),
    );
  }
  ops.push(endText(), popGraphicsState());
  return ops;
}
