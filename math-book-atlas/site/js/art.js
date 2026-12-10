// Pixel art: palettes, sprites and the painter that turns the world into a bitmap. All art is
// procedural or hand-authored here; nothing is copied from elsewhere.
'use strict';
MA.art = (() => {
  const { hash, mix } = MA.util;
  const T = MA.world.T;

  // Terrain colours by class (see world.T), day and night.
  const DAY = {
    terrain: [0x2b5d8c, 0x3a74a6, 0x5f9cc6, 0xd6ecf2, 0xe6d29a, 0x8fb85a, 0x84ad52, 0x6c9a44, 0x9fae62, 0x9c9282, 0x5f9cc6, 0x4b88bf, 0x5a4630, 0x7f9f6a],
    ink: 0x2e2218, paper: 0xf1e2b8, paperDark: 0xc9ab72, light: 0xfff6d8, road: 0x7a5432, roadLight: 0xb08a5a, ferry: 0xeef6fa,
    ahead: 0xe0402a, aheadCore: 0xffd860, banner: 0xc8302a, gold: 0xf0c040, fog: 0xe6eaee, fogShade: 0xc4ccd4,
    snow: 0xf6f8fa, rock: 0x8a8070, rockShade: 0x645c50, hill: 0x8aa050, hillShade: 0x6e8840, tree: 0x3f7a34, treeShade: 0x2c5a26, trunk: 0x6a4a2a,
    wave: 0x8cc0e0, frame: 0x3a2a1a, frameLight: 0xd9b878,
  };
  const NIGHT = {
    terrain: [0x0f2238, 0x15304c, 0x21486a, 0x5a7c92, 0x8a7c5c, 0x3f5a38, 0x3a5434, 0x2c4628, 0x4a5636, 0x55524c, 0x21486a, 0x2a5a86, 0x1c160e, 0x384c3a],
    ink: 0xe8dcc0, paper: 0x3a3226, paperDark: 0x2a241a, light: 0x5a4c36, road: 0xc8a070, roadLight: 0x8a7050, ferry: 0x9ab8cc,
    ahead: 0xff6a40, aheadCore: 0xffe080, banner: 0xe8503a, gold: 0xf8d060, fog: 0x56606c, fogShade: 0x424a54,
    snow: 0xb8c4d0, rock: 0x5a5650, rockShade: 0x3c3a36, hill: 0x4a5a34, hillShade: 0x3a4828, tree: 0x24442a, treeShade: 0x18301c, trunk: 0x3a2a1a,
    wave: 0x3a6488, frame: 0x0a0806, frameLight: 0x8a7048,
  };
  // Era palettes for settlements and province tint: land tint, outline, wall, shade, roof/accent, window, door.
  const ERAS = {
    '': { tint: 0x8fb85a, k: 0x2e2218, m: 0xd8cfb8, s: 0xa89c84, a: 0x9a3a2a, w: 0x3a4a6a, d: 0x4a3020 },
    'ancient': { tint: 0xd9a066, k: 0x1e1a18, m: 0xf2e8d4, s: 0xc0ae92, a: 0xb5532a, w: 0x1e1a18, d: 0x5a2a18 },
    'early-modern': { tint: 0xc8b48a, k: 0x3a2a18, m: 0xe4d4b0, s: 0xb09a74, a: 0x5a8a70, w: 0x2a3a5a, d: 0x4a3020 },
    'c19': { tint: 0x9aa89e, k: 0x2c343c, m: 0xb85a40, s: 0x8a3e2c, a: 0x4a5a6a, w: 0xf0e0a0, d: 0x2c343c },
    'belle-epoque': { tint: 0xa8bc84, k: 0x3a4e32, m: 0xeee2c0, s: 0xc0b08a, a: 0x6a9a72, w: 0xc8a848, d: 0x4a3a20 },
    'mid-c20': { tint: 0xd8d6cc, k: 0x1c2430, m: 0xe8e6e0, s: 0xb0aea8, a: 0x2c5aa0, w: 0xe8b830, d: 0xc8402c },
  };
  const night = c => mix(c, 0x101828, 0.45);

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

  function mountain(s, x, y, big, P) {
    const h = big ? 9 : 6;
    for (let r = 0; r < h; r++) for (let dx = -r; dx <= r; dx++) {
      const c = r < (big ? 3 : 2) ? P.snow : dx < 0 ? P.rock : P.rockShade;
      s.set(x + dx, y - h + r + 1, c);
    }
    for (let r = 0; r < h; r++) { s.set(x - r - 1, y - h + r + 1, P.ink); s.set(x + r + 1, y - h + r + 1, P.ink) }
    s.set(x, y - h, P.ink);
  }
  function hill(s, x, y, P) {
    const shape = ['..kkk..', '.khhhk.', 'khhhssk'];
    s.sprite(shape, x - 3, y - 2, { k: P.hillShade, h: P.hill, s: P.hillShade });
  }
  function tree(s, x, y, kind, P) {
    if (kind === 0) s.sprite(['..k..', '.ktk.', '.ktk.', 'ktttk', 'kttsk', '..b..'], x - 2, y - 5, { k: P.treeShade, t: P.tree, s: P.treeShade, b: P.trunk });
    else s.sprite(['.kkk.', 'kttsk', 'ktttk', '.kkk.', '..b..'], x - 2, y - 4, { k: P.treeShade, t: P.tree, s: P.treeShade, b: P.trunk });
  }

  function compass(s, cx, cy, P) {
    const R = 16;
    for (let a = 0; a < 360; a += 2) { const r = a * Math.PI / 180; s.set(Math.round(cx + Math.cos(r) * (R + 2)), Math.round(cy + Math.sin(r) * (R + 2)), P.ink) }
    for (let i = 0; i < 8; i++) {
      const ang = i * Math.PI / 4 - Math.PI / 2, len = i % 2 ? R * 0.6 : R;
      for (let t = 0; t <= len; t++) {
        const w = Math.round((1 - t / len) * (i % 2 ? 2 : 3));
        for (let k = -w; k <= w; k++) {
          const px = Math.round(cx + Math.cos(ang) * t - Math.sin(ang) * k), py = Math.round(cy + Math.sin(ang) * t + Math.cos(ang) * k);
          s.set(px, py, k < 0 ? P.light : k > 0 ? P.paperDark : P.ink);
        }
      }
    }
    s.sprite(GLYPH.N, cx - 2, cy - R - 12, { k: P.ink });
  }

  // Static layer: terrain, rivers, decorations, roads, frame, cartouche and compass.
  function paintBase(world, isNight) {
    const P = isNight ? NIGHT : DAY, { W, H, cls, prov, provinces } = world, s = surface(W, H);
    const tint = provinces.map(p => { const t = (ERAS[p.era] || ERAS['']).tint; return isNight ? night(t) : t });
    const land = new Set([T.GRASS, T.GRASS2, T.FOREST_FLOOR, T.HILL_FLOOR, T.MARSH]);
    for (let i = 0; i < W * H; i++) {
      const c = cls[i]; let col = P.terrain[c];
      if (land.has(c) && prov[i]) col = mix(col, tint[prov[i] - 1], 0.22);
      s.px[i] = col;
    }
    // Marsh tufts and sand speckle.
    for (let y = 0; y < H; y += 3) for (let x = (y % 6) ? 1 : 0; x < W; x += 4) {
      const c = cls[y * W + x];
      if (c === T.MARSH && hash(x, y, 5) % 3 === 0) { s.set(x, y, P.terrain[T.LAKE]); s.set(x + 1, y, P.terrain[T.LAKE]) }
      if (c === T.SAND && hash(x, y, 6) % 4 === 0) s.set(x, y, P.paperDark);
    }
    for (const v of world.decor.waves) { s.set(v.x, v.y, P.wave); s.set(v.x + 1, v.y - 1, P.wave); s.set(v.x + 2, v.y - 1, P.wave); s.set(v.x + 3, v.y, P.wave) }
    for (const h of world.decor.hills) hill(s, h.x, h.y, P);
    for (const m of world.decor.mountains.slice().sort((a, b) => a.y - b.y || a.x - b.x)) mountain(s, m.x, m.y, m.big, P);
    for (const t of world.decor.trees.slice().sort((a, b) => a.y - b.y || a.x - b.x)) tree(s, t.x, t.y, t.kind, P);
    // Roads: dotted tracks; bridges as planks; ferries as dashed white lines over the sea.
    for (const r of world.roads) paintRoad(s, r, P, false);
    for (const sh of world.decor.ships) s.sprite(SHIP, sh.x - 8, sh.y - 10, { k: P.ink, w: P.light, m: P.trunk });
    for (const m of world.decor.monsters) s.sprite(SERPENT, m.x - 10, m.y - 4, { k: P.ink, m: isNight ? 0x3a6a4a : 0x5aa070, w: P.light });
    // Frame: a double rule with corner blocks.
    const fr = 6;
    s.rect(0, 0, W, fr, P.frame); s.rect(0, H - fr, W, fr, P.frame); s.rect(0, 0, fr, H, P.frame); s.rect(W - fr, 0, fr, H, P.frame);
    s.outline(fr + 2, fr + 2, W - 2 * fr - 4, H - 2 * fr - 4, P.frame);
    for (let x = fr; x < W - fr; x += 8) { s.set(x, 2, P.frameLight); s.set(x + 1, 3, P.frameLight); s.set(x, H - 3, P.frameLight); s.set(x + 1, H - 4, P.frameLight) }
    for (let y = fr; y < H - fr; y += 8) { s.set(2, y, P.frameLight); s.set(3, y + 1, P.frameLight); s.set(W - 3, y, P.frameLight); s.set(W - 4, y + 1, P.frameLight) }
    for (const [cx, cy] of [[0, 0], [W - 14, 0], [0, H - 14], [W - 14, H - 14]]) { s.rect(cx, cy, 14, 14, P.frame); s.rect(cx + 3, cy + 3, 8, 8, P.frameLight); s.rect(cx + 5, cy + 5, 4, 4, P.frame) }
    // Cartouche with the pixel title, and the compass rose.
    const title = 'MATH ATLAS', tw = title.length * 12 - 2, cw = tw + 28, cx = Math.round(W / 2 - cw / 2), cy = 22;
    s.rect(cx - 8, cy + 8, 10, 16, P.paperDark); s.rect(cx + cw - 2, cy + 8, 10, 16, P.paperDark);
    s.outline(cx - 8, cy + 8, 10, 16, P.ink); s.outline(cx + cw - 2, cy + 8, 10, 16, P.ink);
    s.rect(cx, cy, cw, 30, P.paper); s.outline(cx, cy, cw, 30, P.ink); s.outline(cx + 2, cy + 2, cw - 4, 26, P.paperDark);
    let gx = cx + 14; for (const ch of title) { if (GLYPH[ch]) s.sprite(GLYPH[ch], gx, cy + 8, { k: P.ink }, { scale: 2 }); gx += 12 }
    compass(s, W - 70, H - 80, P);
    // Scale bar: five alternating segments with end ticks.
    const sx = W - 190, sy = H - 26;
    for (let k = 0; k < 5; k++) { s.rect(sx + k * 20, sy, 20, 4, k % 2 ? P.paper : P.ink); s.rect(sx + k * 20, sy - 3, 1, 3, P.ink) }
    s.outline(sx - 1, sy - 1, 102, 6, P.ink); s.rect(sx + 100, sy - 3, 1, 3, P.ink);
    return s;
  }
  function paintRoad(s, r, P, ahead) {
    const pts = r.pts, water = new Set();
    for (const c of r.crossings) for (let i = c.from; i <= c.to; i++) water.add(i);
    for (let i = 0; i + 1 < pts.length; i++) {
      const wet = water.has(i) || water.has(i + 1), cross = r.crossings.find(c => i >= c.from - 1 && i <= c.to);
      s.line(pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1], (x, y, k) => {
        if (ahead) { if (k % 3 !== 2) { s.set(x, y, P.ahead); s.set(x, y + 1, P.ahead) } else s.set(x, y, P.aheadCore); return }
        if (wet && cross && cross.kind === 'ferry') { if (k % 4 < 2) s.set(x, y, P.ferry); return }
        if (wet) { s.set(x, y, P.trunk); s.set(x, y - 1, P.roadLight); s.set(x, y + 1, P.roadLight); return }
        if (r.cross ? k % 3 === 0 : k % 2 === 0) s.set(x, y, r.cross ? P.roadLight : P.road);
      });
    }
  }

  // Dynamic layer over a copy of the base: road ahead, settlements by status, flags, locked fog.
  function paintDynamic(base, world, map, isNight) {
    const P = isNight ? NIGHT : DAY, s = surface(base.w, base.h);
    s.px.set(base.px);
    for (const r of world.roads) if (map.roads.find(x => x.from === r.from && x.to === r.to && x.kind === r.kind)?.ahead) paintRoad(s, r, P, true);
    const settlements = [...world.books.values()].sort((a, b) => a.y - b.y || a.x - b.x);
    for (const st of settlements) {
      const b = map.books.get(st.id), p = world.provinces.find(q => q.key === st.province);
      const E = ERAS[p.era] || ERAS[''], col = {}; for (const k of 'kmsawd') col[k] = isNight ? night(E[k]) : E[k];
      col.R = P.banner; col.G = P.gold;
      const fade = b.status === 'unexplored' ? (isNight ? 0x56606c : 0xe8ecef) : undefined, opt = { fade };
      const x = st.x, y = st.y, B = BUILDINGS[p.era] || BUILDINGS[''];
      if (st.tier === 0) s.sprite(RUIN, x - 6, y - 5, col, { fade: P.fog });
      else if (st.tier === 1) s.sprite(HUT, x - 4, y - 7, col, opt);
      else if (st.tier === 2) s.sprite(B, x - 8, y - 13, col, opt);
      else if (st.tier === 3) { s.sprite(HUT, x - 15, y - 7, col, opt); s.sprite(HUT, x + 7, y - 7, col, opt); s.sprite(B, x - 8, y - 13, col, opt) }
      else { s.sprite(TOWER, x - 15, y - 13, col, opt); s.sprite(TOWER, x + 10, y - 13, col, opt); s.sprite(B, x - 8, y - 13, col, opt); for (let k = x - 10; k < x + 10; k += 3) { s.rect(k, y - 3, 2, 3, fade !== undefined ? mix(col.s, fade, 0.55) : col.s); s.set(k, y - 4, col.k) } }
      if (b.status === 'cleared') s.sprite(FLAG, x + 6, y - (st.tier >= 2 ? 23 : 16), col);
    }
    // Provinces still waiting for books: a building site (stakes and a signpost).
    for (const p of world.provinces) if (!p.books.length) {
      const cx = Math.round(p.x + p.w / 2), cy = Math.round(p.y + p.h / 2);
      for (let k = -14; k <= 14; k += 7) { s.rect(cx + k, cy - 4, 1, 5, P.trunk); s.set(cx + k, cy - 5, P.ink) }
      for (let k = -14; k < 14; k++) if (k % 2 === 0) s.set(cx + k, cy - 2, P.gold);
      s.sprite(SIGNPOST, cx - 3, cy - 14, { k: P.ink, l: P.light });
    }
    // Locked provinces: drifting fog banks over the land, a padlock tile and a signpost.
    const locked = new Set(world.provinces.map((p, i) => map.game.state(p.key) === 'locked' ? i + 1 : 0).filter(Boolean));
    if (locked.size) {
      const { W, H, prov } = world;
      for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
        const i = y * W + x; if (!locked.has(prov[i])) continue;
        const n = MA.util.noise(x, y, 14, 991) * 0.6 + MA.util.noise(x, y, 5, 992) * 0.4;
        if (n > 0.62) s.px[i] = mix(s.px[i], P.fog, 0.72); else if (n > 0.48) s.px[i] = mix(s.px[i], P.fog, 0.42); else s.px[i] = mix(s.px[i], (x + y) % 2 ? P.fog : P.fogShade, 0.22);
      }
      for (const i of locked) {
        const p = world.provinces[i - 1], cx = Math.round(p.x + p.w / 2), cy = Math.round(p.y + p.h / 2);
        s.rect(cx - 9, cy - 10, 19, 18, P.paper); s.outline(cx - 9, cy - 10, 19, 18, P.ink);
        s.sprite(PADLOCK, cx - 5, cy - 7, { k: P.ink, G: P.gold });
        s.sprite(SIGNPOST, cx + 12, cy - 2, { k: P.ink, l: P.light });
      }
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
  return { DAY, NIGHT, ERAS, BUILDINGS, HUT, FLAG, PADLOCK, SIGNPOST, GLYPH, surface, paintBase, paintDynamic, toImageData, spriteURL, night };
})();
