// Memorize mode (암기 모드): the ink of one colour is covered, like a red sheet laid over the page,
// and a tap shows what is under one cover. Found on the phone from the page as drawn; nothing is
// stored or sent anywhere.

const WIDTH = 480; // px across the page when looking for ink
export const INK_WIDTH = WIDTH; // the width the viewer draws a page at for this
const CELL = 4; // px per grid cell
const MAX_COVERS = 400;

/** Hue ranges (degrees) of the pens that can be covered. */
export const MEMO_COLORS = {
  red: (h) => h < 18 || h > 335,
  blue: (h) => h >= 195 && h <= 255,
  green: (h) => h >= 85 && h <= 170,
};

function isInk(r, g, b, hueOk) {
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  if (max < 60) return false; // too dark to tell its colour
  const d = max - min;
  if (d / max < 0.35) return false; // greys and pale paper lines
  let h;
  if (max === r) h = ((g - b) / d) * 60;
  else if (max === g) h = ((b - r) / d) * 60 + 120;
  else h = ((r - g) / d) * 60 + 240;
  if (h < 0) h += 360;
  return hueOk(h);
}

/**
 * Where the page has ink of `color`: [{x, y, w, h}] as fractions of the page. Letters close
 * together are joined into one cover (a word or a short line); thin long lines (a template's
 * margin or rules) are left alone.
 */
export function findInk(source, color) {
  const hueOk = MEMO_COLORS[color];
  if (!hueOk || !source.width || !source.height) return [];
  // 480 px across, and never more pixels than a 480 × 960 page (a very tall page is shrunk too).
  const scale = Math.min(1, WIDTH / source.width, Math.sqrt((WIDTH * WIDTH * 2) / (source.width * source.height)));
  const w = Math.max(1, Math.round(source.width * scale));
  const h = Math.max(1, Math.round(source.height * scale));
  const c = document.createElement('canvas');
  c.width = w;
  c.height = h;
  let px;
  try {
    const ctx = c.getContext('2d', { willReadFrequently: true });
    ctx.drawImage(source, 0, 0, w, h);
    px = ctx.getImageData(0, 0, w, h).data;
  } finally {
    c.width = c.height = 0;
  }
  const gw = Math.ceil(w / CELL);
  const gh = Math.ceil(h / CELL);
  const count = new Uint8Array(gw * gh);
  for (let y = 0; y < h; y++) {
    const row = ((y / CELL) | 0) * gw;
    for (let x = 0; x < w; x++) {
      const i = (y * w + x) * 4;
      if (isInk(px[i], px[i + 1], px[i + 2], hueOk)) count[row + ((x / CELL) | 0)]++;
    }
  }
  const ink = new Uint8Array(gw * gh);
  for (let k = 0; k < ink.length; k++) ink[k] = count[k] >= 2 ? 1 : 0;
  // The faint edges of a stroke (one coloured pixel in a cell) count when they touch real ink:
  // the tops and bottoms of letters are covered too.
  const edge = [];
  for (let k = 0; k < ink.length; k++) {
    if (ink[k] || !count[k]) continue;
    const x = k % gw;
    if ((x > 0 && ink[k - 1]) || (x < gw - 1 && ink[k + 1]) || (k >= gw && ink[k - gw]) || (k + gw < ink.length && ink[k + gw])) edge.push(k);
  }
  for (const k of edge) ink[k] = 1;
  // Long thin lines (a template's margin or rules) go before letters are joined, or writing next
  // to the margin would join it into one cover as tall as the page.
  // A line runs across much of the page (a third of its height, or 40% of its width) and is at
  // most 2 cells thick; writing is broken into letters and words long before that.
  const LINE_DOWN = Math.max(20, Math.round(gh / 3));
  const LINE_ACROSS = Math.max(20, Math.round(gw * 0.4));
  const thinAcross = (x, y) => { let k = 0; for (let d = -2; d <= 2; d++) if (x + d >= 0 && x + d < gw && ink[y * gw + x + d]) k++; return k <= 2; };
  const thinDown = (x, y) => { let k = 0; for (let d = -2; d <= 2; d++) if (y + d >= 0 && y + d < gh && ink[(y + d) * gw + x]) k++; return k <= 2; };
  const clear = [];
  for (let x = 0; x < gw; x++) {
    for (let y = 0; y < gh;) {
      if (!ink[y * gw + x]) { y++; continue; }
      let e = y;
      while (e < gh && ink[e * gw + x]) e++;
      if (e - y >= LINE_DOWN) for (let k = y; k < e; k++) if (thinAcross(x, k)) clear.push(k * gw + x);
      y = e;
    }
  }
  for (let y = 0; y < gh; y++) {
    for (let x = 0; x < gw;) {
      if (!ink[y * gw + x]) { x++; continue; }
      let e = x;
      while (e < gw && ink[y * gw + e]) e++;
      if (e - x >= LINE_ACROSS) for (let k = x; k < e; k++) if (thinDown(k, y)) clear.push(y * gw + k);
      x = e;
    }
  }
  for (const k of clear) ink[k] = 0;
  // Join letters of a word: grow each ink cell 2 cells sideways (not up or down: the lines of a
  // list stay separate covers).
  const grown = new Uint8Array(gw * gh);
  for (let y = 0; y < gh; y++) {
    for (let x = 0; x < gw; x++) {
      if (!ink[y * gw + x]) continue;
      for (let dx = -2; dx <= 2; dx++) {
        const xx = x + dx;
        if (xx >= 0 && xx < gw) grown[y * gw + xx] = 1;
      }
    }
  }
  // Connected areas → boxes around the ink inside them.
  const seen = new Uint8Array(gw * gh);
  const boxes = [];
  const stack = [];
  for (let start = 0; start < grown.length && boxes.length < MAX_COVERS; start++) {
    if (!grown[start] || seen[start]) continue;
    let x0 = gw;
    let y0 = gh;
    let x1 = -1;
    let y1 = -1;
    let cells = 0;
    seen[start] = 1;
    stack.push(start);
    while (stack.length) {
      const k = stack.pop();
      const x = k % gw;
      const y = (k / gw) | 0;
      if (ink[k]) {
        cells++;
        if (x < x0) x0 = x;
        if (x > x1) x1 = x;
        if (y < y0) y0 = y;
        if (y > y1) y1 = y;
      }
      if (x > 0 && grown[k - 1] && !seen[k - 1]) { seen[k - 1] = 1; stack.push(k - 1); }
      if (x < gw - 1 && grown[k + 1] && !seen[k + 1]) { seen[k + 1] = 1; stack.push(k + 1); }
      if (y > 0 && grown[k - gw] && !seen[k - gw]) { seen[k - gw] = 1; stack.push(k - gw); }
      if (y < gh - 1 && grown[k + gw] && !seen[k + gw]) { seen[k + gw] = 1; stack.push(k + gw); }
    }
    if (cells < 3) continue; // a speck
    const bw = x1 - x0 + 1;
    const bh = y1 - y0 + 1;
    if ((bw <= 1 && bh > 20) || (bh <= 1 && bw > 20)) continue; // a ruled or margin line
    if (bw * bh > gw * gh * 0.4) continue; // most of the page: a coloured background, not writing
    boxes.push({ // a little margin all round, so no edge of a letter peeks out
      x: Math.max(0, (x0 - 0.75) / gw),
      y: Math.max(0, (y0 - 1) / gh),
      w: Math.min(1, (bw + 1.5) / gw),
      h: Math.min(1, (bh + 2) / gh),
    });
  }
  return boxes;
}
