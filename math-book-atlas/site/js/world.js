// The world: fields become provinces on continents, books become settlements, and the land around
// them is generated from deterministic noise (coastlines, beaches, lakes, rivers, mountains,
// forests). Roads are routed over the terrain. Everything is in art pixels; the view scales it.
'use strict';
MA.world = (() => {
  const { hash, unit, field, noise, rng, cmp, Heap } = MA.util;

  // Continents (areas) and where they sit on the map: column and row of a loose 3×3 grid.
  const AREAS = [
    { key: 'foundations', en: 'Foundations', ko: '기초·논리', fields: ['set-theory', 'logic', 'category', 'combinatorics', 'general-math', 'history'], col: 0, row: 0 },
    { key: 'algebra', en: 'Algebra', ko: '대수학', fields: ['linear-algebra', 'general-algebra', 'group-theory', 'finite-groups', 'rings', 'fields', 'commutative', 'homological', 'k-theory'], col: 1, row: 0 },
    { key: 'representations', en: 'Representation Theory', ko: '표현론', fields: ['rep-finite', 'rep-general', 'rep-compact', 'alg-groups', 'quantum-alg'], col: 2, row: 0 },
    { key: 'analysis', en: 'Analysis', ko: '해석학', fields: ['basic-analysis', 'measure', 'complex', 'scv', 'fourier', 'functional', 'spectral', 'operator-alg', 'classical-ode', 'pde', 'dynamical', 'probability'], col: 0, row: 1 },
    { key: 'geometry', en: 'Geometry & Topology', ko: '기하·위상', fields: ['point-set', 'alg-top', 'geom-top', 'diff-top', 'diff-geom', 'symplectic', 'metric-geom', 'riemann-surfaces', 'alg-geom'], col: 1, row: 1 },
    { key: 'numbers', en: 'Number Theory', ko: '정수론', fields: ['elem-nt', 'alg-nt', 'analytic-nt', 'modular'], col: 2, row: 1 },
    { key: 'applied', en: 'Applied Mathematics', ko: '응용수학', fields: ['numerical', 'optimization', 'statistics', 'math-phys', 'info-theory'], col: 0, row: 2 },
  ];
  const TUTORIAL = { key: 'tutorial', en: 'Tutorial Island', ko: '튜토리얼 섬', fields: [], col: 1, row: 2 };
  const L = { cellW: 60, cellH: 50, padX: 16, padTop: 26, padBottom: 14, gap: 14, sea: 150, margin: 170 };

  // Terrain classes (indices into the palettes in art.js).
  const T = { DEEP: 0, SEA: 1, SHALLOW: 2, FOAM: 3, SAND: 4, GRASS: 5, GRASS2: 6, FOREST_FLOOR: 7, HILL_FLOOR: 8, ROCK: 9, LAKE: 10, RIVER: 11, BORDER: 12, MARSH: 13 };
  const isWater = c => c <= T.FOAM || c === T.LAKE || c === T.RIVER;

  const tierOf = b => !b.scored ? 0 : b.totalXP < 300 ? 1 : b.totalXP < 600 ? 2 : b.totalXP < 1000 ? 3 : 4;

  function layoutProvinces(cat) {
    const areas = AREAS.map(a => ({ ...a, fields: a.fields.filter(k => cat.catByKey.has(k)) }));
    const placed = new Set(areas.flatMap(a => a.fields));
    // Tutorial fields (and any field no area lists) form the Tutorial Island, open from the start.
    const tutorial = { ...TUTORIAL, fields: cat.categories.filter(k => k.tutorial).map(k => k.key).concat(cat.categories.map(k => k.key).filter(k => !placed.has(k) && !cat.catByKey.get(k).tutorial)) };
    if (tutorial.fields.length) areas.push(tutorial);
    const provinces = [], books = new Map();
    for (const area of areas) {
      for (const key of area.fields) {
        const settled = cat.books.filter(b => b.primary === key);
        const ids = new Set(settled.map(b => b.id));
        // Columns follow prerequisite depth inside the field, lighter books first.
        const depth = new Map(settled.map(b => [b.id, 0]));
        const inner = cat.roads.filter(r => r.kind !== 'bridge' && ids.has(r.from) && ids.has(r.to));
        for (let i = 0; i < settled.length; i++) {
          let changed = false;
          for (const r of inner) { const d = Math.min(depth.get(r.from) + 1, settled.length); if (depth.get(r.to) < d) { depth.set(r.to, d); changed = true } }
          if (!changed) break;
        }
        const order = settled.slice().sort((a, b) => cmp([depth.get(a.id), a.totalXP, a.id], [depth.get(b.id), b.totalXP, b.id]));
        const n = Math.max(1, order.length), cols = Math.min(5, Math.max(2, Math.ceil(Math.sqrt(n * 1.5)))), rows = Math.max(1, Math.ceil(n / cols));
        const p = { key, area: area.key, era: cat.eraOf(key)?.key || '', cols, rows, w: L.padX * 2 + cols * L.cellW, h: L.padTop + L.padBottom + rows * L.cellH, books: order.map(b => b.id), x: 0, y: 0 };
        provinces.push(p);
        order.forEach((b, i) => books.set(b.id, { id: b.id, province: key, col: Math.floor(i / rows), row: i % rows, tier: tierOf(b), x: 0, y: 0 }));
      }
    }
    // Pack each continent's provinces on shelves, then place continents on the grid.
    const conts = [];
    for (const area of areas) {
      const ps = provinces.filter(p => p.area === area.key);
      if (!ps.length) continue;
      const target = Math.max(...ps.map(p => p.w), Math.sqrt(ps.reduce((s, p) => s + p.w * p.h, 0)) * 1.25);
      let x = 0, y = 0, shelf = 0, width = 0;
      const shelves = [[]];
      for (const p of ps) {
        if (x > 0 && x + p.w > target) { y += shelf + L.gap; x = 0; shelf = 0; shelves.push([]) }
        p.x = x; p.y = y; x += p.w + L.gap; shelf = Math.max(shelf, p.h); width = Math.max(width, x - L.gap);
        shelves[shelves.length - 1].push(p);
      }
      // Centre each shelf and stagger it a little so coasts do not look like rows.
      shelves.forEach((s, i) => {
        const used = s[s.length - 1].x + s[s.length - 1].w, shift = Math.floor((width - used) / 2) + (i % 2 ? 10 : -10);
        for (const p of s) p.x += Math.max(0, Math.min(width - used, shift));
      });
      conts.push({ ...area, provinces: ps, w: width, h: y + shelf });
    }
    const ncol = Math.max(...conts.map(c => c.col)) + 1, nrow = Math.max(...conts.map(c => c.row)) + 1;
    const colW = Array(ncol).fill(0), rowH = Array(nrow).fill(0);
    for (const c of conts) { colW[c.col] = Math.max(colW[c.col], c.w); rowH[c.row] = Math.max(rowH[c.row], c.h) }
    const W = L.margin * 2 + colW.reduce((a, b) => a + b, 0) + (ncol - 1) * L.sea;
    const H = L.margin * 2 + rowH.reduce((a, b) => a + b, 0) + (nrow - 1) * L.sea;
    for (const c of conts) {
      const cx = L.margin + colW.slice(0, c.col).reduce((a, b) => a + b, 0) + c.col * L.sea;
      const cy = L.margin + rowH.slice(0, c.row).reduce((a, b) => a + b, 0) + c.row * L.sea;
      const jx = Math.floor((colW[c.col] - c.w) / 2 + (unit(c.col, c.row, 7) - 0.5) * 40), jy = Math.floor((rowH[c.row] - c.h) / 2 + (unit(c.col, c.row, 8) - 0.5) * 40);
      c.x = cx + Math.max(0, Math.min(colW[c.col] - c.w, jx)); c.y = cy + Math.max(0, Math.min(rowH[c.row] - c.h, jy));
      for (const p of c.provinces) { p.x += c.x; p.y += c.y }
    }
    for (const p of provinces) {
      for (const id of p.books) {
        const s = books.get(id), h = hash(id.length, p.books.indexOf(id), 31);
        s.x = Math.round(p.x + L.padX + s.col * L.cellW + L.cellW / 2 + ((h & 15) - 7));
        s.y = Math.round(p.y + L.padTop + s.row * L.cellH + L.cellH / 2 + (((h >>> 4) & 7) - 3) + 6);
      }
    }
    return { W: Math.round(W), H: Math.round(H), provinces, conts, books };
  }

  function generate(cat) {
    const t0 = performance.now(), times = {};
    let tick = t0;
    const mark = k => { const now = performance.now(); times[k] = Math.round(now - tick); tick = now };
    const { W, H, provinces, conts, books } = layoutProvinces(cat);
    const N = W * H, cls = new Uint8Array(N), prov = new Uint8Array(N), protect = new Uint8Array(N);
    const seed = 1337;
    const nf0 = field(W, H, 7, seed + 77, 1);
    const nf1 = field(W, H, 110, seed + 11, 4);
    const nf2 = field(W, H, 23, seed + 5, 1);
    const nf3 = field(W, H, 38, seed + 31, 3);
    const nf4 = field(W, H, 44, seed + 21, 3);
    const nf5 = field(W, H, 5, seed + 9, 1);
    const nf6 = field(W, H, 60, seed + 41, 2);
    const nf7 = field(W, H, 70, seed, 3);
    const nf8 = field(W, H, 9, seed + 2, 1);
    // Settlements and their surroundings stay clear of mountains, lakes and forests.
    for (const s of books.values()) {
      for (let y = s.y - 26; y <= s.y + 14; y++) for (let x = s.x - 22; x <= s.x + 22; x++) if (x >= 0 && y >= 0 && x < W && y < H) protect[y * W + x] = 1;
    }
    // Land: within a noisy radius of the continent's provinces. Provinces claim land by a noisy
    // nearest-rectangle rule, which gives organic borders.
    const boxes = conts.map(c => ({ c, x0: c.x - 60, y0: c.y - 60, x1: c.x + c.w + 60, y1: c.y + c.h + 60, ps: c.provinces.map(p => provinces.indexOf(p)) }));
    for (let y = 0; y < H; y++) {
      for (let x = 0; x < W; x++) {
        const i = y * W + x;
        cls[i] = T.DEEP;
        for (const b of boxes) {
          if (x < b.x0 || x > b.x1 || y < b.y0 || y > b.y1) continue;
          let nearest = 1e9;
          for (const pi of b.ps) {
            const p = provinces[pi], dx = Math.max(p.x - x, 0, x - (p.x + p.w)), dy = Math.max(p.y - y, 0, y - (p.y + p.h));
            nearest = Math.min(nearest, dx * dx + dy * dy);
          }
          nearest = Math.sqrt(nearest);
          if (nearest >= 52 || nearest >= 12 + 40 * nf7(x, y)) continue;
          // Provinces claim land by a noisy nearest-rectangle rule, which gives organic borders.
          let best = 1e9, bestP = -1;
          const wob = (nf2(x, y) - 0.5) * 22;
          for (const pi of b.ps) {
            const p = provinces[pi], dx = Math.max(p.x - x, 0, x - (p.x + p.w)), dy = Math.max(p.y - y, 0, y - (p.y + p.h)), d = Math.sqrt(dx * dx + dy * dy);
            const inside = d > 0 ? d : -Math.min(x - p.x, p.x + p.w - x, y - p.y, p.y + p.h - y);
            const score = inside + wob * (pi % 2 ? 1 : -1);
            if (score < best) { best = score; bestP = pi }
          }
          cls[i] = T.GRASS; prov[i] = bestP + 1;
        }
      }
    }
    mark('land');
    // Small islands in the open sea.
    const r = rng(seed);
    for (let k = 0; k < 40; k++) {
      const cx = Math.floor(L.margin * 0.6 + r() * (W - L.margin * 1.2)), cy = Math.floor(L.margin * 0.6 + r() * (H - L.margin * 1.2)), rad = 5 + r() * 12;
      let clearSea = true;
      for (let y = cy - 50; y <= cy + 50 && clearSea; y += 10) for (let x = cx - 50; x <= cx + 50; x += 10) if (x >= 0 && y >= 0 && x < W && y < H && cls[y * W + x] !== T.DEEP) { clearSea = false; break }
      if (!clearSea) continue;
      for (let y = Math.floor(cy - rad * 1.6); y <= cy + rad * 1.6; y++) for (let x = Math.floor(cx - rad * 1.6); x <= cx + rad * 1.6; x++) {
        if (x < 0 || y < 0 || x >= W || y >= H) continue;
        const d = Math.hypot(x - cx, y - cy) / rad;
        if (d < 0.7 + 0.7 * noise(x, y, 6, seed + k)) cls[y * W + x] = T.GRASS;
      }
    }
    // Distance from the coast on land (positive) and from land at sea (negative), by a two-pass
    // chamfer transform so coasts curve instead of forming diamonds.
    const toSea = chamfer(W, H, i => cls[i] === T.DEEP), toLand = chamfer(W, H, i => cls[i] !== T.DEEP);
    const coast = new Float32Array(N);
    for (let i = 0; i < N; i++) coast[i] = cls[i] === T.DEEP ? -toLand[i] : toSea[i];
    mark('coast');
    // Land cover.
    const elev = new Float32Array(N);
    for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
      const i = y * W + x, c = coast[i];
      if (c < 0) { const d = -c; cls[i] = d <= 2 && hash(x, y, 3) % 3 === 0 ? T.FOAM : d <= 7 ? T.SHALLOW : d <= 26 ? T.SEA : T.DEEP; continue }
      const e = nf1(x, y) * 0.8 + Math.min(c, 80) / 80 * 0.15;
      elev[i] = e;
      if (c <= 2 + (nf8(x, y) > 0.55 ? 2 : 0)) { cls[i] = T.SAND; continue }
      if (!protect[i] && c > 12 && nf4(x, y) > 0.70) { cls[i] = T.LAKE; continue }
      if (!protect[i] && e > 0.7) cls[i] = T.ROCK;
      else if (!protect[i] && e > 0.62) cls[i] = T.HILL_FLOOR;
      else if (nf3(x, y) > 0.6 && !protect[i]) cls[i] = T.FOREST_FLOOR;
      else if (nf6(x, y) < 0.3 && c < 14 && !protect[i]) cls[i] = T.MARSH;
      else cls[i] = nf5(x, y) > 0.5 ? T.GRASS2 : T.GRASS;
    }
    mark('cover');
    // Rivers: from high ground down the coast-distance slope to the sea.
    const rivers = [];
    for (const c of conts) {
      const cand = [];
      for (let y = c.y; y < c.y + c.h; y += 6) for (let x = c.x; x < c.x + c.w; x += 6) { const i = y * W + x; if (cls[i] === T.ROCK || cls[i] === T.HILL_FLOOR) cand.push([elev[i], i]) }
      cand.sort((a, b) => b[0] - a[0] || a[1] - b[1]);
      const sources = [];
      for (const [, i] of cand) { if (sources.every(j => Math.hypot(j % W - i % W, Math.floor(j / W) - Math.floor(i / W)) > 90)) sources.push(i); if (sources.length >= 2) break }
      for (const s of sources) {
        const path = [], onPath = new Set();
        let i = s, guard = 0;
        while (coast[i] > 0 && guard++ < 2000) {
          path.push(i); onPath.add(i);
          const x = i % W, y = Math.floor(i / W);
          let best = -1, bestScore = 1e9;
          for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
            const nx = x + dx, ny = y + dy; if (nx < 0 || ny < 0 || nx >= W || ny >= H) continue;
            const j = ny * W + nx, score = coast[j] + nf0(nx, ny) * 1.6;
            if (score < bestScore && !onPath.has(j)) { bestScore = score; best = j }
          }
          if (best < 0) break;
          i = best;
        }
        if (path.length > 30) { rivers.push(path); for (const j of path) cls[j] = T.RIVER }
      }
    }
    // Province borders where two provinces meet on land.
    for (let y = 0; y < H - 1; y++) for (let x = 0; x < W - 1; x++) {
      const i = y * W + x, a = prov[i]; if (!a || isWater(cls[i])) continue;
      const b = prov[i + 1], c = prov[i + W];
      if ((b && b !== a && !isWater(cls[i + 1])) || (c && c !== a && !isWater(cls[i + W]))) cls[i] = T.BORDER;
    }
    // Decorations on top of the land cover: mountain peaks, hills and trees on a jittered grid.
    const decor = { mountains: [], hills: [], trees: [], ships: [], monsters: [], waves: [] };
    for (let y = 8; y < H - 8; y += 9) for (let x = 6; x < W - 6; x += 11) {
      const jx = x + (hash(x, y, 51) % 6), jy = y + (hash(x, y, 52) % 5), i = jy * W + jx, c = cls[i];
      if (c === T.ROCK) decor.mountains.push({ x: jx, y: jy, big: elev[i] > 0.77 });
      else if (c === T.HILL_FLOOR && hash(x, y, 53) % 2 === 0) decor.hills.push({ x: jx, y: jy });
    }
    for (let y = 4; y < H - 4; y += 5) for (let x = 3; x < W - 3; x += 6) {
      const jx = x + (hash(x, y, 61) % 4), jy = y + (hash(x, y, 62) % 3), i = jy * W + jx;
      if (cls[i] === T.FOREST_FLOOR) decor.trees.push({ x: jx, y: jy, kind: hash(x, y, 63) % 3 });
    }
    for (let y = 10; y < H - 10; y += 22) for (let x = 10; x < W - 10; x += 30) {
      const jx = x + (hash(x, y, 71) % 14), jy = y + (hash(x, y, 72) % 10), i = jy * W + jx;
      if (cls[i] === T.DEEP && hash(x, y, 73) % 3 === 0) decor.waves.push({ x: jx, y: jy });
    }
    // A ship and a sea creature in open water far from land.
    const open = [];
    for (let y = 40; y < H - 40; y += 20) for (let x = 40; x < W - 40; x += 20) if (coast[y * W + x] < -40) open.push([x, y]);
    if (open.length) {
      const pick = k => open[hash(k, open.length, 81) % open.length];
      decor.ships.push({ x: pick(1)[0], y: pick(1)[1] }, { x: pick(5)[0], y: pick(5)[1] });
      decor.monsters.push({ x: pick(2)[0], y: pick(2)[1] });
    }
    mark('decor');
    // Roads routed over the land on a coarse grid; parallel roads share cells.
    const roads = routeRoads(cat, W, H, cls, books, decor);
    mark('roads');
    const world = { W, H, cls, prov, coast, provinces, conts, books, roads, rivers, decor, T, isWater, layout: L, ms: 0 };
    world.ms = Math.round(performance.now() - t0);
    world.times = times;
    return world;
  }

  function routeRoads(cat, W, H, cls, books, decor) {
    const S = 6, cw = Math.ceil(W / S), ch = Math.ceil(H / S), n = cw * ch, cost = new Uint16Array(n);
    for (let cy = 0; cy < ch; cy++) for (let cx = 0; cx < cw; cx++) {
      const x = Math.min(W - 1, cx * S + 3), y = Math.min(H - 1, cy * S + 3), c = cls[y * W + x];
      cost[cy * cw + cx] = c === T.DEEP ? 60 : c === T.SEA ? 40 : c === T.SHALLOW || c === T.FOAM ? 30 : c === T.LAKE ? 30 : c === T.RIVER ? 8 : c === T.ROCK ? 25 : c === T.HILL_FLOOR ? 6 : c === T.FOREST_FLOOR ? 5 : c === T.MARSH ? 6 : 3;
    }
    for (const s of books.values()) { const i = Math.floor(s.y / S) * cw + Math.floor(s.x / S); if (i >= 0 && i < n) cost[i] = 2 }
    const usable = cat.roads.filter(r => books.has(r.from) && books.has(r.to));
    const order = usable.map((r, k) => ({ r, k, same: books.get(r.from).province === books.get(r.to).province }))
      .sort((a, b) => cmp([a.same ? 0 : 1, a.r.from, a.r.to, a.k], [b.same ? 0 : 1, b.r.from, b.r.to, b.k]));
    const out = [];
    for (const { r } of order) {
      const a = books.get(r.from), b = books.get(r.to);
      const start = Math.floor(a.y / S) * cw + Math.floor(a.x / S), goal = Math.floor(b.y / S) * cw + Math.floor(b.x / S);
      const cells = search(start, goal, cost, cw, ch);
      for (const c of cells) if (cost[c] > 1 && cost[c] < 25) cost[c] = 1;
      // Pixel points along the path and water crossings (bridges for short ones, ferries else).
      const pts = cells.map(c => [(c % cw) * S + 3, Math.floor(c / cw) * S + 3]);
      pts[0] = [a.x, a.y]; if (pts.length > 1) pts[pts.length - 1] = [b.x, b.y];
      const water = cells.map(c => { const x = Math.min(W - 1, (c % cw) * S + 3), y = Math.min(H - 1, Math.floor(c / cw) * S + 3); return isWater(cls[y * W + x]) });
      const crossings = [];
      for (let i = 0; i < water.length; i++) if (water[i]) { let j = i; while (j + 1 < water.length && water[j + 1]) j++; crossings.push({ from: i, to: j, kind: j - i <= 2 ? 'bridge' : 'ferry' }); i = j }
      out.push({ road: r, from: r.from, to: r.to, kind: r.kind, why: r.why || '', pts, crossings, cross: a.province !== b.province });
    }
    return out;
  }

  // Weighted A* (3× heuristic): not always the cheapest path but fast, and deterministic.
  function search(start, goal, cost, cw, ch) {
    const n = cw * ch, g = new Float64Array(n).fill(Infinity), parent = new Int32Array(n).fill(-1), heap = new Heap();
    const gx = goal % cw, gy = Math.floor(goal / cw);
    const h = i => { const dx = Math.abs(i % cw - gx), dy = Math.abs(Math.floor(i / cw) - gy); return 3 * (10 * (dx + dy) - 6 * Math.min(dx, dy)) };
    g[start] = 0; heap.push([h(start), start]);
    while (heap.size) {
      const [f, i] = heap.pop(); if (i === goal) break; if (f > g[i] + h(i)) continue;
      const x = i % cw, y = Math.floor(i / cw);
      for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) {
        if (!dx && !dy) continue;
        const nx = x + dx, ny = y + dy; if (nx < 0 || ny < 0 || nx >= cw || ny >= ch) continue;
        const j = ny * cw + nx, step = (dx && dy ? 14 : 10) * cost[j], ng = g[i] + step;
        if (ng < g[j]) { g[j] = ng; parent[j] = i; heap.push([ng + h(j), j]) }
      }
    }
    if (g[goal] === Infinity) return [start, goal];
    const path = [goal]; while (path[path.length - 1] !== start) path.push(parent[path[path.length - 1]]);
    return path.reverse();
  }

  function chamfer(W, H, source) {
    const N = W * H, d = new Float32Array(N), INF = 1e6, D = Math.SQRT2;
    for (let i = 0; i < N; i++) d[i] = source(i) ? 0 : INF;
    for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
      const i = y * W + x; let v = d[i]; if (v === 0) continue;
      if (x > 0) v = Math.min(v, d[i - 1] + 1);
      if (y > 0) { v = Math.min(v, d[i - W] + 1); if (x > 0) v = Math.min(v, d[i - W - 1] + D); if (x < W - 1) v = Math.min(v, d[i - W + 1] + D) }
      d[i] = v;
    }
    for (let y = H - 1; y >= 0; y--) for (let x = W - 1; x >= 0; x--) {
      const i = y * W + x; let v = d[i]; if (v === 0) continue;
      if (x < W - 1) v = Math.min(v, d[i + 1] + 1);
      if (y < H - 1) { v = Math.min(v, d[i + W] + 1); if (x < W - 1) v = Math.min(v, d[i + W + 1] + D); if (x > 0) v = Math.min(v, d[i + W - 1] + D) }
      d[i] = v;
    }
    return d;
  }
  // Settlement, region and road under a map point (art pixels).
  function hit(world, x, y) {
    let book = null, best = 1e9;
    for (const s of world.books.values()) { const dx = Math.abs(s.x - x), dy = y - s.y; if (dx <= 14 && dy >= -18 && dy <= 6) { const d = dx + Math.abs(dy); if (d < best) { best = d; book = s.id } } }
    const xi = Math.floor(x), yi = Math.floor(y);
    const p = xi >= 0 && yi >= 0 && xi < world.W && yi < world.H ? world.prov[yi * world.W + xi] : 0;
    return { book, province: p ? world.provinces[p - 1].key : null };
  }
  function nearRoad(world, x, y, within = 4) {
    let found = null, best = within;
    for (const r of world.roads) for (let i = 0; i + 1 < r.pts.length; i++) {
      const [ax, ay] = r.pts[i], [bx, by] = r.pts[i + 1], dx = bx - ax, dy = by - ay, len = dx * dx + dy * dy || 1;
      const t = Math.max(0, Math.min(1, ((x - ax) * dx + (y - ay) * dy) / len)), d = Math.hypot(ax + t * dx - x, ay + t * dy - y);
      if (d < best) { best = d; found = r }
    }
    return found;
  }
  return { AREAS, TUTORIAL, generate, hit, nearRoad, T, tierOf };
})();
