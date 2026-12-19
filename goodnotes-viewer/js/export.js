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
  // (its whole content) would ride along unseen. Such entries are left out.
  const pages = src.getPages();
  const looked = new Set(); // (shared resources looked through once)
  const done = new Set(); // (forms whose resources were cut already)
  for (const n of new Set(pageNums)) keepToPage(lib, src.context, pages[n - 1], looked, done);
  const out = await PDFDocument.create();
  const copied = await out.copyPages(src, pageNums.map((n) => n - 1));
  copied.forEach((p, k) => {
    out.addPage(p);
    const ink = inkOf && inkOf(pageNums[k]);
    if (ink && ink.strokes.length) inkIntoPdfPage(lib, p, ink.strokes, ink.vt);
  });
  const bytes = await out.save();
  return new Blob([bytes], { type: 'application/pdf' });
}

/**
 * Take off a page whatever leads (through references) to a page or the page tree: copied along,
 * that page would ride in the new file unseen (another page's content, or this one twice). And
 * keep of its resources (pictures, drawings, fonts…) only those it uses: a dictionary shared by
 * every page would bring the other pages' pictures along. What can't be cut so throws `tangled`.
 */
function keepToPage(lib, ctx, page, looked, done) {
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
  const pruned = keepUsed(lib, ctx, streams, res, done);
  if (pruned) node.set(RES, pruned); else node.delete(RES);
  for (const a of kept) {
    const ap = ctx.lookup(a) instanceof PDFDict ? ctx.lookup(a).lookup(PDFName.of('AP')) : null;
    if (!(ap instanceof PDFDict)) continue;
    for (const [, v] of ap.entries()) {
      const look = ctx.lookup(v);
      const looks = look instanceof PDFDict ? look.entries().map(([, x]) => ctx.lookup(x)) : [look];
      for (const f of looks) keepUsedInForm(lib, ctx, f, done);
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

/** The names a content stream (or several) mentions, e.g. /Im3 for a picture it draws. */
function namesIn(lib, streams) {
  const { PDFRawStream, decodePDFRawStream } = lib;
  const out = new Set();
  for (const st of streams) {
    if (!st) continue;
    let bytes;
    try {
      if (st instanceof PDFRawStream) bytes = decodePDFRawStream(st).decode();
      else if (st.getContents) bytes = st.getContents();
    } catch {
      bytes = null;
    }
    if (!bytes) throw tangled(); // (can't be read here: which resources it uses isn't known)
    let text = '';
    for (let i = 0; i < bytes.length; i += 0x8000) text += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
    for (const m of text.matchAll(/\/([^\s/<>[\]()%{}]+)/g)) {
      out.add(m[1].replace(/#([0-9a-fA-F]{2})/g, (_, h) => String.fromCharCode(parseInt(h, 16))));
    }
  }
  return out;
}

/**
 * A copy of `res` with only the entries `streams` use (also through pictures-in-pictures and
 * Type 3 fonts drawing with these same resources). Forms, patterns and fonts with resources of
 * their own get theirs cut the same way.
 */
function keepUsed(lib, ctx, streams, res, done) {
  const { PDFDict, PDFName, PDFStream } = lib;
  if (!(res instanceof PDFDict)) return null;
  const names = namesIn(lib, streams);
  const RES = PDFName.of('Resources');
  const sub = (cat) => { const d = res.lookup(PDFName.of(cat)); return d instanceof PDFDict ? d : null; };
  const nameOf = (key) => (key.decodeText ? key.decodeText() : String(key).replace(/^\//, ''));
  // Pictures and Type 3 fonts without resources of their own draw with these: what they use counts.
  const seen = new Set();
  for (let grew = true; grew;) {
    grew = false;
    for (const cat of ['XObject', 'Font', 'Pattern']) {
      const d = sub(cat);
      if (!d) continue;
      for (const [key, ref] of d.entries()) {
        if (!names.has(nameOf(key)) || seen.has(ref)) continue;
        seen.add(ref);
        const o = ctx.lookup(ref);
        const dict = o instanceof PDFStream ? o.dict : o;
        if (!(dict instanceof PDFDict) || dict.get(RES)) continue;
        let inner = [];
        if (o instanceof PDFStream) inner = [o];
        const procs = dict.lookup(PDFName.of('CharProcs'));
        if (procs instanceof PDFDict) inner = procs.entries().map(([, v]) => ctx.lookup(v));
        if (!inner.length) continue;
        const before = names.size;
        for (const n of namesIn(lib, inner)) names.add(n);
        if (names.size !== before) grew = true;
      }
    }
  }
  const out = new Map();
  for (const [key, value] of res.entries()) {
    const d = ctx.lookup(value);
    if (!(d instanceof PDFDict)) { out.set(key, value); continue; } // (ProcSet and the like)
    const keep = new Map();
    for (const [k, v] of d.entries()) {
      if (!names.has(nameOf(k))) continue;
      keep.set(k, v);
      const o = ctx.lookup(v);
      const dict = o instanceof PDFStream ? o.dict : o;
      if (dict instanceof PDFDict && dict.get(RES)) keepUsedInForm(lib, ctx, o, done);
    }
    out.set(key, ctx.obj(Object.fromEntries([...keep].map(([k, v]) => [nameOf(k), v]))));
  }
  return ctx.obj(Object.fromEntries([...out].map(([k, v]) => [nameOf(k), v])));
}

/** A form, pattern or Type 3 font with resources of its own: those cut to what it uses (once). */
function keepUsedInForm(lib, ctx, o, done) {
  const { PDFDict, PDFName, PDFStream } = lib;
  if (!o || done.has(o)) return;
  done.add(o);
  const dict = o instanceof PDFStream ? o.dict : o;
  if (!(dict instanceof PDFDict)) return;
  const RES = PDFName.of('Resources');
  const res = dict.lookup(RES);
  if (!(res instanceof PDFDict)) return;
  let streams = o instanceof PDFStream ? [o] : [];
  const procs = dict.lookup(PDFName.of('CharProcs'));
  if (procs instanceof PDFDict) streams = procs.entries().map(([, v]) => ctx.lookup(v));
  const pruned = keepUsed(lib, ctx, streams, res, done);
  if (pruned) dict.set(RES, pruned);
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
