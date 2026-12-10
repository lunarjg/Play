// The world: fields become provinces on continents, books become settlements, and the land around
// them is generated from deterministic noise (coastlines, beaches, lakes, rivers, mountains,
// forests). Roads are routed over the terrain. Everything is in art pixels; the view scales it.
'use strict';
MA.world = (() => {
  const { hash, strHash, field, noise, rng, cmp } = MA.util;

  // Continents (areas) and where they start before the layout settles them (sx, sy, in units of
  // about 600 art pixels). The final places come from how close the fields are; see placeWorld.
  const AREAS = [
    { key: 'foundations', en: 'Foundations', ko: '기초·논리', fields: ['set-theory', 'logic', 'category', 'general-math', 'history'], sx: -1.3, sy: -1.0 },
    { key: 'combinatorics', en: 'Combinatorics Island', ko: '조합론 섬', fields: ['combinatorics'], sx: -0.50, sy: 0.30 },
    { key: 'algebra', en: 'Algebra', ko: '대수학', fields: ['linear-algebra', 'general-algebra', 'group-theory', 'finite-groups', 'rings', 'fields', 'commutative', 'homological', 'k-theory'], sx: 0, sy: -0.85 },
    { key: 'representations', en: 'Representation Theory', ko: '표현론', fields: ['rep-finite', 'rep-general', 'rep-compact', 'alg-groups', 'quantum-alg'], sx: 1.35, sy: -0.9 },
    { key: 'analysis', en: 'Analysis', ko: '해석학', fields: ['basic-analysis', 'measure', 'complex', 'scv', 'fourier', 'functional', 'spectral', 'operator-alg', 'classical-ode', 'pde', 'dynamical', 'probability'], sx: -1.35, sy: 0.3 },
    { key: 'geometry', en: 'Geometry & Topology', ko: '기하·위상', fields: ['point-set', 'alg-top', 'geom-top', 'diff-top', 'diff-geom', 'symplectic', 'metric-geom', 'riemann-surfaces', 'alg-geom'], sx: 0.15, sy: 0.3 },
    { key: 'numbers', en: 'Number Theory', ko: '정수론', fields: ['elem-nt', 'alg-nt', 'analytic-nt', 'modular'], sx: 1.6, sy: 0.35 },
    { key: 'applied', en: 'Applied Mathematics', ko: '응용수학', fields: ['numerical', 'optimization', 'statistics', 'math-phys', 'info-theory'], sx: -1.25, sy: 1.3 },
  ];
  const TUTORIAL = { key: 'tutorial', en: 'Tutorial Island', ko: '튜토리얼 섬', fields: [], sx: -0.1, sy: 1.35 };
  const L = { cellW: 60, margin: 240 };

  // Terrain classes (indices into the palettes in art.js).
  const T = { DEEP: 0, SEA: 1, SHALLOW: 2, FOAM: 3, SAND: 4, GRASS: 5, GRASS2: 6, FOREST_FLOOR: 7, HILL_FLOOR: 8, ROCK: 9, LAKE: 10, RIVER: 11, BORDER: 12, MARSH: 13 };
  const isWater = c => c <= T.FOAM || c === T.LAKE || c === T.RIVER;

  const tierOf = b => !b.scored ? 0 : b.totalXP < 300 ? 1 : b.totalXP < 600 ? 2 : b.totalXP < 1000 ? 3 : 4;

  // How close two fields are, for placing them on the map: weights 1–4, hand-made from how the
  // subjects lean on each other. Roads between books of two fields, and books listed under two
  // fields, add to these.
  const NEAR = `
    set-theory logic 3; logic category 1; set-theory point-set 2; set-theory general-algebra 1;
    category homological 3; category alg-top 2; category alg-geom 1.5; category quantum-alg 1.5;
    combinatorics discrete 3; combinatorics finite-groups 1; combinatorics probability 1.5;
    combinatorics info-theory 1; combinatorics elem-nt 1; history general-math 2; general-math calculus 1;
    linear-algebra general-algebra 2; linear-algebra numerical 2; linear-algebra functional 1.5;
    linear-algebra rep-finite 1.5; group-theory finite-groups 3; group-theory rep-finite 2;
    group-theory geom-top 2; group-theory alg-top 1.5; rings commutative 3; rings general-algebra 2;
    rings quantum-alg 1; fields alg-nt 3; fields general-algebra 2; commutative alg-geom 4;
    commutative homological 2; homological k-theory 2; k-theory alg-top 3; k-theory operator-alg 2;
    finite-groups rep-finite 3;
    rep-finite rep-general 2; rep-general rep-compact 2; rep-compact diff-geom 1.5; rep-compact fourier 2;
    rep-general alg-groups 2; alg-groups alg-geom 2.5; quantum-alg math-phys 2.5; rep-general modular 2;
    alg-groups modular 1;
    basic-analysis measure 3; measure probability 3; measure functional 2; measure fourier 2;
    complex scv 2; complex riemann-surfaces 4; complex analytic-nt 3; fourier analytic-nt 1.5;
    fourier pde 2; functional spectral 3; functional operator-alg 3; functional pde 3;
    spectral math-phys 2.5; spectral pde 2; classical-ode dynamical 3; classical-ode pde 2;
    dynamical symplectic 2; dynamical probability 1; pde diff-geom 2; pde numerical 2.5; pde math-phys 2;
    probability statistics 3; probability info-theory 2; operator-alg math-phys 1.5;
    basic-analysis point-set 2; basic-analysis metric-geom 1; basic-analysis complex 2;
    point-set alg-top 2; alg-top diff-top 3; alg-top geom-top 3; diff-top diff-geom 3; diff-top geom-top 2;
    diff-geom symplectic 3; diff-geom riemann-surfaces 2; diff-geom metric-geom 2.5; diff-geom math-phys 2;
    metric-geom geom-top 2; riemann-surfaces alg-geom 3; symplectic math-phys 2.5; alg-geom alg-nt 2.5;
    alg-geom modular 1.5;
    elem-nt alg-nt 3; elem-nt analytic-nt 3; alg-nt modular 3; analytic-nt modular 2;
    numerical optimization 3; optimization statistics 2; statistics info-theory 2; math-phys numerical 1;
    optimization functional 1.5;
    calculus basic-analysis 3; calculus linear-algebra 1.5; calculus ode 2; proofs set-theory 2; proofs logic 1.5;
    discrete combinatorics 3; ode classical-ode 3; prob-intro probability 3; prob-intro statistics 2`;

  function affinity(cat, keys) {
    const A = new Map(), add = (a, b, w) => {
      if (!a || !b || a === b || !keys.has(a) || !keys.has(b)) return;
      const k = a < b ? a + '|' + b : b + '|' + a; A.set(k, (A.get(k) || 0) + w);
    };
    for (const part of NEAR.split(';')) { const [a, b, w] = part.trim().split(/\s+/); add(a, b, +w) }
    const prim = new Map(cat.books.map(b => [b.id, b.primary]));
    for (const r of cat.roads) add(prim.get(r.from), prim.get(r.to), r.kind === 'bridge' ? 0.6 : 0.4);
    for (const b of cat.books) for (const o of (b.categories || []).slice(1)) add(b.primary, o, 0.3);
    return A;
  }

  // Larger disks reserve more of a field for a book. Count chapters, their combined XP and
  // curriculum connections, with diminishing returns so a single hub cannot swallow a field.
  const ERA_SCALE = { ancient: 1.30, 'early-modern': 1.20, c19: 1.12, 'belle-epoque': 1.06, 'mid-c20': 1 };
  function roadWeights(roads) {
    const weights = new Map();
    for (const r of roads) {
      weights.set(r.from, (weights.get(r.from) || 0) + (r.kind === 'prereq' ? 2 : 1));
      weights.set(r.to, (weights.get(r.to) || 0) + 0.5);
    }
    return weights;
  }

  function packProvince(key, area, era, order, weights, books) {
    const scale = ERA_SCALE[era] || 1, rand = rng(strHash(key));
    const stretch = 1.03 + rand() * 0.22, angle = rand() * Math.PI * 2;
    const sites = [];
    for (const b of order) {
      const radius = scale * 0.90 * Math.sqrt(250 + 72 * Math.sqrt(b.stages.length)
        + 10 * Math.sqrt(b.totalXP) + 98 * Math.sqrt(weights.get(b.id) || 0));
      // Place each disk against an existing disk in the most compact free position.
      // Different search angles keep the settlements off a grid.
      let best = null, score = Infinity;
      for (const other of sites) {
        const separation = radius + other.radius + 2;
        for (let k = 0; k < 20; k++) {
          const theta = angle + sites.length * 2.39996 + k * Math.PI / 10;
          const x = other.x + Math.cos(theta) * separation, y = other.y + Math.sin(theta) * separation;
          const d = x * x + y * y;
          if (d >= score || sites.some(s => (s.x - x) ** 2 + (s.y - y) ** 2 < (s.radius + radius) ** 2)) continue;
          best = { x, y }; score = d;
        }
      }
      if (!best) best = { x: sites.length ? Math.max(...sites.map(s => s.x + s.radius)) + radius + 2 : 0, y: 0 };
      const site = { ...best, id: b.id, province: key, tier: tierOf(b), radius };
      sites.push(site); books.set(b.id, site);
    }
    // Centre on the packed disks. The ellipse is used only for spacing and camera framing.
    const cx = sites.length ? sites.reduce((sum, s) => sum + s.x, 0) / sites.length : 0;
    const cy = sites.length ? sites.reduce((sum, s) => sum + s.y, 0) / sites.length : 0;
    let extent = 32 * scale;
    for (const s of sites) {
      s.x -= cx; s.y -= cy;
      extent = Math.max(extent, Math.hypot(s.x, s.y) + s.radius + 5);
      s.x *= stretch;
    }
    return { key, area, era, w: Math.ceil(2 * extent * stretch), h: Math.ceil(2 * extent),
      books: order.map(b => b.id), x: 0, y: 0 };
  }

  // Place provinces like a world map: provinces of a continent cling together, related fields pull
  // towards each other (across seas too, so a field that bridges two continents ends up on the
  // facing coast), and the sea between two continents is narrow when they share much and wide when
  // they share little. A small deterministic force layout with free-angle separation of the fields’ elliptical envelopes.
  function placeWorld(cat, areas, provinces) {
    const keys = new Set(provinces.map(p => p.key)), idx = new Map(provinces.map((p, i) => [p.key, i]));
    const pairs = [...affinity(cat, keys)].map(([k, w]) => { const [a, b] = k.split('|'); return [idx.get(a), idx.get(b), w] });
    const used = areas.filter(a => provinces.some(p => p.area === a.key)), ci = new Map(used.map((a, i) => [a.key, i])), nC = used.length;
    const CA = Array.from({ length: nC }, () => new Float64Array(nC));
    for (const [i, j, w] of pairs) { const a = ci.get(provinces[i].area), b = ci.get(provinces[j].area); if (a !== b) { CA[a][b] += w; CA[b][a] += w } }
    const sea = (a, b) => a === b ? 0 : CA[a][b] >= 6 ? 120 : CA[a][b] >= 3 ? 150 : CA[a][b] >= 1 ? 190 : 250;
    const P = provinces.map(p => ({ x: 0, y: 0, hw: p.w / 2, hh: p.h / 2, c: ci.get(p.area) }));
    const UX = 840, UY = 520;
    used.forEach((a, c) => {
      const mine = P.filter(q => q.c === c);
      mine.forEach((q, k) => { const r = 40 * Math.sqrt(k), t = k * 2.39996; q.x = a.sx * UX + r * Math.cos(t); q.y = a.sy * UY + r * Math.sin(t) });
    });
    const n = P.length, cx = new Float64Array(nC), cy = new Float64Array(nC), cr = new Float64Array(nC);
    const centres = () => {
      cx.fill(0); cy.fill(0); cr.fill(0); const cnt = new Float64Array(nC);
      for (const q of P) { cx[q.c] += q.x; cy[q.c] += q.y; cnt[q.c]++; cr[q.c] += 4 * q.hw * q.hh }
      for (let c = 0; c < nC; c++) { cx[c] /= cnt[c]; cy[c] /= cnt[c]; cr[c] = Math.sqrt(cr[c] / Math.PI) * 1.15 }
    };
    const separate = () => {
      for (let i = 0; i < n; i++) for (let j = i + 1; j < n; j++) {
        const a = P[i], b = P[j], g = sea(a.c, b.c), dx = b.x - a.x, dy = b.y - a.y;
        const distance = Math.hypot(dx, dy) || 1, nx = dx / distance, ny = dy / distance;
        const gap = Math.hypot(nx * a.hw, ny * a.hh) + Math.hypot(nx * b.hw, ny * b.hh) + g - distance;
        if (gap <= 0) continue;
        a.x -= nx * gap / 2; a.y -= ny * gap / 2;
        b.x += nx * gap / 2; b.y += ny * gap / 2;
      }
    };
    const N = 420;
    for (let it = 0; it < N; it++) {
      const heat = 1 - it / N;
      centres();
      const fx = new Float64Array(n), fy = new Float64Array(n);
      // Related fields pull together; less so across a sea, so continents keep their shape.
      for (const [i, j, w] of pairs) {
        const a = P[i], b = P[j], dx = b.x - a.x, dy = b.y - a.y, d = Math.hypot(dx, dy) || 1;
        const rest = Math.max(a.hw + b.hw, a.hh + b.hh) + sea(a.c, b.c), k = (a.c === b.c ? 0.012 : 0.0045) * w;
        if (d <= rest) continue;
        const f = Math.min(30, k * (d - rest)) / d;
        fx[i] += dx * f; fy[i] += dy * f; fx[j] -= dx * f; fy[j] -= dy * f;
      }
      // Each province clings to its continent, and each continent stays near its place on the globe.
      for (let i = 0; i < n; i++) {
        const q = P[i], a = used[q.c];
        fx[i] += (cx[q.c] - q.x) * 0.07 + (a.sx * UX - cx[q.c]) * 0.03; fy[i] += (cy[q.c] - q.y) * 0.07 + (a.sy * UY - cy[q.c]) * 0.03;
      }
      // Continents that share little keep open ocean between them.
      for (let a = 0; a < nC; a++) for (let b = a + 1; b < nC; b++) {
        const want = cr[a] + cr[b] + sea(a, b) * (CA[a][b] >= 3 ? 0.4 : 1.2), dx = cx[b] - cx[a], dy = cy[b] - cy[a], d = Math.hypot(dx, dy) || 1;
        if (d >= want) continue;
        const f = Math.min(20, (want - d) * 0.05) / d;
        for (let i = 0; i < n; i++) { if (P[i].c === a) { fx[i] -= dx * f; fy[i] -= dy * f } else if (P[i].c === b) { fx[i] += dx * f; fy[i] += dy * f } }
      }
      for (let i = 0; i < n; i++) { P[i].x += fx[i] * (0.3 + heat); P[i].y += fy[i] * (0.3 + heat) }
      separate(); separate();
    }
    for (let k = 0; k < 60; k++) separate();
    P.forEach((q, i) => { provinces[i].x = q.x - q.hw; provinces[i].y = q.y - q.hh });
    return used.map(a => ({ ...a, provinces: provinces.filter(p => p.area === a.key) }));
  }

  function layoutProvinces(cat) {
    const areas = AREAS.map(a => ({ ...a, fields: a.fields.filter(k => cat.catByKey.has(k)) }));
    const placed = new Set(areas.flatMap(a => a.fields));
    // Tutorial fields (and any field no area lists) form the Tutorial Island, open from the start.
    const tutorial = { ...TUTORIAL, fields: cat.categories.filter(k => k.tutorial).map(k => k.key).concat(cat.categories.map(k => k.key).filter(k => !placed.has(k) && !cat.catByKey.get(k).tutorial)) };
    if (tutorial.fields.length) areas.push(tutorial);
    const provinces = [], books = new Map(), weights = roadWeights(cat.roads);
    for (const area of areas) {
      for (const key of area.fields) {
        const settled = cat.books.filter(b => b.primary === key);
        const ids = new Set(settled.map(b => b.id));
        // Foundational books settle first and anchor the field.
        const depth = new Map(settled.map(b => [b.id, 0]));
        const inner = cat.roads.filter(r => r.kind !== 'bridge' && ids.has(r.from) && ids.has(r.to));
        for (let i = 0; i < settled.length; i++) {
          let changed = false;
          for (const r of inner) { const d = Math.min(depth.get(r.from) + 1, settled.length); if (depth.get(r.to) < d) { depth.set(r.to, d); changed = true } }
          if (!changed) break;
        }
        const order = settled.slice().sort((a, b) => cmp([depth.get(a.id), a.totalXP, a.id], [depth.get(b.id), b.totalXP, b.id]));
        provinces.push(packProvince(key, area.key, cat.eraOf(key)?.key, order, weights, books));
      }
    }
    const conts = placeWorld(cat, areas, provinces);
    const xs = provinces.map(p => p.x), ys = provinces.map(p => p.y);
    const minX = Math.min(...xs), minY = Math.min(...ys);
    for (const p of provinces) { p.x = Math.round(p.x - minX + L.margin); p.y = Math.round(p.y - minY + L.margin) }
    const W = Math.max(...provinces.map(p => p.x + p.w)) + L.margin, H = Math.max(...provinces.map(p => p.y + p.h)) + L.margin;
    for (const c of conts) {
      c.x = Math.min(...c.provinces.map(p => p.x)); c.y = Math.min(...c.provinces.map(p => p.y));
      c.w = Math.max(...c.provinces.map(p => p.x + p.w)) - c.x; c.h = Math.max(...c.provinces.map(p => p.y + p.h)) - c.y;
    }
    // Where each continent's title goes (art pixels, centre of the title): above it, below it or
    // wherever the title, roughly sized for the whole-map view, covers less land.
    const TH = 170, boxes = provinces.map(p => [p.x - 50, p.y - 50, p.x + p.w + 50, p.y + p.h + 50, 1]);
    let TW = 600;
    const cover = (x, y) => boxes.reduce((s, [x0, y0, x1, y1, k]) => s + k * Math.max(0, Math.min(x1, x + TW / 2) - Math.max(x0, x - TW / 2)) * Math.max(0, Math.min(y1, y + TH / 2) - Math.max(y0, y - TH / 2)), 0);
    for (const c of conts) {
      TW = Math.max(500, 42 * c.en.length); // the spaced English line, at whole-map zoom
      const mx = c.x + c.w / 2, top = c.y - TH / 2 - 30, bottom = c.y + c.h + TH / 2 + 30, side = Math.min(TW / 2, c.w / 2);
      const cand = [[mx, top], [mx, bottom], [mx - side, top], [mx + side, top], [mx - side, bottom], [mx + side, bottom]];
      let best = cand[0], bestS = Infinity;
      cand.forEach(([x, y], k) => { const sc = cover(x, y) + k * 2000; if (sc < bestS) { bestS = sc; best = [x, y] } });
      c.label = { x: Math.round(best[0]), y: Math.round(best[1]) };
      // Later titles keep well clear of this one.
      boxes.push([best[0] - TW / 2 - 80, best[1] - TH / 2 - 50, best[0] + TW / 2 + 80, best[1] + TH / 2 + 50, 20]);
    }
    for (const p of provinces) {
      for (const id of p.books) {
        const s = books.get(id);
        s.x = Math.round(p.x + p.w / 2 + s.x);
        s.y = Math.round(p.y + p.h / 2 + s.y);
      }
    }
    return { W: Math.round(W), H: Math.round(H), provinces, conts, books };
  }

  function drawLand(W, H, provinces, conts, books, cls, prov, broadNoise, fineNoise) {
    const depth = new Float32Array(W * H).fill(-Infinity);
    const index = new Map(provinces.map((p, i) => [p.key, i + 1]));
    const reach = 22;
    function lobe(cx, cy, rx, ry, owner) {
      const left = Math.max(0, Math.floor(cx - rx - reach)), right = Math.min(W - 1, Math.ceil(cx + rx + reach));
      const top = Math.max(0, Math.floor(cy - ry - reach)), bottom = Math.min(H - 1, Math.ceil(cy + ry + reach));
      const r = Math.min(rx, ry);
      for (let y = top; y <= bottom; y++) {
        const dy2 = ((y - cy) / ry) ** 2;
        for (let x = left; x <= right; x++) {
          const i = y * W + x, d = (1 - Math.sqrt(((x - cx) / rx) ** 2 + dy2)) * r;
          if (d > depth[i]) { depth[i] = d; prov[i] = owner }
        }
      }
    }

    // Join neighbouring headlands so each continent has a continuous interior. The empty
    // diameter-circle rule retains a connected skeleton without filling every bay with land.
    for (const c of conts) {
      const centres = c.provinces.map(p => ({ x: p.x + p.w / 2, y: p.y + p.h / 2,
        radius: Math.min(p.w, p.h) / 2, owner: index.get(p.key) }));
      for (let i = 0; i < centres.length; i++) for (let j = i + 1; j < centres.length; j++) {
        const a = centres[i], b = centres[j], dx = b.x - a.x, dy = b.y - a.y, len = Math.hypot(dx, dy);
        if (centres.some(k => k !== a && k !== b && (k.x - a.x) * (k.x - b.x) + (k.y - a.y) * (k.y - b.y) < 0)) continue;
        const breadth = Math.max(23, Math.min(a.radius, b.radius) * 0.63);
        const sections = Math.ceil(len / (breadth * 0.5));
        const bend = (hash(a.owner, b.owner, 53) % 2 ? 1 : -1) * Math.min(len * 0.09, breadth);
        for (let k = 0; k <= sections; k++) {
          const t = k / sections, bow = Math.sin(Math.PI * t) * bend;
          lobe(a.x + dx * t - dy / len * bow, a.y + dy * t + dx / len * bow,
            breadth, breadth, t < a.radius / (a.radius + b.radius) ? a.owner : b.owner);
        }
      }
    }
    for (const p of provinces) {
      const owner = index.get(p.key), cx = p.x + p.w / 2, cy = p.y + p.h / 2;
      lobe(cx, cy, p.w * 0.35, p.h * 0.35, owner);
      for (const id of p.books) {
        const s = books.get(id);
        lobe(s.x, s.y, s.radius * 1.24, s.radius * 1.16, owner);
      }
    }
    // Only the narrow coastal band needs noise. Broad inlets and fine shoreline detail use
    // different wavelengths; province interiors stay solid even on a rough coast.
    for (let i = 0; i < depth.length; i++) {
      const d = depth[i];
      if (d >= reach || (d > -reach && d > (broadNoise(i % W, Math.floor(i / W)) - 0.5) * 32
        + (fineNoise(i % W, Math.floor(i / W)) - 0.5) * 9)) cls[i] = T.GRASS;
    }

    // A ring of neighbouring provinces can surround a triangular gap between their disks.
    // Keep only water reachable from the ocean. Lakes are placed by the terrain pass below.
    const stack = [0];
    while (stack.length) {
      const i = stack.pop();
      if (cls[i] !== T.DEEP) continue;
      const row = i - i % W;
      let left = i, right = i;
      while (left > row && cls[left - 1] === T.DEEP) left--;
      while (right < row + W - 1 && cls[right + 1] === T.DEEP) right++;
      cls.fill(T.SEA, left, right + 1);
      for (const offset of [-W, W]) {
        if (row + offset < 0 || row + offset >= cls.length) continue;
        for (let j = left + offset; j <= right + offset; j++) {
          if (cls[j] === T.DEEP && (j === left + offset || cls[j - 1] !== T.DEEP)) stack.push(j);
        }
      }
    }
    const fields = provinces.map(p => ({ cx: p.x + p.w / 2, cy: p.y + p.h / 2, r: Math.min(p.w, p.h) / 2 }));
    for (const p of provinces) p.bounds = { left: W, top: H, right: 0, bottom: 0 };
    for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
      const i = y * W + x;
      if (cls[i] === T.SEA) { cls[i] = T.DEEP; prov[i] = 0; continue }
      if (cls[i] === T.DEEP) {
        cls[i] = T.GRASS;
        if (!prov[i]) {
          let best = Infinity;
          for (let j = 0; j < fields.length; j++) {
            const f = fields[j], d = Math.hypot(x - f.cx, y - f.cy) - f.r;
            if (d < best) { best = d; prov[i] = j + 1 }
          }
        }
      }
      const b = provinces[prov[i] - 1].bounds;
      b.left = Math.min(b.left, x); b.right = Math.max(b.right, x);
      b.top = Math.min(b.top, y); b.bottom = y;
    }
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
    drawLand(W, H, provinces, conts, books, cls, prov, nf7, nf2);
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
            if (score < bestScore && !protect[j] && !onPath.has(j)) { bestScore = score; best = j }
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

  // Weighted A* (3× heuristic): not always the cheapest path but fast, and deterministic. The
  // buffers are shared between searches (a stamp marks which cells this search has touched) and
  // the open list is a binary heap over typed arrays, ordered by (f, cell) as before.
  let buf = null;
  function search(start, goal, cost, cw, ch) {
    const n = cw * ch;
    if (!buf || buf.n !== n) buf = { n, g: new Float64Array(n), parent: new Int32Array(n), seen: new Uint32Array(n), stamp: 0, hf: new Float64Array(1024), hi: new Int32Array(1024) };
    const B = buf, g = B.g, parent = B.parent, seen = B.seen, stamp = ++B.stamp;
    let hf = B.hf, hi = B.hi, size = 0;
    const less = (i, j) => hf[i] < hf[j] || (hf[i] === hf[j] && hi[i] < hi[j]);
    const swap = (i, j) => { const f = hf[i], k = hi[i]; hf[i] = hf[j]; hi[i] = hi[j]; hf[j] = f; hi[j] = k };
    const push = (f, i) => {
      if (size === hf.length) { const nf = new Float64Array(size * 2), ni = new Int32Array(size * 2); nf.set(hf); ni.set(hi); B.hf = hf = nf; B.hi = hi = ni }
      hf[size] = f; hi[size] = i; let k = size++;
      while (k > 0) { const up = (k - 1) >> 1; if (!less(k, up)) break; swap(k, up); k = up }
    };
    const pop = () => {
      size--; swap(0, size); let k = 0;
      for (;;) { const l = 2 * k + 1, r = l + 1; let m = k; if (l < size && less(l, m)) m = l; if (r < size && less(r, m)) m = r; if (m === k) break; swap(k, m); k = m }
      return size;
    };
    const G = i => seen[i] === stamp ? g[i] : Infinity;
    const gx = goal % cw, gy = Math.floor(goal / cw);
    const h = i => { const dx = Math.abs(i % cw - gx), dy = Math.abs(Math.floor(i / cw) - gy); return 3 * (10 * (dx + dy) - 6 * Math.min(dx, dy)) };
    seen[start] = stamp; g[start] = 0; parent[start] = -1; push(h(start), start);
    while (size) {
      const at = pop(), f = hf[at], i = hi[at]; if (i === goal) break; if (f > G(i) + h(i)) continue;
      const x = i % cw, y = Math.floor(i / cw), gi = g[i];
      for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) {
        if (!dx && !dy) continue;
        const nx = x + dx, ny = y + dy; if (nx < 0 || ny < 0 || nx >= cw || ny >= ch) continue;
        const j = ny * cw + nx, ng = gi + (dx && dy ? 14 : 10) * cost[j];
        if (ng < G(j)) { seen[j] = stamp; g[j] = ng; parent[j] = i; push(ng + h(j), j) }
      }
    }
    if (G(goal) === Infinity) return [start, goal];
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
