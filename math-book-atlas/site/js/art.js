// Pixel art: palettes, sprites and the painter that turns the world into a bitmap. All art is
// procedural or hand-authored here; nothing is copied from elsewhere.
'use strict';
MA.art = (() => {
  const { hash, mix } = MA.util;
  const T = MA.world.T;

  // Old-map palettes: aged paper and sepia ink by day, candle-lit paper and pale ink by night.
  // Colour appears only as faded hand-tinting and red rubrication.
  const DAY = {
    paper: 0xedddb2, paperSea: 0xd3b985, light: 0xf4e6c0, grainDark: 0xcfb27c, grainLight: 0xf1e0b6, stain: 0xc49c62, burn: 0x7a4a22, desk: 0x2a1d12,
    ink: 0x3b2412, inkSoft: 0x6e4a2a, inkFaint: 0xa8875a, red: 0xa8321e, redSoft: 0xc8644a, gold: 0xc89a3a, lake: 0x6a7a80, green: 0x5f7f3a, tree: 0xc9c58e,
  };
  const NIGHT = {
    paper: 0x5e442a, paperSea: 0x4a331e, light: 0x6c4e32, grainDark: 0x4a3420, grainLight: 0x684a2e, stain: 0x3e2a18, burn: 0x1a1008, desk: 0x120b06,
    ink: 0xf0dcb0, inkSoft: 0xc8a878, inkFaint: 0x8a6e4a, red: 0xe0644a, redSoft: 0xb85a40, gold: 0xe8c060, lake: 0x9aa8a8, green: 0xa8c080, tree: 0x6a6038,
  };
  // Era identity: border tint for the hand-coloured province edges and the settlement roof accent.
  const ERAS = {
    '': { tint: 0x7f9a5a, a: 0x8a5a3a }, 'ancient': { tint: 0xc8902a, a: 0xb06a2a }, 'early-modern': { tint: 0xb85a4a, a: 0x9a3a2a },
    'c19': { tint: 0x6a7f8e, a: 0x5a6a78 }, 'belle-epoque': { tint: 0x6f8f4a, a: 0x5a7a40 }, 'mid-c20': { tint: 0x8a6f9a, a: 0x6a5a8a },
  };
  const night = c => mix(c, 0xf0dcb0, 0.35);

  // ---- sprites (k outline, m wall, s shade, a roof/accent, w window, d door, R banner, G gold) ----
  const BUILDINGS = {
    'ancient': ['......kkkk......', '....kkaaaakk....', '..kkaaaaaaaakk..', 'kkaaaaaaaaaaaakk', 'kkkkkkkkkkkkkkkk', '.kmmmmmmmmmmmmk.', '.kms.ms.ms.ms.k.', '.kms.ms.ms.ms.k.', '.kms.ms.ms.ms.k.', '.kms.ms.ms.ms.k.', '.kms.ms.ms.ms.k.', 'kkkkkkkkkkkkkkkk', 'kmmmmmmmmmmmmmmk', 'kkkkkkkkkkkkkkkk'],
    'early-modern': ['......kkkk......', '....kkaaaakk....', '...kaaaaaaaak..k', '..kaaaaaaaaaakk.', '..kaaaaaaaaaak..', '.kkkkkkkkkkkkkk.', '.kmmmmmmmmmmmmk.', '.kmwwmmwwmmwwmk.', '.kmwwmmwwmmwwmk.', '.kmmmmmmmmmmmmk.', '.kmmmmmkkmmmmmk.', '.kmmmmkddkmmmmk.', '.kmmmmkddkmmmmk.', 'kkkkkkkkkkkkkkkk'],
    'c19': ['.......kk.......', '......kaak......', '.....kaaaak.....', '.....kmwwmk.....', '.....kmwwmk.....', 'kkkkkkmmmmkkkkkk', 'kaaaaakmmkaaaaak', 'kmmmmmmmmmmmmmmk', 'kmwmwmmmmmmwmwmk', 'kmwmwmmmmmmwmwmk', 'kmmmmmmkkmmmmmmk', 'kmwmwmkddkmwmwmk', 'kmmmmmkddkmmmmmk', 'kkkkkkkkkkkkkkkk'],
    'belle-epoque': ['......kaak......', '.....kaaaak.....', '....kaaaaaak....', '..kkkkkkkkkkkk..', '..kmmmmmmmmmmk..', 'kkkkkkkkkkkkkkkk', 'kmmwwmmwwmmwwmmk', 'kmmwwmmwwmmwwmmk', 'kmmmmmmmmmmmmmmk', 'kamamamamamamamk', 'kmmmmmkddkmmmmmk', 'kmmmmmkddkmmmmmk', 'kssssskddksssssk', 'kkkkkkkkkkkkkkkk'],
    'mid-c20': ['kkkkkkkkkk......', 'kmmmmmmmmk......', 'kwawawawak......', 'kmmmmmmmmkkkkkkk', 'kwawawawakmmmmmk', 'kmmmmmmmmkwawawk', 'kwawawawakmmmmmk', 'kmmmmmmmmkwawawk', 'kwawawawakmmmmmk', 'kmmmmmmmmkwawawk', 'kmmmkkmmmkmmmmmk', 'kmmmkdkmmkmmmmmk', 'kmmmkdkmmkmmmmmk', 'kkkkkkkkkkkkkkkk'],
    '': ['................', '................', 'k.k.k......k.k.k', 'kkkkk......kkkkk', 'kmmmkk.k.k.kmmmk', 'kmwmkkkkkkkkmwmk', 'kmmmkmmmmmmkmmmk', 'kmmmkmmaammkmmmk', 'kmwmkmmaammkmwmk', 'kmmmkmmmmmmkmmmk', 'kmmmkmmkkmmkmmmk', 'kmmmkmkddkmkmmmk', 'kmmmkmkddkmkmmmk', 'kkkkkkkkkkkkkkkk'],
  };
  const HUT = ['...kkk...', '..kaaak..', '.kaaaaak.', 'kaaaaaaak', '.kmmmmmk.', '.kmwmdmk.', '.kmmmdmk.', '.kkkkkkk.'];
  const TOWER = ['k.k.k.', 'kkkkkk', 'kmmmmk', 'kmwwmk', 'kmmmmk', 'kmmmmk', 'kmwwmk', 'kmmmmk', 'kmmmmk', 'kmmmmk', 'kmmmmk', 'kmmmmk', 'kmmmmk', 'kkkkkk'];
  const RUIN = ['k...........', 'kk......k...', 'ks.....kk...', 'ks..k..kss..', 'kss.ks.ksk.k', 'kkkkkkkkkkkk'];
  const FLAG = ['kRRRRR.', 'kRRGRRR', 'kRRRRR.', 'k......', 'k......', 'k......', 'k......', 'k......', 'k......', 'kk.....'];
  const PADLOCK = ['...kkkkk...', '..k.....k..', '.k.......k.', '.k.......k.', 'kkkkkkkkkkk', 'kGGGGGGGGGk', 'kGGGGkGGGGk', 'kGGGkkkGGGk', 'kGGGGkGGGGk', 'kGGGGkGGGGk', 'kGGGGGGGGGk', 'kkkkkkkkkkk'];
  const SIGNPOST = ['kkkkkkk', 'klllllk', 'kkkkkkk', '...k...', '...k...', '...k...', '..kkk..'];
  const SHIP = ['.......k........', '.......kww......', '.......kwww.....', '.......kwwww....', '.......kwwwww...', '.......kwwwwww..', '.......k........', 'kkkkkkkkkkkkkkkk', '.kmmmmmmmmmmmmk.', '..kmmmmmmmmmmk..', '...kkkkkkkkkk...'];
  const SERPENT = ['..kkk...............', '.kmmmk.......kkk....', 'kmwmmmk.....kmmmk...', 'kmmmmmmk...kmmmmmk..', '.kkk.kmmk.kmmk.kmmk.', '......kmmkmmk...kmmk', '.......kmmmk.....kk.'];
  const GLYPH = { // 5×7 capitals for the cartouche
    M: ['k...k', 'kk.kk', 'k.k.k', 'k.k.k', 'k...k', 'k...k', 'k...k'], A: ['.kkk.', 'k...k', 'k...k', 'kkkkk', 'k...k', 'k...k', 'k...k'],
    T: ['kkkkk', '..k..', '..k..', '..k..', '..k..', '..k..', '..k..'], H: ['k...k', 'k...k', 'k...k', 'kkkkk', 'k...k', 'k...k', 'k...k'],
    L: ['k....', 'k....', 'k....', 'k....', 'k....', 'k....', 'kkkkk'], S: ['.kkkk', 'k....', 'k....', '.kkk.', '....k', '....k', 'kkkk.'],
    N: ['k...k', 'kk..k', 'k.k.k', 'k..kk', 'k...k', 'k...k', 'k...k'], E: ['kkkkk', 'k....', 'k....', 'kkkk.', 'k....', 'k....', 'kkkkk'], W: ['k...k', 'k...k', 'k...k', 'k.k.k', 'k.k.k', 'kk.kk', 'k...k'],
  };

  // ---- canvas over a Uint32 buffer (0xRRGGBB) ----
  function surface(w, h) {
    const px = new Uint32Array(w * h);
    const s = {
      w, h, px,
      set(x, y, c) { x |= 0; y |= 0; if (x >= 0 && y >= 0 && x < w && y < h) px[y * w + x] = c },
      get(x, y) { return x >= 0 && y >= 0 && x < w && y < h ? px[y * w + x] : 0 },
      rect(x, y, rw, rh, c) { for (let yy = Math.max(0, y); yy < Math.min(h, y + rh); yy++) for (let xx = Math.max(0, x); xx < Math.min(w, x + rw); xx++) px[yy * w + xx] = c },
      outline(x, y, rw, rh, c) { s.rect(x, y, rw, 1, c); s.rect(x, y + rh - 1, rw, 1, c); s.rect(x, y, 1, rh, c); s.rect(x + rw - 1, y, 1, rh, c) },
      sprite(rows, x, y, colors, opt = {}) {
        const sc = opt.scale || 1;
        rows.forEach((row, j) => { for (let i = 0; i < row.length; i++) { let c = colors[row[i]]; if (c === undefined) continue; if (opt.fade !== undefined && row[i] !== 'k') c = mix(c, opt.fade, 0.55); s.rect(x + i * sc, y + j * sc, sc, sc, c) } });
      },
      line(x0, y0, x1, y1, fn) { // Bresenham; fn(x, y, step)
        let dx = Math.abs(x1 - x0), dy = -Math.abs(y1 - y0), sx = x0 < x1 ? 1 : -1, sy = y0 < y1 ? 1 : -1, err = dx + dy, k = 0;
        for (;;) { fn(x0, y0, k++); if (x0 === x1 && y0 === y1) break; const e2 = 2 * err; if (e2 >= dy) { err += dy; x0 += sx } if (e2 <= dx) { err += dx; y0 += sy } }
      },
    };
    return s;
  }

  Object.assign(GLYPH, {
    G: ['.kkkk', 'k....', 'k....', 'k.kkk', 'k...k', 'k...k', '.kkk.'], U: ['k...k', 'k...k', 'k...k', 'k...k', 'k...k', 'k...k', '.kkk.'],
  });
  const FLEUR = ['....k....', '...kkk...', '...kkk...', '.k.kkk.k.', 'kk.kkk.kk', 'kkkkkkkkk', '.kkkkkkk.', '...kkk...', '..kkkkk..', '...k.k...'];
  const DRAGON = ['.......kk.........', '......kmmk........', '.kk..kmwmmk.......', 'kmmkkmmmmmmk....k.', '.kmmmmkkmmmmk..kmk', '..kkk...kmmmmkkmk.', '.........kmmmmmk..', '..........kkkkk...'];

  // ---- paper ----
  // Paper colour at a point: grain, foxing and water stains, fold creases and a burnt edge.
  function paperMaker(W, H, P) {
    const stains = MA.util.field(W, H, 90, 501, 3), fox = MA.util.field(W, H, 13, 502, 1);
    return (x, y, base) => {
      let c = base;
      const st = stains(x, y); if (st > 0.66) c = mix(c, P.stain, Math.min(0.45, (st - 0.66) * 3.2));
      const f = fox(x, y); if (f > 0.83) c = mix(c, P.stain, 0.35);
      const h = hash(x, y, 7), g = (h >>> 8) & 15;
      if (g === 0) c = mix(c, P.grainDark, 0.4); else if (g === 1) c = mix(c, P.grainLight, 0.45); else if (h % 211 === 0) c = mix(c, P.stain, 0.6);
      if (x === (W >> 1) || y === (H >> 1)) c = mix(c, P.grainDark, 0.35); else if (x === (W >> 1) + 1 || y === (H >> 1) + 1) c = mix(c, P.grainLight, 0.35);
      return c;
    };
  }
  // Integer chamfer distance (3-4 weights, so divide by 3) from source pixels.
  function chamfer3(W, H, src) {
    const d = new Uint16Array(W * H).fill(60000);
    for (let i = 0; i < W * H; i++) if (src(i)) d[i] = 0;
    for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
      const i = y * W + x; let v = d[i]; if (!v) continue;
      if (x > 0) v = Math.min(v, d[i - 1] + 3);
      if (y > 0) { v = Math.min(v, d[i - W] + 3); if (x > 0) v = Math.min(v, d[i - W - 1] + 4); if (x < W - 1) v = Math.min(v, d[i - W + 1] + 4) }
      d[i] = v;
    }
    for (let y = H - 1; y >= 0; y--) for (let x = W - 1; x >= 0; x--) {
      const i = y * W + x; let v = d[i]; if (!v) continue;
      if (x < W - 1) v = Math.min(v, d[i + 1] + 3);
      if (y < H - 1) { v = Math.min(v, d[i + W] + 3); if (x < W - 1) v = Math.min(v, d[i + W + 1] + 4); if (x > 0) v = Math.min(v, d[i + W - 1] + 4) }
      d[i] = v;
    }
    return d;
  }
  // The open-sea point nearest a target (for compass roses).
  function openSea(world, tx, ty, depth = 60) {
    let best = null, bd = 1e9;
    for (let y = 30; y < world.H - 30; y += 8) for (let x = 30; x < world.W - 30; x += 8) {
      if (world.coast[y * world.W + x] > -depth) continue;
      const d = (x - tx) ** 2 + (y - ty) ** 2; if (d < bd) { bd = d; best = [x, y] }
    }
    return best || [tx, ty];
  }

  // ---- pictograms ----
  // Molehill mountain: ink outline, paper on the lit side, hatching on the shaded side.
  function mountain(s, x, y, big, P) {
    const h = big ? 10 : 6;
    for (let r = 0; r < h; r++) for (let dx = -r; dx <= r; dx++) {
      const yy = y - h + r + 1;
      s.set(x + dx, yy, dx > 0 && (dx + r) % 2 === 0 ? P.inkSoft : dx > 0 ? mix(P.paper, P.inkFaint, 0.35) : P.light);
    }
    for (let r = 0; r < h; r++) { s.set(x - r - 1, y - h + r + 1, P.ink); s.set(x + r, y - h + r + 1, P.ink) }
    s.set(x, y - h, P.ink); s.set(x - 1, y - h + 1, P.ink);
    if (big) { s.set(x - h, y + 1, P.inkSoft); s.set(x + h, y + 1, P.inkSoft) }
  }
  function hill(s, x, y, P) { s.sprite(['..kkk..', '.k...k.', 'k....hk'], x - 3, y - 2, { k: P.inkSoft, h: P.inkFaint }) }
  function tree(s, x, y, kind, P) {
    if (kind === 0) s.sprite(['..k..', '.ktk.', '.ktk.', 'ktttk', 'kkkkk', '..b..'], x - 2, y - 5, { k: P.inkSoft, t: P.tree, b: P.ink });
    else s.sprite(['.kkk.', 'kttsk', 'ktssk', '.kkk.', '..b..'], x - 2, y - 4, { k: P.inkSoft, t: P.tree, s: mix(P.tree, P.inkSoft, 0.4), b: P.ink });
  }
  // Compass rose: rings with ticks, 16 split points (ink and paper halves) and a fleur-de-lis north.
  function compass(s, cx, cy, R, P) {
    const ring = (r, step, col) => { for (let a = 0; a < 360; a += step) { const t = a * Math.PI / 180; s.set(Math.round(cx + Math.cos(t) * r), Math.round(cy + Math.sin(t) * r), col) } };
    for (let r = 0; r <= R * 0.75; r++) ring(r, 3, P.light);
    ring(R * 0.75, 1, P.ink); ring(R * 0.75 - 3, 1, P.ink);
    for (let a = 0; a < 360; a += 10) { const t = a * Math.PI / 180; for (let k = 0; k < 3; k++) s.set(Math.round(cx + Math.cos(t) * (R * 0.75 - k)), Math.round(cy + Math.sin(t) * (R * 0.75 - k)), P.ink) }
    for (let i = 15; i >= 0; i--) {
      const ang = i * Math.PI / 8 - Math.PI / 2, len = i % 4 === 0 ? R : i % 2 === 0 ? R * 0.68 : R * 0.45, wide = i % 4 === 0 ? 4 : i % 2 === 0 ? 3 : 2;
      const half = i % 4 === 0 ? P.ink : i % 2 === 0 ? mix(P.green, P.ink, 0.3) : P.red;
      for (let t = 0; t <= len; t++) {
        const w = Math.round((1 - t / len) * wide);
        for (let k = -w; k <= w; k++) s.set(Math.round(cx + Math.cos(ang) * t - Math.sin(ang) * k), Math.round(cy + Math.sin(ang) * t + Math.cos(ang) * k), k < 0 ? half : k > 0 ? P.light : P.ink);
      }
    }
    s.rect(cx - 1, cy - 1, 3, 3, P.red);
    s.sprite(FLEUR, cx - 4, cy - R - 11, { k: P.ink });
  }

  // ---- static layer ----
  function paintBase(world, isNight) {
    const P = isNight ? NIGHT : DAY, { W, H, cls, prov, provinces, coast } = world, s = surface(W, H), paper = paperMaker(W, H, P);
    const water = c => c <= T.FOAM;
    const border = chamfer3(W, H, i => cls[i] === T.BORDER);
    const tint = provinces.map(p => { const t = (ERAS[p.era] || ERAS['']).tint; return isNight ? night(t) : t });
    // Paper everywhere; the sea a shade darker; hand-tinted bands inside province borders and coasts.
    for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
      const i = y * W + x, c = cls[i];
      let col = water(c) ? P.paperSea : P.paper;
      if (!water(c) && prov[i]) {
        const d = Math.min(border[i] / 3, coast[i]);
        if (d <= 6) col = mix(col, tint[prov[i] - 1], 0.5 * (1 - d / 7));
      }
      s.px[i] = paper(x, y, col);
    }
    // Rhumb lines from two compass roses across the open sea (portolan style).
    const roses = [[openSea(world, W - 150, H - 170), 40], [openSea(world, 190, 230), 24]];
    for (const [[cx, cy], R] of roses) for (let k = 0; k < 32; k++) {
      const a = k * Math.PI / 16, col = k % 4 === 0 ? mix(P.paperSea, P.inkSoft, 0.55) : k % 2 === 0 ? mix(P.paperSea, P.green, 0.45) : mix(P.paperSea, P.red, 0.4);
      const ex = Math.round(cx + Math.cos(a) * W * 1.5), ey = Math.round(cy + Math.sin(a) * W * 1.5);
      s.line(cx, cy, ex, ey, (x, y, n) => { if (x < 0 || y < 0 || x >= W || y >= H || n < R) return; if (water(cls[y * W + x]) && coast[y * W + x] < -3) s.px[y * W + x] = col });
    }
    // Coasts: a bold ink line, hachure strokes just offshore and ripple lines parallel to the shore.
    for (let y = 1; y < H - 1; y++) for (let x = 1; x < W - 1; x++) {
      const i = y * W + x, c = coast[i];
      if (c > 0 && c <= 1.6) s.px[i] = P.ink;
      else if (c < 0) {
        const d = -c;
        if (d <= 3 && (x + y) % 3 === 0) s.px[i] = mix(s.px[i], P.inkSoft, 0.8);
        else if (Math.abs(d - 6) < 0.5) s.px[i] = mix(s.px[i], P.inkSoft, 0.7);
        else if (Math.abs(d - 10) < 0.5 && (x + y) % 2 === 0) s.px[i] = mix(s.px[i], P.inkSoft, 0.6);
        else if (Math.abs(d - 15) < 0.5 && (x * 7 + y * 3) % 5 < 2) s.px[i] = mix(s.px[i], P.inkSoft, 0.5);
      }
    }
    // Lakes hatched inside an ink outline; rivers as ink; marsh tufts; sand stipple; border dots.
    for (let y = 1; y < H - 1; y++) for (let x = 1; x < W - 1; x++) {
      const i = y * W + x, c = cls[i];
      if (c === T.LAKE) {
        const edge = cls[i - 1] !== T.LAKE || cls[i + 1] !== T.LAKE || cls[i - W] !== T.LAKE || cls[i + W] !== T.LAKE;
        s.px[i] = edge ? P.ink : y % 3 === 0 ? mix(P.paperSea, P.lake, 0.65) : P.paperSea;
      } else if (c === T.RIVER) s.px[i] = mix(P.inkSoft, P.lake, 0.3);
      else if (c === T.BORDER) s.px[i] = (x + y) % 3 === 0 ? s.px[i] : mix(s.px[i], P.inkSoft, 0.75);
      else if (c === T.MARSH && hash(x, y, 5) % 23 === 0) { s.set(x, y, P.inkSoft); s.set(x - 1, y - 1, P.inkSoft); s.set(x + 1, y - 1, P.inkSoft) }
      else if (c === T.SAND && hash(x, y, 6) % 7 === 0) s.px[i] = mix(s.px[i], P.inkSoft, 0.5);
    }
    for (const v of world.decor.waves) for (const [dx, dy] of [[0, 0], [1, -1], [2, -1], [3, 0], [4, 0], [5, -1]]) s.set(v.x + dx, v.y + dy, P.inkSoft);
    for (const h of world.decor.hills) hill(s, h.x, h.y, P);
    for (const m of world.decor.mountains.slice().sort((a, b) => a.y - b.y || a.x - b.x)) mountain(s, m.x, m.y, m.big, P);
    for (const t of world.decor.trees.slice().sort((a, b) => a.y - b.y || a.x - b.x)) tree(s, t.x, t.y, t.kind, P);
    for (const r of world.roads) paintRoad(s, r, P, false);
    for (const sh of world.decor.ships) s.sprite(SHIP, sh.x - 8, sh.y - 10, { k: P.ink, w: P.light, m: P.inkFaint });
    for (const m of world.decor.monsters) s.sprite(SERPENT, m.x - 10, m.y - 4, { k: P.ink, m: mix(P.paper, P.green, 0.35), w: P.light });
    for (const [[cx, cy], R] of roses) compass(s, cx, cy, R, P);
    // Neatline: a double ink rule with a red rubric line between; the sea chart continues beyond it.
    s.outline(14, 14, W - 28, H - 28, P.ink); s.outline(15, 15, W - 30, H - 30, P.ink);
    s.outline(18, 18, W - 36, H - 36, mix(P.red, P.paper, 0.3)); s.outline(21, 21, W - 42, H - 42, P.ink);
    // Cartouche: a scroll with rolled ends and the pixel title.
    const title = 'MATH ATLAS', tw = title.length * 12 - 2, cw = tw + 32, cx = Math.round(W / 2 - cw / 2), cy = 30;
    for (const ex of [cx - 9, cx + cw - 1]) { s.rect(ex, cy - 4, 10, 38, P.light); s.outline(ex, cy - 4, 10, 38, P.ink); for (let k = 2; k < 36; k += 4) s.rect(ex + 2, cy - 4 + k, 6, 1, P.inkFaint) }
    s.rect(cx, cy, cw, 30, P.light); s.rect(cx, cy, cw, 1, P.ink); s.rect(cx, cy + 29, cw, 1, P.ink);
    s.outline(cx + 3, cy + 3, cw - 6, 24, mix(P.red, P.paper, 0.2));
    let gx = cx + 16; for (const ch of title) { if (GLYPH[ch]) s.sprite(GLYPH[ch], gx, cy + 8, { k: P.ink }, { scale: 2 }); gx += 12 }
    for (let k = 0; k < 12; k++) { s.set(cx + cw / 2 - 30 + k * 5, cy + 34 + (k % 2), P.inkSoft); s.set(cx + cw / 2 - 28 + k * 5, cy + 35 - (k % 2), P.inkSoft) }
    // Scale bar of leagues.
    const sx = W - 200, sy = H - 40;
    for (let k = 0; k < 5; k++) { s.rect(sx + k * 20, sy, 20, 4, k % 2 ? P.light : P.ink); s.rect(sx + k * 20, sy - 3, 1, 3, P.ink) }
    s.outline(sx - 1, sy - 1, 102, 6, P.ink); s.rect(sx + 100, sy - 3, 1, 3, P.ink);
    let lx = sx + 8; for (const ch of 'LEAGUES') { s.sprite(GLYPH[ch], lx, sy + 8, { k: P.inkSoft }); lx += 12 }
    world.roses = roses;
    return s;
  }
  function paintRoad(s, r, P, ahead) {
    const pts = r.pts, water = new Set();
    for (const c of r.crossings) for (let i = c.from; i <= c.to; i++) water.add(i);
    for (let i = 0; i + 1 < pts.length; i++) {
      const wet = water.has(i) || water.has(i + 1), cross = r.crossings.find(c => i >= c.from - 1 && i <= c.to);
      s.line(pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1], (x, y, k) => {
        if (ahead) { if (k % 4 < 3) { s.set(x, y, P.red); s.set(x, y + 1, P.red) } return }
        if (wet && cross && cross.kind === 'ferry') { if (k % 5 < 2) s.set(x, y, P.inkSoft); return }
        if (wet) { s.set(x, y, P.light); s.set(x, y - 1, P.ink); s.set(x, y + 1, P.ink); if (k % 3 === 0) s.set(x, y, P.inkSoft); return }
        if (r.cross ? k % 4 < 2 : k % 2 === 0) s.set(x, y, P.inkSoft);
      });
    }
  }

  // A repeating tile of open sea paper (grain, faint stains, wave strokes) that fills the screen
  // around the map at every zoom.
  function seaTile(isNight) {
    const P = isNight ? NIGHT : DAY, N = 192, s = surface(N, N);
    for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) {
      let c = P.paperSea;
      const st = (Math.sin(x * Math.PI * 2 / N) + Math.sin(y * Math.PI * 4 / N + 1) + Math.sin((x + y) * Math.PI * 2 / N)) / 3;
      if (st > 0.55) c = mix(c, P.stain, (st - 0.55) * 0.9);
      const h = hash(x, y, 7), g = (h >>> 8) & 15;
      if (g === 0) c = mix(c, P.grainDark, 0.4); else if (g === 1) c = mix(c, P.grainLight, 0.45); else if (h % 211 === 0) c = mix(c, P.stain, 0.6);
      s.px[y * N + x] = c;
    }
    for (let k = 0; k < 9; k++) { const x = hash(k, 1, 97) % (N - 8), y = 4 + hash(k, 2, 97) % (N - 8); for (const [dx, dy] of [[0, 0], [1, -1], [2, -1], [3, 0], [4, 0], [5, -1]]) s.set(x + dx, y + dy, P.inkSoft) }
    return s;
  }

  // ---- progress layer over a copy of the base ----
  function paintDynamic(base, world, map, isNight) {
    const P = isNight ? NIGHT : DAY, s = surface(base.w, base.h), { W, H, prov, cls, coast } = world;
    s.px.set(base.px);
    // Locked provinces: blank parchment (terra incognita), a dragon doodle and a wax seal.
    const locked = new Set(world.provinces.map((p, i) => map.game.state(p.key) === 'locked' ? i + 1 : 0).filter(Boolean));
    if (locked.size) {
      const paper = paperMaker(W, H, P);
      for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
        const i = y * W + x; if (!locked.has(prov[i]) || cls[i] <= T.FOAM || cls[i] === T.BORDER || coast[i] <= 1.6) continue;
        s.px[i] = paper(x, y, (x + 2 * y) % 13 === 0 ? mix(P.paper, P.inkFaint, 0.25) : P.paper);
      }
    }
    for (const r of world.roads) if (map.roads.find(x => x.from === r.from && x.to === r.to && x.kind === r.kind)?.ahead) paintRoad(s, r, P, true);
    const settlements = [...world.books.values()].sort((a, b) => a.y - b.y || a.x - b.x);
    for (const st of settlements) {
      const b = map.books.get(st.id), p = world.provinces.find(q => q.key === st.province), E = ERAS[p.era] || ERAS[''];
      const pencil = b.status === 'unexplored' || st.tier === 0;
      const col = pencil ? { k: P.inkFaint, m: P.light, s: P.paper, a: mix(P.paper, P.inkFaint, 0.3), w: P.inkFaint, d: P.inkFaint }
        : { k: P.ink, m: P.light, s: mix(P.paper, P.inkSoft, 0.35), a: isNight ? night(E.a) : E.a, w: P.ink, d: P.ink };
      col.R = P.red; col.G = P.light;
      const x = st.x, y = st.y, B = BUILDINGS[p.era] || BUILDINGS[''];
      if (st.tier === 0) s.sprite(RUIN, x - 6, y - 5, col);
      else if (st.tier === 1) s.sprite(HUT, x - 4, y - 7, col);
      else if (st.tier === 2) s.sprite(B, x - 8, y - 13, col);
      else if (st.tier === 3) { s.sprite(HUT, x - 15, y - 7, col); s.sprite(HUT, x + 7, y - 7, col); s.sprite(B, x - 8, y - 13, col) }
      else { s.sprite(TOWER, x - 15, y - 13, col); s.sprite(TOWER, x + 10, y - 13, col); s.sprite(B, x - 8, y - 13, col); for (let k = x - 10; k < x + 10; k += 3) { s.rect(k, y - 3, 2, 3, col.s); s.set(k, y - 4, col.k) } }
      if (b.status === 'cleared') s.sprite(FLAG, x + 6, y - (st.tier >= 2 ? 23 : 16), { k: P.ink, R: P.red, G: P.light });
    }
    for (const i of locked) {
      const p = world.provinces[i - 1], cx = Math.round(p.x + p.w / 2), cy = Math.round(p.y + p.h / 2);
      s.sprite(DRAGON, Math.round(cx - p.w * 0.18) - 8, Math.round(cy + p.h * 0.17) - 8, { k: P.inkSoft, m: mix(P.paper, P.green, 0.25), w: P.light });
      // Wax seal with a padlock.
      for (let yy = -8; yy <= 8; yy++) for (let xx = -8; xx <= 8; xx++) { const r = Math.hypot(xx, yy) + (hash(xx, yy, 95) % 3) * 0.3; if (r <= 8.4) s.set(cx + xx, cy - 2 + yy, r > 7 ? mix(P.red, 0x000000, 0.35) : r > 6 ? P.red : mix(P.red, 0xffffff, 0.12)) }
      s.sprite(PADLOCK, cx - 5, cy - 8, { k: mix(P.red, 0x000000, 0.5), G: mix(P.red, 0xffffff, 0.35) });
    }
    // Provinces still waiting for books: a building site (stakes, a cord and a signpost).
    for (const p of world.provinces) if (!p.books.length) {
      const cx = Math.round(p.x + p.w / 2), cy = Math.round(p.y + p.h / 2);
      for (let k = -14; k <= 14; k += 7) { s.rect(cx + k, cy - 4, 1, 5, P.inkSoft); s.set(cx + k, cy - 5, P.ink) }
      for (let k = -14; k < 14; k++) if (k % 2 === 0) s.set(cx + k, cy - 2, P.red);
      s.sprite(SIGNPOST, cx - 3, cy - 14, { k: P.ink, l: P.light });
    }
    return s;
  }
  // Uint32 0xRRGGBB → ImageData-ready RGBA bytes.
  function toImageData(s, ctx) {
    const img = ctx.createImageData(s.w, s.h), d = img.data;
    for (let i = 0; i < s.px.length; i++) { const c = s.px[i]; d[i * 4] = c >>> 16 & 255; d[i * 4 + 1] = c >>> 8 & 255; d[i * 4 + 2] = c & 255; d[i * 4 + 3] = 255 }
    return img;
  }
  // Small sprites as data URLs for the HTML interface (icons and panel frames).
  function spriteURL(rows, colors, scale = 1) {
    const h = rows.length, w = Math.max(...rows.map(r => r.length)), c = document.createElement('canvas');
    c.width = w * scale; c.height = h * scale; const g = c.getContext('2d');
    rows.forEach((row, j) => { for (let i = 0; i < row.length; i++) { const col = colors[row[i]]; if (col === undefined) continue; g.fillStyle = typeof col === 'string' ? col : MA.util.css(col); g.fillRect(i * scale, j * scale, scale, scale) } });
    return c.toDataURL();
  }
  return { seaTile, DAY, NIGHT, ERAS, BUILDINGS, HUT, FLAG, PADLOCK, SIGNPOST, GLYPH, surface, paintBase, paintDynamic, toImageData, spriteURL, night };
})();
