// Book covers: a pixelated cover image from covers/<id>.png when the catalog lists one, otherwise
// an original procedural cover in the colour family of the book's series (no logos, no copied art)
// with a motif for its field, initials and a spine sized by the number of stages.
'use strict';
MA.covers = (() => {
  const { hash, strHash, mix, css } = MA.util;
  // Colour families: base, band, ink. Evokes only the series' general colour.
  const SERIES = {
    gtm: [0xf0c820, 0x2a4a8a, 0x1a1a1a], utm: [0xf2cc28, 0x3a7a4a, 0x1a1a1a], universitext: [0xeec22a, 0x8a2a2a, 0x1a1a1a],
    grundlehren: [0xe8c030, 0x6a4a2a, 0x1a1a1a], springer: [0xf0c828, 0x3a3a3a, 0x1a1a1a], lnm: [0xf4d040, 0x2a6a8a, 0x1a1a1a],
    ams: [0x7a1e2a, 0xd8b060, 0xf4ead8], cup: [0x1c2c5a, 0xc8a050, 0xf0e8d8], princeton: [0xefe2c4, 0xd8742a, 0x2a1a10],
    dover: [0xf4f2ea, 0x2a2a2a, 0x2a2a2a], oup: [0x1a2448, 0xb8c4d8, 0xf0f0f0], academic: [0x1e7a7a, 0xe8d8a0, 0xf4f4ec],
    birkhauser: [0xc89a3a, 0x3a2a1a, 0x1e140a], pearson: [0x3a5a9a, 0xe8e8f0, 0xf8f8f8], wiley: [0x2a6a9a, 0xf0d040, 0xf8f8f8],
    mcgraw: [0xb83a2a, 0xf0e0c0, 0xf8f0e0], korean: [0xc89a7a, 0x6a4a3a, 0x2a1a10],
  };
  const ERA_COVER = { 'ancient': [0xd9a066, 0x1e1a18, 0x1e1a18], 'early-modern': [0xc8b48a, 0x4a3420, 0x2a1a10], 'c19': [0x5e6e78, 0xa0503a, 0xf0e8d8], 'belle-epoque': [0x6e8a50, 0xc8a848, 0xf4ecd0], 'mid-c20': [0xe4e0d4, 0x2c5aa0, 0x1c2430], '': [0x9a8a6a, 0x3a2a1a, 0xf0e8d8] };
  // Field motifs, 13×13 ('x' = ink, 'o' = band colour).
  const M = {
    integral: ['.......xx....', '......x..x...', '......x......', '......x......', '......x......', '......x......', '......x......', '......x......', '......x......', '......x......', '...x..x......', '....xx.......', '.............'],
    wave: ['.............', '.............', '..xx.....xx..', '.x..x...x..x.', 'x....x.x....x', '......x......', '.............', '..oo.....oo..', '.o..o...o..o.', 'o....o.o....o', '......o......', '.............', '.............'],
    matrix: ['xx.........xx', 'x...........x', 'x..o..o..o..x', 'x...........x', 'x..o..o..o..x', 'x...........x', 'x..o..o..o..x', 'x...........x', 'xx.........xx', '.............', '.............', '.............', '.............'],
    cayley: ['......x......', '....xx.xx....', '...x.....x...', '..o.......o..', '.x.........x.', '.x....o....x.', '.x...o.o...x.', '.x.........x.', '..o.......o..', '...x.....x...', '....xx.xx....', '......x......', '.............'],
    square: ['xxx.......xxx', 'x.xooooooox.x', 'xxx.......xxx', '.o.........o.', '.o.........o.', '.o.........o.', '.o.........o.', '.o.........o.', 'xxx.......xxx', 'x.xooooooox.x', 'xxx.......xxx', '.............', '.............'],
    venn: ['...xxx.ooo...', '..x...o...o..', '.x...x.o...o.', '.x...x.o...o.', '.x...x.o...o.', '..x...o...o..', '...xxx.ooo...', '.............', '.............', '.............', '.............', '.............', '.............'],
    torus: ['.............', '...xxxxxxx...', '.xx.......xx.', 'x...........x', 'x...ooooo...x', 'x..o.....o..x', 'x...ooooo...x', 'x...........x', '.xx.......xx.', '...xxxxxxx...', '.............', '.............', '.............'],
    knot: ['....xxxxx....', '...x.....x...', '..x..ooo..x..', '..x.o...o.x..', '...xo...ox...', '....o.x.o....', '...ox...xo...', '..x.o...o.x..', '..x..ooo..x..', '...x.....x...', '....xxxxx....', '.............', '.............'],
    surface: ['x...........x', 'xo.........ox', 'x.o.......o.x', 'x..oo...oo..x', 'x....ooo....x', 'xxxxxxxxxxxxx', 'x....ooo....x', 'x..oo...oo..x', 'x.o.......o.x', 'xo.........ox', 'x...........x', '.............', '.............'],
    curve: ['..........x..', '.........x...', '........x....', '..xxx..x.....', '.x...xx......', 'x.....x......', '.x...xx......', '..xxx..x.....', '........x....', '.........x...', '..........x..', '.............', '.............'],
    primes: ['x.x.x...x.x..', '.............', 'x...x.x...x..', '.............', '..x...x...x..', '.............', 'o.o.o.o.o.o.o', '.............', '....x.....x..', '.............', 'x.....x...x..', '.............', '.............'],
    zeta: ['xxxxxxxxx....', '.......x.....', '......x......', '.....x.......', '....x........', '...x.........', '..x..........', '.xxxxxxxxx...', '.........x...', '........x....', '.......x.....', '.............', '.............'],
    die: ['xxxxxxxxxxx..', 'x.........x..', 'x.o.....o.x..', 'x.........x..', 'x....o....x..', 'x.........x..', 'x.o.....o.x..', 'x.........x..', 'xxxxxxxxxxx..', '.............', '.............', '.............', '.............'],
    star: ['......x......', '......x......', '..x...x...x..', '...x..x..x...', '....x.x.x....', '.....ooo.....', 'xxxxxo.oxxxxx', '.....ooo.....', '....x.x.x....', '...x..x..x...', '..x...x...x..', '......x......', '......x......'],
    lattice: ['x...x...x...x', '.o...o...o...', '..x...x...x..', '...o...o...o.', 'x...x...x...x', '.o...o...o...', '..x...x...x..', '...o...o...o.', 'x...x...x...x', '.............', '.............', '.............', '.............'],
  };
  const MOTIF = {
    'basic-analysis': 'integral', measure: 'integral', functional: 'integral', fourier: 'wave', pde: 'wave', probability: 'die',
    complex: 'curve', scv: 'curve', 'riemann-surfaces': 'surface', 'linear-algebra': 'matrix', 'general-algebra': 'square', rings: 'lattice',
    fields: 'star', commutative: 'lattice', homological: 'square', 'k-theory': 'square', 'group-theory': 'cayley', 'finite-groups': 'cayley',
    category: 'square', 'set-theory': 'venn', 'point-set': 'venn', 'alg-top': 'torus', 'diff-top': 'knot', 'diff-geom': 'surface', 'alg-geom': 'curve',
    'rep-finite': 'star', 'rep-general': 'star', 'rep-compact': 'star', 'alg-groups': 'lattice', 'elem-nt': 'primes', 'alg-nt': 'primes', modular: 'zeta',
  };
  // 3×5 capitals for initials.
  const F = 'A:.x.x.xxxxx.xx.x|B:xx.x.xxx.x.xxx.|C:.xxx..x..x...xx|D:xx.x.xx.xx.xxx.|E:xxxx..xx.x..xxx|F:xxxx..xx.x..x..|G:.xxx..x.xx.x.xx|H:x.xx.xxxxx.xx.x|I:xxx.x..x..x.xxx|J:..x..x..xx.x.x.|K:x.xx.xxx.x.xx.x|L:x..x..x..x..xxx|M:x.xxxxxxxx.xx.x|N:xx.x.xx.xx.xx.x|O:.x.x.xx.xx.x.x.|P:xx.x.xxx.x..x..|Q:.x.x.xx.xxxx.xx|R:xx.x.xxx.x.xx.x|S:.xxx...x...xxx.|T:xxx.x..x..x..x.|U:x.xx.xx.xx.x.x.|V:x.xx.xx.x.x..x.|W:x.xx.xxxxxxxx.x|X:x.xx.x.x.x.xx.x|Y:x.xx.x.x..x..x.|Z:xxx..x.x.x..xxx';
  const FONT = Object.fromEntries(F.split('|').map(e => [e[0], e.slice(2)]));

  const cache = new Map(), mini = new Map(), images = new Map();
  let catalog = null, onReady = null;
  function init(cat, ready) { catalog = cat; onReady = ready }
  function initials(b) {
    const words = (b.title || '').replace(/[^A-Za-z ]/g, ' ').split(/\s+/).filter(w => w.length > 2 && !/^(the|and|for|with|from|into|an)$/i.test(w));
    let s = words.slice(0, 3).map(w => w[0].toUpperCase()).join('');
    if (!s) s = (b.author || '').replace(/[^A-Za-z]/g, '').slice(0, 2).toUpperCase() || 'MA';
    return s;
  }
  function draw(b) {
    const W = 32, H = 44, c = document.createElement('canvas'); c.width = W; c.height = H;
    const g = c.getContext('2d'), h = strHash(b.id), series = b.cover && b.cover.series;
    let [base, band, ink] = SERIES[series] || ERA_COVER[(catalog && catalog.eraOf(b.primary)?.key) || ''];
    // Vary within the family so neighbours differ.
    base = mix(base, (h & 1) ? 0xffffff : 0x000000, ((h >>> 1) % 4) * 0.04);
    band = mix(band, (h & 32) ? 0xffffff : 0x000000, ((h >>> 6) % 3) * 0.08);
    const px = (x, y, col) => { g.fillStyle = css(col); g.fillRect(x, y, 1, 1) }, rect = (x, y, w, hh, col) => { g.fillStyle = css(col); g.fillRect(x, y, w, hh) };
    const spine = 2 + Math.min(3, Math.floor((b.stages?.length || 0) / 7));
    rect(0, 0, W, H, 0x1a140e);
    rect(1, 1, W - 2, H - 2, base);
    rect(1, 1, spine, H - 2, mix(base, 0x000000, 0.35));
    rect(1 + spine, 1, 1, H - 2, mix(base, 0xffffff, 0.35));
    const layout = (h >>> 9) % 3;
    if (series === 'dover') { g.strokeStyle = css(band); g.lineWidth = 1; g.strokeRect(spine + 4.5, 5.5, W - spine - 9, 26) }
    else if (layout === 0) rect(spine + 2, 4, W - spine - 3, 5, band);
    else if (layout === 1) { rect(spine + 2, 30, W - spine - 3, 4, band); rect(spine + 2, 4, W - spine - 3, 1, band) }
    else rect(W - 6, 1, 3, H - 2, band);
    const motif = M[MOTIF[b.primary] || 'star'], mx = spine + Math.floor((W - spine - 13) / 2) + 1, my = layout === 1 ? 12 : 13;
    motif.forEach((row, j) => { for (let i = 0; i < row.length; i++) if (row[i] !== '.') px(mx + i, my + j, row[i] === 'x' ? ink : mix(band, ink, 0.2)) });
    let tx = spine + 4; const ty = 36;
    for (const ch of initials(b).slice(0, 4)) { const glyph = FONT[ch]; if (glyph) for (let k = 0; k < 15; k++) if (glyph[k] === 'x') px(tx + k % 3, ty + Math.floor(k / 3), ink); tx += 4 }
    px(W - 3, 2, mix(base, 0xffffff, 0.6)); px(W - 3, 3, mix(base, 0xffffff, 0.4));
    return c;
  }
  // Full cover (canvas, 32×44 procedural or 48×64 image) and the map mini (16×22 or 24×32).
  function cover(b) {
    if (cache.has(b.id)) return cache.get(b.id);
    const c = draw(b); cache.set(b.id, c);
    if (b.cover && b.cover.image && !images.has(b.id)) {
      const img = new Image(); images.set(b.id, null);
      img.onload = () => {
        const k = document.createElement('canvas'); k.width = img.width; k.height = img.height; k.getContext('2d').drawImage(img, 0, 0);
        cache.set(b.id, k); mini.delete(b.id); images.set(b.id, img); onReady && onReady(b.id);
      };
      img.src = b.cover.image;
    }
    return c;
  }
  function miniOf(id) {
    if (mini.has(id)) return mini.get(id);
    const b = catalog.byId.get(id); if (!b) return null;
    const full = cover(b), w = Math.round(full.width / 2), h = Math.round(full.height / 2), c = document.createElement('canvas');
    c.width = w; c.height = h; const g = c.getContext('2d'); g.imageSmoothingEnabled = false; g.drawImage(full, 0, 0, w, h);
    mini.set(id, c); return c;
  }
  // DOM element: an <img> at an integer scale with status overlays. Sizes: 'list' (real 1×,
  // procedural 1×) or 'big' (real 2×, procedural 3×), so both kinds stay crisp and similar in size.
  function element(b, size = 'list', status = null) {
    const wrap = document.createElement('span'); wrap.className = 'cover ' + size + (status ? ' ' + status : '');
    const img = document.createElement('img'), big = size === 'big';
    img.alt = ''; img.decoding = 'async';
    const procedural = () => { img.src = cover(b).toDataURL(); img.width = 32 * (big ? 3 : 1); img.height = 44 * (big ? 3 : 1) };
    if (b.cover && b.cover.image) { img.src = b.cover.image; img.width = 48 * (big ? 2 : 1); img.height = 64 * (big ? 2 : 1); img.onerror = () => { img.onerror = null; procedural() } }
    else procedural();
    wrap.append(img); return wrap;
  }
  return { init, cover, mini: miniOf, element, initials, SERIES, MOTIF };
})();
