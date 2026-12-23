// Exporting pages: a new PDF made of the chosen pages (copied as-is, so they stay sharp),
// PNG images of them, or those images bundled into one ZIP file. Plus saving any file.

import { drawInk, inkIntoPdfPage } from './ink.js';

const PDF_LIB = new URL('../vendor/pdf-lib/pdf-lib.esm.min.js', import.meta.url).href;
const IMAGE_LONG_SIDE = 2200; // px of the longer page side in exported images (~190 dpi for A4)
const CHUNK = 1536 * 1024; // bytes per piece handed to the Android app (keeps strings small)

let pdfLibPromise;
const loadPdfLib = () => pdfLibPromise || (pdfLibPromise = import(PDF_LIB));

/** Characters Android/Windows don't allow in file names → "_". Falls back to `fallback`. */
export function safeFileName(name, fallback = 'note') {
  const s = String(name || '').replace(/[\\/:*?"<>|\u0000-\u001f]/g, '_').replace(/\s+/g, ' ').trim().replace(/^\.+/, '');
  return (s || fallback).slice(0, 120);
}

/**
 * A new PDF with only the given pages (1-based, in the given order). `inkOf(n)`: handwriting to
 * draw onto page n, {strokes, vt} (see ink.js), or nothing.
 */
export async function extractPdf(srcBlob, pageNums, inkOf = null) {
  const lib = await loadPdfLib();
  const { PDFDocument } = lib;
  const src = await PDFDocument.load(await srcBlob.arrayBuffer(), { ignoreEncryption: true, updateMetadata: false });
  if (src.isEncrypted) throw encrypted(); // (its pages can't be copied readable: see imagesPdf)
  // A link or form field on a picked page can point at another page: copied with it, that page
  // (its whole content) would ride along unseen. Such entries are left out (see keepToPage).
  let bytes;
  try {
    const pages = src.getPages();
    const looked = new Set(); // (shared resources looked through once)
    const done = new Set(); // (forms whose resources were cut already)
    const budget = { bytes: 256 * 1024 * 1024, scopes: 20000 }; // (beyond: drawn instead)
    const picked = new Set(pageNums);
    for (const n of picked) keepToPage(lib, src.context, pages[n - 1], looked, done, budget);
    noHiddenParts(lib, src.context, pages, picked, budget);
    const out = await PDFDocument.create();
    const copied = await out.copyPages(src, pageNums.map((n) => n - 1));
    copied.forEach((p, k) => {
      out.addPage(p);
      const ink = inkOf && inkOf(pageNums[k]);
      if (ink && ink.strokes.length) inkIntoPdfPage(lib, p, ink.strokes, ink.vt);
    });
    bytes = await out.save();
  } catch (e) {
    // (nested too deep, or a page tree that loops: drawn instead)
    if (e instanceof RangeError) throw tangled();
    throw e;
  }
  return new Blob([bytes], { type: 'application/pdf' });
}

/**
 * Pictures and forms a picked page doesn't show whole (placed partly off its box, clipped, or
 * drawn from notes, patterns or masks whose placing isn't followed here), and its content
 * streams: when a page left out reaches any of them too, that page may show the part hidden here
 * (a two-page spread cut by boxes or by placing), so the picked pages are drawn instead.
 */
function noHiddenParts(lib, ctx, pages, picked, budget) {
  const { PDFName, PDFDict, PDFArray, PDFRef, PDFStream } = lib;
  const RES = PDFName.of('Resources');
  const XO = PDFName.of('XObject');
  const SUBTYPE = PDFName.of('Subtype');
  const TYPE = PDFName.of('Type');
  const num = (o) => { const v = ctx.lookup(o); return v && typeof v.asNumber === 'function' ? v.asNumber() : NaN; };
  const rectOf = (o) => {
    const a = ctx.lookup(o);
    if (!(a instanceof PDFArray) || a.size() < 4) return null;
    const [x1, y1, x2, y2] = [0, 1, 2, 3].map((k) => num(a.get(k)));
    if (![x1, y1, x2, y2].every(Number.isFinite)) return null;
    return [Math.min(x1, x2), Math.min(y1, y2), Math.max(x1, x2), Math.max(y1, y2)];
  };
  const mul = (a, b) => [a[0] * b[0] + a[1] * b[2], a[0] * b[1] + a[1] * b[3], a[2] * b[0] + a[3] * b[2], a[2] * b[1] + a[3] * b[3], a[4] * b[0] + a[5] * b[2] + b[4], a[4] * b[1] + a[5] * b[3] + b[5]];
  const extent = (r, m) => {
    const pts = [[r[0], r[1]], [r[2], r[1]], [r[0], r[3]], [r[2], r[3]]].map(([x, y]) => [m[0] * x + m[2] * y + m[4], m[1] * x + m[3] * y + m[5]]);
    const xs = pts.map((p) => p[0]);
    const ys = pts.map((p) => p[1]);
    return [Math.min(...xs), Math.min(...ys), Math.max(...xs), Math.max(...ys)];
  };
  const inside = (r, c) => r[0] >= c[0] - 0.5 && r[1] >= c[1] - 0.5 && r[2] <= c[2] + 0.5 && r[3] <= c[3] + 0.5;
  const cut = (a, b) => [Math.max(a[0], b[0]), Math.max(a[1], b[1]), Math.min(a[2], b[2]), Math.min(a[3], b[3])];
  const straight = (m) => Math.abs(m[1]) < 1e-9 && Math.abs(m[2]) < 1e-9;
  const ID = [1, 0, 0, 1, 0, 0];
  const whole = new Map(); // ref → shown whole wherever placed on the picked pages
  const mine = new Set(); // refs the picked pages lead to (their own content streams included)
  const contentRefs = new Set(); // the picked pages' content streams
  let steps = 3000000;
  const step = () => { if (--steps < 0) throw tangled(); };
  for (const n of picked) {
    const node = pages[n - 1].node;
    const box = rectOf(node.getInheritableAttribute(PDFName.of('CropBox'))) || rectOf(node.getInheritableAttribute(PDFName.of('MediaBox')));
    if (!box) throw tangled();
    // Everything the page leads to (but other pages).
    const all = node.entries().filter(([k]) => k !== PDFName.of('Parent')).map(([, v]) => v);
    while (all.length) {
      step();
      let o = all.pop();
      if (o instanceof PDFRef) { if (mine.has(o)) continue; mine.add(o); o = ctx.lookup(o); }
      const d = o instanceof PDFStream ? o.dict : o;
      if (d instanceof PDFDict) {
        const t = d.get(TYPE);
        if (t === PDFName.of('Page') || t === PDFName.of('Pages')) continue;
        for (const [, v] of d.entries()) all.push(v);
      } else if (o instanceof PDFArray) for (let i = 0; i < o.size(); i++) all.push(o.get(i));
    }
    // Where its pictures and forms are placed (from its content, into forms).
    const contents = node.lookup(PDFName.of('Contents'));
    const refs = contents instanceof PDFArray ? Array.from({ length: contents.size() }, (_, i) => contents.get(i)) : [node.get(PDFName.of('Contents'))];
    for (const r of refs) if (r instanceof PDFRef) contentRefs.add(r);
    const parts = contents instanceof PDFArray ? Array.from({ length: contents.size() }, (_, i) => contents.lookup(i)) : contents ? [contents] : [];
    const bytes = parts.map((st) => streamBytes(lib, st, budget));
    let joined = new Uint8Array(bytes.reduce((t, p) => t + p.length + 1, 0));
    let at = 0;
    for (const p of bytes) { joined.set(p, at); at += p.length; joined[at++] = 10; }
    const work = [{ bytes: joined, res: node.lookup(RES), m: ID, clip: box, exact: true }];
    while (work.length) {
      step();
      const it = work.pop();
      const xo = it.res instanceof PDFDict ? it.res.lookup(XO) : null;
      const gsd = it.res instanceof PDFDict ? it.res.lookup(PDFName.of('ExtGState')) : null;
      const masks = (name) => {
        const g = gsd instanceof PDFDict ? gsd.lookup(PDFName.of(name)) : null;
        if (!(g instanceof PDFDict)) return null;
        const set = {};
        const sm = g.get(PDFName.of('SMask'));
        if (sm) set.sm = sm !== PDFName.of('None');
        for (const k of ['CA', 'ca']) {
          if (!g.get(PDFName.of(k))) continue;
          const a = num(g.get(PDFName.of(k)));
          set[k] = Number.isFinite(a) ? a : 0; // (not a number: counts as hiding)
        }
        return set;
      };
      for (const pl of placesOf(it.bytes, masks)) {
        step();
        const ref = xo instanceof PDFDict ? xo.get(PDFName.of(pl.name)) : null;
        const o = ctx.lookup(ref);
        if (!(ref instanceof PDFRef) || !(o instanceof PDFStream)) continue;
        const m = mul(pl.m, it.m);
        const form = o.dict.lookup(SUBTYPE) !== PDFName.of('Image');
        const fm = form ? mul(rectOf(o.dict.get(PDFName.of('Matrix'))) ? [0, 1, 2, 3, 4, 5].map((k) => num(o.dict.lookup(PDFName.of('Matrix')).get(k))) : ID, m) : m;
        const bbox = form ? rectOf(o.dict.get(PDFName.of('BBox'))) : [0, 0, 1, 1];
        const ext = bbox && fm.every(Number.isFinite) ? extent(bbox, fm) : null;
        // (a rectangle it is clipped to, placed in the page by this stream's matrix)
        const clip = pl.clip ? (straight(it.m) ? cut(it.clip, extent(pl.clip, it.m)) : null) : it.clip;
        // Hidden in part by a mask or transparency (a picture isn't stroked: stroke opacity doesn't
        // count for it), or by an opaque rectangle painted over it afterwards.
        const faded = pl.gs.sm || pl.gs.ca < 1 || (form && pl.gs.CA < 1);
        const covered = !form && !!ext && pl.coveredBy.some((r) => {
          const c = straight(it.m) ? extent(r, it.m) : null;
          return !c || (Math.min(c[2], ext[2]) - Math.max(c[0], ext[0]) > 0.5 && Math.min(c[3], ext[3]) - Math.max(c[1], ext[1]) > 0.5);
        });
        const full = !!ext && !!clip && it.exact && !pl.clipped && !faded && !covered && inside(ext, clip);
        whole.set(ref, (whole.has(ref) ? whole.get(ref) : true) && full);
        if (form && ext) {
          const own = o.dict.lookup(RES);
          work.push({ bytes: streamBytes(lib, o, budget), res: own instanceof PDFDict ? own : it.res, m: fm, clip: cut(clip || it.clip, ext), exact: it.exact && !!clip && !pl.clipped && !faded && straight(fm) });
        }
      }
    }
  }
  // What can show only part of itself here: content streams, and pictures/forms not shown whole.
  const partly = new Set(contentRefs);
  for (const r of mine) {
    const o = ctx.lookup(r);
    if (!(o instanceof PDFStream)) continue;
    const st = o.dict.lookup(SUBTYPE);
    if ((st === PDFName.of('Image') || st === PDFName.of('Form')) && whole.get(r) !== true) partly.add(r);
  }
  if (!partly.size) return;
  // Reached from the pages left out? (Not through the picked pages' own notes and fields, which a
  // field spread over pages lists: reaching them isn't showing them.)
  const seen = new Set();
  for (const n of picked) {
    const an = pages[n - 1].node.lookup(PDFName.of('Annots'));
    if (an instanceof PDFArray) for (let k = 0; k < an.size(); k++) if (an.get(k) instanceof PDFRef) seen.add(an.get(k));
  }
  for (let i = 0; i < pages.length; i++) {
    if (picked.has(i + 1)) continue;
    const node = pages[i].node;
    const all = node.entries().filter(([k]) => k !== PDFName.of('Parent')).map(([, v]) => v);
    const inherited = node.getInheritableAttribute(RES); // (resources from the page tree above)
    if (inherited) all.push(inherited);
    while (all.length) {
      step();
      let o = all.pop();
      if (o instanceof PDFRef) {
        if (seen.has(o)) continue;
        seen.add(o);
        if (partly.has(o)) throw tangled();
        o = ctx.lookup(o);
      }
      const d = o instanceof PDFStream ? o.dict : o;
      if (d instanceof PDFDict) {
        const t = d.get(TYPE);
        if (t === PDFName.of('Page') || t === PDFName.of('Pages')) continue;
        for (const [, v] of d.entries()) all.push(v);
      } else if (o instanceof PDFArray) for (let k = 0; k < o.size(); k++) all.push(o.get(k));
    }
  }
}

/**
 * Where a content stream places pictures and forms: [{name, m (its matrix), clip (a rectangle it
 * is clipped to, in the stream's space, or null), clipped (clipped some other way, or masked)}].
 * `masks(name)`: what a graphics state sets of {sm (a soft mask), CA, ca}, or null if not known.
 */
function placesOf(b, masks) {
  const out = [];
  const covers = []; // ({at: how many placements came before, r: its rectangle})
  let m = [1, 0, 0, 1, 0, 0];
  let clip = null;
  let clipped = false;
  let gs = { sm: false, CA: 1, ca: 1 }; // (soft mask, transparency: what graphics states set)
  let path = []; // (the rectangles of the path being built; null once it is anything else)
  const stack = [];
  const straight = (t) => Math.abs(t[1]) < 1e-9 && Math.abs(t[2]) < 1e-9;
  scanOps(b, (word, ops) => {
    const v = ops.filter((o) => o.t === 'v').map((o) => o.v);
    if (word === 'q') stack.push([m, clip, clipped, gs]);
    else if (word === 'Q') { if (stack.length) [m, clip, clipped, gs] = stack.pop(); }
    else if (word === 'cm') {
      if (v.length !== 6 || !v.every(Number.isFinite)) { m = [NaN, NaN, NaN, NaN, NaN, NaN]; return; }
      const a = v;
      m = [a[0] * m[0] + a[1] * m[2], a[0] * m[1] + a[1] * m[3], a[2] * m[0] + a[3] * m[2], a[2] * m[1] + a[3] * m[3], a[4] * m[0] + a[5] * m[2] + m[4], a[4] * m[1] + a[5] * m[3] + m[5]];
    } else if (word === 're') {
      if (path && v.length === 4 && v.every(Number.isFinite)) path.push(v);
      else path = null;
    } else if (word === 'm' || word === 'l' || word === 'c' || word === 'v' || word === 'y' || word === 'h') path = null;
    else if (word === 'W' || word === 'W*') {
      // A clip to one rectangle (squarely placed) is followed; any other clip counts as hiding.
      if (path && path.length === 1 && straight(m) && m.every(Number.isFinite)) {
        const [x, y, w, h] = path[0];
        const pts = [[x, y], [x + w, y + h]].map(([px, py]) => [m[0] * px + m[2] * py + m[4], m[1] * px + m[3] * py + m[5]]);
        const r = [Math.min(pts[0][0], pts[1][0]), Math.min(pts[0][1], pts[1][1]), Math.max(pts[0][0], pts[1][0]), Math.max(pts[0][1], pts[1][1])];
        clip = clip ? [Math.max(clip[0], r[0]), Math.max(clip[1], r[1]), Math.min(clip[2], r[2]), Math.min(clip[3], r[3])] : r;
        if (!(clip[0] < clip[2] && clip[1] < clip[3])) clipped = true; // (nothing left: all hidden)
      } else clipped = true;
    } else if (['n', 'S', 's', 'f', 'F', 'f*', 'B', 'B*', 'b', 'b*'].includes(word)) {
      // An opaque filled rectangle covers what is under it (a white box over part of a scan).
      if (word !== 'n' && word !== 'S' && word !== 's' && path && path.length && !gs.sm && gs.ca >= 1 && straight(m) && m.every(Number.isFinite)) {
        for (const [x, y, w, h] of path) {
          const pts = [[x, y], [x + w, y + h]].map(([px, py]) => [m[0] * px + m[2] * py + m[4], m[1] * px + m[3] * py + m[5]]);
          covers.push({ at: out.length, r: [Math.min(pts[0][0], pts[1][0]), Math.min(pts[0][1], pts[1][1]), Math.max(pts[0][0], pts[1][0]), Math.max(pts[0][1], pts[1][1])] });
        }
      }
      path = [];
    }
    else if (word === 'Tr') { if (v.length && v[0] >= 4) clipped = true; }
    else if (word === 'gs') {
      const last = ops[ops.length - 1];
      const set = last && last.t === 'n' ? masks(last.v) : null;
      if (!set) clipped = true; // (not known: counts as hiding from here on)
      else gs = { ...gs, ...set };
    } else if (word === 'Do') {
      const last = ops[ops.length - 1];
      if (last && last.t === 'n') out.push({ name: last.v, m, clip, clipped, gs });
    }
  });
  // (what is covered after being placed)
  out.forEach((pl, k) => { pl.coveredBy = covers.filter((c) => c.at > k).map((c) => c.r); });
  return out;
}

/**
 * Take off a page whatever leads (through references) to a page or the page tree: copied along,
 * that page would ride in the new file unseen (another page's content, or this one twice). And
 * keep of its resources (pictures, drawings, fonts…) only those it uses: a dictionary shared by
 * every page would bring the other pages' pictures along. What can't be cut so throws `tangled`.
 */
function keepToPage(lib, ctx, page, looked, done, budget) {
  const { PDFArray, PDFDict, PDFName } = lib;
  const node = page.node;
  const P = PDFName.of('P');
  const PARENT = PDFName.of('Parent');
  const WIDGET = PDFName.of('Widget');
  const SUBTYPE = PDFName.of('Subtype');
  const KEEP = ['Contents', 'Resources', 'MediaBox', 'CropBox', 'BleedBox', 'TrimBox', 'ArtBox', 'Rotate', 'UserUnit'];
  const kept = [];
  for (const [key, value] of node.entries()) {
    const k = key.decodeText ? key.decodeText() : String(key).replace(/^\//, '');
    if (k === 'Parent' || k === 'Type' || KEEP.includes(k)) continue;
    if (k === 'Annots') {
      const list = node.lookup(key);
      if (!(list instanceof PDFArray)) { node.delete(key); continue; }
      for (let i = 0; i < list.size(); i++) {
        const a = list.get(i);
        // (its optional note of the page it is on would copy that page a second time)
        const dict = ctx.lookup(a);
        if (dict instanceof PDFDict) {
          dict.delete(P);
          // A form field's box: it shows its own look (the field, spread over other pages, isn't
          // copied anyway), so it stays without the link to the field.
          if (dict.get(SUBTYPE) === WIDGET) dict.delete(PARENT);
        }
        if (!leadsElsewhere(lib, ctx, a)) kept.push(a);
      }
      if (kept.length) node.set(key, ctx.obj(kept)); else node.delete(key);
    } else if (leadsElsewhere(lib, ctx, value)) node.delete(key);
  }
  // The page's own drawing, and the looks of the notes and fields kept on it.
  const RES = PDFName.of('Resources');
  const res = node.lookup(RES) || (node.getInheritableAttribute ? ctx.lookup(node.getInheritableAttribute(RES)) : null);
  const contents = node.lookup(PDFName.of('Contents'));
  const streams = contents instanceof PDFArray ? Array.from({ length: contents.size() }, (_, i) => contents.lookup(i)) : contents ? [contents] : [];
  const scopes = [{ streams, res, set: (r) => node.set(RES, r) }];
  // The notes and fields kept on it: every drawing they lead to (their looks, button icons, …)
  // with resources of its own is cut the same way.
  const { PDFStream, PDFRef } = lib;
  const walk = kept.slice();
  const walked = new Set();
  let steps = 200000; // (per page)
  while (walk.length) {
    if (--steps < 0) throw tangled();
    let o = walk.pop();
    if (o instanceof PDFRef) {
      if (walked.has(o)) continue;
      walked.add(o);
      o = ctx.lookup(o);
    }
    const dict = o instanceof PDFStream ? o.dict : o;
    if (dict instanceof PDFDict) {
      const own = dict.lookup(RES);
      if (o instanceof PDFStream && own instanceof PDFDict && !done.has(o)) {
        done.add(o);
        scopes.push({ streams: [o], res: own, set: (r) => dict.set(RES, r) });
      }
      for (const [k, v] of dict.entries()) if (k !== RES) walk.push(v);
    } else if (o instanceof PDFArray) {
      for (let i = 0; i < o.size(); i++) walk.push(o.get(i));
    }
  }
  keepUsedResources(lib, ctx, scopes, done, budget);
  // Whatever the page still leads to: a drawing with resources of its own that wasn't cut above
  // (reached some way not followed) could carry anything, so the page is drawn instead.
  // (everything of the page that is copied: its contents too, which may carry resources of their own)
  const check = [...node.entries().filter(([k]) => k !== PARENT).map(([, v]) => v), ...kept];
  const checked = new Set();
  let left = 200000; // (per page)
  while (check.length) {
    if (--left < 0) throw tangled();
    let o = check.pop();
    if (o instanceof PDFRef) {
      if (checked.has(o)) continue;
      checked.add(o);
      o = ctx.lookup(o);
    }
    const dict = o instanceof PDFStream ? o.dict : o;
    if (dict instanceof PDFDict) {
      if (o instanceof PDFStream && dict.lookup(RES) instanceof PDFDict && !done.has(o)) throw tangled();
      for (const [, v] of dict.entries()) check.push(v);
    } else if (o instanceof PDFArray) {
      for (let i = 0; i < o.size(); i++) check.push(o.get(i));
    }
  }
  // What is copied as it is (sizes and turn too, inherited ones included) mustn't lead to a page.
  const INHERITED = new Set(['Resources', 'MediaBox', 'CropBox', 'Rotate']);
  for (const k of KEEP) {
    const name = PDFName.of(k);
    const v = node.get(name) || (INHERITED.has(k) && node.getInheritableAttribute ? node.getInheritableAttribute(name) : null);
    if (v && leadsElsewhere(lib, ctx, v, looked)) throw tangled();
  }
}

// ---------------------------------------------------------------- which resources a page uses
const WS = new Set([0, 9, 10, 12, 13, 32]);
const DELIM = new Set([...'()<>[]{}/%'].map((c) => c.charCodeAt(0)));
const CATS = ['XObject', 'Font', 'ExtGState', 'Shading', 'ColorSpace', 'Pattern', 'Properties'];
// Device colours drawn with these when a scope defines them: used without being named.
const IMPLIED = new Set(['DefaultGray', 'DefaultRGB', 'DefaultCMYK']);

/** The bytes of a content stream, or tangled when they can't be read here. */
function streamBytes(lib, st, budget) {
  const { PDFRawStream, decodePDFRawStream } = lib;
  let bytes = null;
  try {
    if (st instanceof PDFRawStream) bytes = decodePDFRawStream(st).decode();
    else if (st && st.getContents) bytes = st.getContents();
  } catch {
    bytes = null;
  }
  if (!bytes) throw tangled();
  budget.bytes -= bytes.length;
  if (budget.bytes < 0) throw tangled();
  return bytes;
}

/**
 * What a content stream uses, by kind: {XObject: Set of names, Font: …}. Reads it as a PDF
 * content stream: strings, comments and inline image data are skipped, and only the operands of
 * the operators that use resources count.
 */
function usesOf(b, use) {
  scanOps(b, (word, ops) => {
    const names = ops.filter((o) => o.t === 'n').map((o) => o.v);
    const last = ops.length ? ops[ops.length - 1] : null;
    if (word === 'ID') {
      for (let k = 0; k + 1 < ops.length; k++) {
        if (ops[k].t === 'n' && (ops[k].v === 'CS' || ops[k].v === 'ColorSpace') && ops[k + 1].t === 'n') use.ColorSpace.add(ops[k + 1].v);
      }
    } else if (word === 'Do' && last && last.t === 'n') use.XObject.add(last.v);
    else if (word === 'Tf' && ops[0] && ops[0].t === 'n') use.Font.add(ops[0].v);
    else if (word === 'gs' && last && last.t === 'n') use.ExtGState.add(last.v);
    else if (word === 'sh' && last && last.t === 'n') use.Shading.add(last.v);
    else if ((word === 'cs' || word === 'CS') && last && last.t === 'n') use.ColorSpace.add(last.v);
    else if ((word === 'scn' || word === 'SCN') && last && last.t === 'n') use.Pattern.add(last.v);
    else if ((word === 'BDC' || word === 'DP') && ops.length === 2 && names.length === 2) use.Properties.add(names[1]);
  });
}

/**
 * Read a content stream token by token, calling onOp(operator, operands) for each operator.
 * Strings, comments and inline image data (BI … ID data EI) are skipped; 'ID' is reported with
 * the inline image's keys.
 */
function scanOps(b, onOp) {
  const n = b.length;
  let i = 0;
  let ops = [];
  let inline = false; // (between BI and ID: the inline image's own keys)
  const text = (from, to) => { let t = ''; for (let k = from; k < to; k++) t += String.fromCharCode(b[k]); return t; };
  while (i < n) {
    const c = b[i];
    if (WS.has(c)) { i++; continue; }
    if (c === 37) { while (i < n && b[i] !== 10 && b[i] !== 13) i++; continue; } // % comment
    if (c === 40) { // ( string )
      let depth = 1;
      i++;
      while (i < n && depth) {
        if (b[i] === 92) i += 2; // (an escaped character)
        else { if (b[i] === 40) depth++; else if (b[i] === 41) depth--; i++; }
      }
      ops.push({ t: 's' });
      continue;
    }
    if (c === 60) {
      if (b[i + 1] === 60) { ops.push({ t: '<<' }); i += 2; continue; }
      while (i < n && b[i] !== 62) i++; // <hex string>
      i++;
      ops.push({ t: 's' });
      continue;
    }
    if (c === 62) { ops.push({ t: '>>' }); i += b[i + 1] === 62 ? 2 : 1; continue; }
    if (c === 91 || c === 93 || c === 123 || c === 125) { ops.push({ t: String.fromCharCode(c) }); i++; continue; }
    if (c === 47) { // /Name
      const from = ++i;
      while (i < n && !WS.has(b[i]) && !DELIM.has(b[i])) i++;
      ops.push({ t: 'n', v: text(from, i).replace(/#([0-9a-fA-F]{2})/g, (_, h) => String.fromCharCode(parseInt(h, 16))) });
      continue;
    }
    const from = i;
    while (i < n && !WS.has(b[i]) && !DELIM.has(b[i])) i++;
    if (i === from) { i++; continue; } // (a stray delimiter)
    const word = text(from, i);
    if (/^[+-]?(\d+\.?\d*|\.\d+)$/.test(word)) { ops.push({ t: 'v', v: Number(word) }); continue; }
    if (word === 'true' || word === 'false' || word === 'null') { ops.push({ t: 'v', v: word === 'true' }); continue; }
    // An operator.
    if (word === 'BI') inline = true;
    else if (word === 'ID') {
      // The inline image: its keys, then exactly its data (its size from them), then EI. Data
      // that is encoded, or whose size can't be told, can't be skipped surely: drawn instead.
      const key = {};
      for (let k = 0; k < ops.length;) {
        if (ops[k].t !== 'n' || k + 1 >= ops.length) throw tangled(); // (not key, value: unknown)
        const name = ops[k].v;
        let v = ops[k + 1];
        k += 2;
        if (v.t === '[') { // (an array value: skipped)
          while (k < ops.length && ops[k].t !== ']') k++;
          k++;
          v = { t: 'a' };
        }
        key[name] = v;
      }
      onOp('ID', ops);
      const val = (a, b2) => key[a] || key[b2];
      const cs = val('CS', 'ColorSpace');
      if (val('F', 'Filter')) throw tangled();
      const mask = val('IM', 'ImageMask');
      const w = val('W', 'Width');
      const h = val('H', 'Height');
      const bpc = mask && mask.v === true ? { v: 1 } : val('BPC', 'BitsPerComponent');
      const comps = mask && mask.v === true ? 1
        : cs && cs.t === 'n' ? { G: 1, DeviceGray: 1, I: 1, Indexed: 1, RGB: 3, DeviceRGB: 3, CMYK: 4, DeviceCMYK: 4 }[cs.v] : 0;
      if (!w || !h || !bpc || !comps || !(w.v > 0) || !(h.v > 0) || !(bpc.v > 0)) throw tangled();
      const size = Math.ceil((w.v * comps * bpc.v) / 8) * h.v;
      i += 1 + size; // (the one white-space character after ID, then the data)
      while (i < n && WS.has(b[i])) i++;
      if (!(b[i] === 69 && b[i + 1] === 73)) throw tangled(); // (EI not where it should be)
      i += 2;
      inline = false;
    } else if (!inline) onOp(word, ops);
    if (!inline) ops = [];
  }
}

/**
 * Cut the resources of everything drawn on a page (its content, the looks of notes and fields on
 * it) down to what is used, following forms, patterns and soft masks into their own resources.
 * `scopes`: [{streams, res, set(newRes)}]. Anything that can't be told throws tangled.
 */
function keepUsedResources(lib, ctx, scopes, done, budget) {
  const { PDFDict, PDFName, PDFStream } = lib;
  const RES = PDFName.of('Resources');
  const nameOf = (key) => (key.decodeText ? key.decodeText() : String(key).replace(/^\//, ''));
  const work = scopes.slice();
  while (work.length) {
    if (--budget.scopes < 0) throw tangled();
    const scope = work.pop();
    const res = scope.res instanceof PDFDict ? scope.res : null;
    const use = Object.fromEntries(CATS.map((c) => [c, new Set()]));
    const read = new Set();
    const queue = []; // (forms without resources of their own: drawn with this scope's)
    const sub = (cat) => { const d = res && res.lookup(PDFName.of(cat)); return d instanceof PDFDict ? d : null; };
    const followed = new Set();
    // Something with resources of its own is a scope of its own; without, it draws with these.
    const drawing = (o) => {
      if (!o || followed.has(o)) return;
      followed.add(o);
      const dict = o instanceof PDFStream ? o.dict : o;
      if (!(dict instanceof PDFDict)) return;
      const own = dict.lookup(RES);
      if (own instanceof PDFDict) {
        if (!done.has(o)) { done.add(o); work.push({ streams: [o], res: own, set: (r) => dict.set(RES, r) }); }
      } else if (o instanceof PDFStream) queue.push(o);
    };
    // A page's contents are one program in pieces: read together.
    const parts = scope.streams.filter(Boolean).map((st) => { read.add(st); return streamBytes(lib, st, budget); });
    if (parts.length) {
      let all = parts[0];
      if (parts.length > 1) {
        all = new Uint8Array(parts.reduce((t, p) => t + p.length + 1, 0));
        let at = 0;
        for (const p of parts) { all.set(p, at); at += p.length; all[at++] = 10; }
      }
      usesOf(all, use);
    }
    for (let grew = true; grew;) {
      while (queue.length) {
        const st = queue.pop();
        if (read.has(st)) continue;
        read.add(st);
        usesOf(streamBytes(lib, st, budget), use);
      }
      // What the used names lead to.
      const before = queue.length;
      for (const name of use.XObject) {
        const o = sub('XObject') && ctx.lookup(sub('XObject').get(PDFName.of(name)));
        // (anything but a picture may draw: followed like a form)
        if (o instanceof PDFStream && o.dict.lookup(PDFName.of('Subtype')) !== PDFName.of('Image')) drawing(o);
      }
      const state = (gs) => {
        if (!(gs instanceof PDFDict)) return;
        const mask = gs.lookup(PDFName.of('SMask'));
        if (mask instanceof PDFDict) drawing(ctx.lookup(mask.get(PDFName.of('G'))));
        const font = gs.lookup(PDFName.of('Font')); // ([font size]: a font chosen without Tf)
        if (font instanceof lib.PDFArray && font.size()) checkFont(ctx.lookup(font.get(0)));
      };
      for (const name of use.ExtGState) state(sub('ExtGState') && ctx.lookup(sub('ExtGState').get(PDFName.of(name))));
      for (const name of use.Pattern) {
        const pat = sub('Pattern') && ctx.lookup(sub('Pattern').get(PDFName.of(name)));
        if (pat instanceof PDFStream) drawing(pat); // (a tiling pattern draws)
        const patDict = pat instanceof PDFStream ? pat.dict : pat;
        if (patDict instanceof PDFDict) state(patDict.lookup(PDFName.of('ExtGState'))); // (its own graphics state)
      }
      for (const name of use.Font) checkFont(sub('Font') && ctx.lookup(sub('Font').get(PDFName.of(name))));
      grew = queue.length !== before;
    }
    function checkFont(f) {
      // Type 3 glyphs are little drawings (with pictures, colours…) copied all together, also the
      // ones only other pages show: a page that uses such a font is drawn instead.
      if (f instanceof PDFDict && f.lookup(PDFName.of('Subtype')) === PDFName.of('Type3')) throw tangled();
    }
    if (!res) continue;
    // A copy with only what is used (other entries, like ProcSet, as they are).
    const out = {};
    for (const [key, value] of res.entries()) {
      const cat = nameOf(key);
      const d = ctx.lookup(value);
      if (!CATS.includes(cat) || !(d instanceof PDFDict)) { out[cat] = value; continue; }
      const keep = {};
      for (const [k, v] of d.entries()) {
        const nm = nameOf(k);
        if (use[cat].has(nm) || (cat === 'ColorSpace' && IMPLIED.has(nm))) keep[nm] = v;
      }
      out[cat] = ctx.obj(keep);
    }
    scope.set(ctx.obj(out));
  }
}

function leadsElsewhere(lib, ctx, start, seen = new Set()) {
  const { PDFRef, PDFDict, PDFArray, PDFStream, PDFName } = lib;
  const TYPE = PDFName.of('Type');
  const PAGE = PDFName.of('Page');
  const PAGES = PDFName.of('Pages');
  const stack = [start];
  let budget = 20000;
  while (stack.length) {
    if (--budget < 0) return true; // (too tangled to tell: left out)
    let o = stack.pop();
    if (o instanceof PDFRef) {
      if (seen.has(o)) continue;
      seen.add(o);
      o = ctx.lookup(o);
    }
    if (o instanceof PDFStream) o = o.dict;
    if (o instanceof PDFDict) {
      const type = o.get(TYPE);
      if (type === PAGE || type === PAGES) return true;
      for (const [, v] of o.entries()) stack.push(v);
    } else if (o instanceof PDFArray) {
      for (let i = 0; i < o.size(); i++) stack.push(o.get(i));
    }
  }
  return false;
}

/**
 * The whole file with handwriting drawn onto its own pages (so its outline, form fields and
 * details stay as they are). `inkOf(n)` as in extractPdf.
 */
export async function inkIntoWholePdf(srcBlob, inkOf) {
  const lib = await loadPdfLib();
  const doc = await lib.PDFDocument.load(await srcBlob.arrayBuffer(), { ignoreEncryption: true, updateMetadata: false });
  if (doc.isEncrypted) throw encrypted();
  doc.getPages().forEach((p, k) => {
    const ink = inkOf(k + 1);
    if (ink && ink.strokes.length) inkIntoPdfPage(lib, p, ink.strokes, ink.vt);
  });
  return new Blob([await doc.save()], { type: 'application/pdf' });
}

/**
 * An encrypted PDF (a password, or only print/copy limits): pdf-lib can't decrypt it, so pages copied
 * from it would come out blank. Such pages are drawn instead (imagesPdf).
 */
/** The picked pages are tied up with other pages in a way that can't be cut: draw them instead. */
function tangled() {
  const e = new Error('tangled');
  e.tangled = true;
  return e;
}

function encrypted() {
  const e = new Error('encrypted');
  e.encrypted = true;
  return e;
}

/**
 * A new PDF of the given pages drawn as pictures by PDF.js (`doc`, already open: also one opened
 * with its password), each at its page size, with handwriting (`strokesOf(n)`: strokes or nothing).
 * For encrypted PDFs, whose pages can't be copied. The text can't be selected in the result.
 */
export async function imagesPdf(doc, pageNums, strokesOf = null, isCancelled = () => false) {
  const lib = await loadPdfLib();
  const out = await lib.PDFDocument.create();
  for (const n of pageNums) {
    if (isCancelled()) return null; // (cancelled: no copy is made)
    const page = await doc.getPage(n);
    const base = page.getViewport({ scale: 1 });
    const jpeg = await pageToPng(doc, n, strokesOf ? strokesOf(n) : null, 'image/jpeg');
    const img = await out.embedJpg(await jpeg.arrayBuffer());
    const p = out.addPage([base.width, base.height]);
    p.drawImage(img, { x: 0, y: 0, width: base.width, height: base.height });
  }
  if (isCancelled()) return null;
  return new Blob([await out.save()], { type: 'application/pdf' });
}

/** One page as a PNG (white background), with its handwriting if given. `doc`: an open PDF.js document. */
export async function pageToPng(doc, n, strokes = null, type = 'image/png') {
  const page = await doc.getPage(n);
  const base = page.getViewport({ scale: 1 });
  const scale = Math.min(6, IMAGE_LONG_SIDE / Math.max(base.width, base.height));
  const vp = page.getViewport({ scale });
  const canvas = document.createElement('canvas');
  canvas.width = Math.max(1, Math.round(vp.width));
  canvas.height = Math.max(1, Math.round(vp.height));
  const ctx = canvas.getContext('2d', { alpha: false });
  ctx.fillStyle = '#fff';
  ctx.fillRect(0, 0, canvas.width, canvas.height);
  try {
    await page.render({ canvasContext: ctx, viewport: vp }).promise;
    if (strokes) drawInk(ctx, strokes, scale);
    return await new Promise((resolve, reject) => canvas.toBlob((b) => (b ? resolve(b) : reject(new Error('PNG'))), type, 0.9));
  } finally {
    canvas.width = canvas.height = 0;
  }
}

// ---------------------------------------------------------------- ZIP (stored: PNGs are already compressed)
let crcTable;
function crc32(bytes) {
  if (!crcTable) {
    crcTable = new Uint32Array(256);
    for (let i = 0; i < 256; i++) {
      let c = i;
      for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
      crcTable[i] = c >>> 0;
    }
  }
  let crc = 0xffffffff;
  for (let i = 0; i < bytes.length; i++) crc = crcTable[(crc ^ bytes[i]) & 0xff] ^ (crc >>> 8);
  return (crc ^ 0xffffffff) >>> 0;
}

/** files: [{name, blob}] → a ZIP blob (UTF-8 names, no compression). */
export async function makeZip(files) {
  const enc = new TextEncoder();
  const now = new Date();
  const dosTime = (now.getHours() << 11) | (now.getMinutes() << 5) | (now.getSeconds() >> 1);
  const dosDate = ((now.getFullYear() - 1980) << 9) | ((now.getMonth() + 1) << 5) | now.getDate();
  const parts = [];
  const central = [];
  let offset = 0;
  for (const f of files) {
    const data = new Uint8Array(await f.blob.arrayBuffer());
    const name = enc.encode(f.name);
    const crc = crc32(data);
    const local = new DataView(new ArrayBuffer(30));
    local.setUint32(0, 0x04034b50, true);
    local.setUint16(4, 20, true);
    local.setUint16(6, 0x0800, true); // UTF-8 file names
    local.setUint16(8, 0, true); // stored
    local.setUint16(10, dosTime, true);
    local.setUint16(12, dosDate, true);
    local.setUint32(14, crc, true);
    local.setUint32(18, data.length, true);
    local.setUint32(22, data.length, true);
    local.setUint16(26, name.length, true);
    local.setUint16(28, 0, true);
    parts.push(local.buffer, name, data);
    const c = new DataView(new ArrayBuffer(46));
    c.setUint32(0, 0x02014b50, true);
    c.setUint16(4, 20, true);
    c.setUint16(6, 20, true);
    c.setUint16(8, 0x0800, true);
    c.setUint16(10, 0, true);
    c.setUint16(12, dosTime, true);
    c.setUint16(14, dosDate, true);
    c.setUint32(16, crc, true);
    c.setUint32(20, data.length, true);
    c.setUint32(24, data.length, true);
    c.setUint16(28, name.length, true);
    c.setUint32(42, offset, true);
    central.push(c.buffer, name);
    offset += 30 + name.length + data.length;
  }
  const centralSize = central.reduce((s, b) => s + (b.byteLength ?? b.length), 0);
  const end = new DataView(new ArrayBuffer(22));
  end.setUint32(0, 0x06054b50, true);
  end.setUint16(8, files.length, true);
  end.setUint16(10, files.length, true);
  end.setUint32(12, centralSize, true);
  end.setUint32(16, offset, true);
  return new Blob([...parts, ...central, end.buffer], { type: 'application/zip' });
}

// ---------------------------------------------------------------- saving
export function base64Of(blob) {
  return new Promise((resolve, reject) => {
    const r = new FileReader();
    r.onload = () => resolve(String(r.result).split(',')[1] || '');
    r.onerror = () => reject(r.error);
    r.readAsDataURL(blob);
  });
}

/**
 * Save a file to the phone's Download folder (Android app; `folder` = optional subfolder) or as a
 * browser download. Returns true when it was saved.
 */
export async function saveFile(blob, name, { folder = '' } = {}) {
  const native = window.GNVNative;
  if (native && native.beginFile) {
    const id = native.beginFile(name, blob.type || 'application/octet-stream', folder);
    if (!id) return false;
    let ok = true;
    try {
      for (let at = 0; at < blob.size && ok; at += CHUNK) {
        ok = native.appendFile(id, await base64Of(blob.slice(at, at + CHUNK)));
      }
    } catch {
      ok = false;
    }
    return native.endFile(id, ok) && ok;
  }
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = name;
  document.body.appendChild(a);
  a.click();
  setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 4000);
  return true;
}

const EXT_TYPES = { pdf: 'application/pdf', png: 'image/png', zip: 'application/zip' };

/**
 * Hand a file to another app: the Android share sheet, or the browser's share sheet (Web Share).
 * Where neither works the file is downloaded instead. Returns 'shared', 'saved', 'cancelled'
 * or false (failed).
 */
export async function shareFile(blob, name) {
  const native = window.GNVNative;
  // (by the name: a file stored without a type, or one a server sent as octet-stream, is still a PDF)
  const ext = /\.(pdf|png|zip)$/i.exec(name);
  const type = ext ? EXT_TYPES[ext[1].toLowerCase()] : blob.type || 'application/octet-stream';
  if (ext && blob.type !== type) blob = new Blob([blob], { type });
  if (native && native.beginShare) {
    const id = native.beginShare(name, type);
    if (!id) return false;
    let ok = true;
    try {
      for (let at = 0; at < blob.size && ok; at += CHUNK) {
        ok = native.appendFile(id, await base64Of(blob.slice(at, at + CHUNK)));
      }
    } catch {
      ok = false;
    }
    return native.endShare(id, ok) && ok ? 'shared' : false;
  }
  if (native) return (await saveFile(blob, name)) ? 'saved' : false; // older app without sharing
  let file = null;
  try {
    file = new File([blob], name, { type });
  } catch { /* very old browser */ }
  if (file && navigator.canShare && navigator.canShare({ files: [file] })) {
    try {
      await navigator.share({ files: [file] });
      return 'shared';
    } catch (e) {
      if (e && e.name === 'AbortError') return 'cancelled';
      // The tap that started it is too long ago (a slow build): it needs another tap (shareAgain).
      if (e && e.name === 'NotAllowedError') { readyFile = file; return 'tap'; }
    }
  }
  return (await saveFile(blob, name)) ? 'saved' : false;
}

let readyFile = null;
/** After shareFile said 'tap': share that file from this new tap. Resolves like shareFile. */
export async function shareAgain() {
  const file = readyFile;
  readyFile = null;
  if (!file) return false;
  try {
    await navigator.share({ files: [file] });
    return 'shared';
  } catch (e) {
    if (e && e.name === 'AbortError') return 'cancelled';
    return (await saveFile(file, file.name)) ? 'saved' : false;
  }
}
