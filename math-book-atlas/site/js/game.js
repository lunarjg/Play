// Game rules: the catalog, saved progress, XP and levels, field unlocks, quests and suggestions.
// Pure functions over plain data; the page keeps progress in localStorage.
'use strict';
MA.game = (() => {
  const { sum, cmp } = MA.util;
  const ROAD_KINDS = ['prereq', 'next', 'bridge'];
  const STORE_KEY = 'math-atlas-progress-v1';
  const QUEST_KINDS = ['quest', 'tutorial', 'rank', 'field'];
  const ACHIEVED = { quest: '도전 과제 달성: ', tutorial: '튜토리얼 완료: ', rank: '등급 달성: ', field: '칭호 획득: ' };

  // ---- catalog ----
  function prepare(raw) {
    const books = raw.books.map(b => {
      const stages = (b.stages || []).slice().sort((x, y) => x.n - y.n);
      return { ...b, stages, totalXP: sum(stages.map(s => s.xp)), scored: stages.length > 0, primary: (b.categories || [])[0] || null };
    });
    const byId = new Map(books.map(b => [b.id, b]));
    const categories = raw.categories.slice(), catByKey = new Map(categories.map(k => [k.key, k]));
    const eras = new Map((raw.eras || []).map(e => [e.key, e]));
    const seen = new Set();
    const roads = (raw.roads || []).filter(r => r && byId.has(r.from) && byId.has(r.to) && r.from !== r.to && ROAD_KINDS.includes(r.kind)
      && !seen.has(r.from + '>' + r.to + '>' + r.kind) && seen.add(r.from + '>' + r.to + '>' + r.kind));
    const eraOf = key => { const k = catByKey.get(key); return k && k.era ? eras.get(k.era) || null : null };
    return { raw, version: raw.version, books, byId, categories, catByKey, eras, eraOf, roads, unlocks: raw.unlocks || [], quests: raw.quests || [] };
  }

  // ---- progress ----
  const empty = () => ({ format: 'math-atlas-progress', version: 1, cleared: {}, started: {}, announced: null, title: null, warned: [], tutorial: null, last: null });
  function validProgress(p) {
    if (!p || typeof p !== 'object' || p.format !== 'math-atlas-progress' || p.version !== 1) return false;
    if (!p.cleared || typeof p.cleared !== 'object' || Array.isArray(p.cleared)) return false;
    for (const [id, stages] of Object.entries(p.cleared)) {
      if (typeof id !== 'string' || !stages || typeof stages !== 'object' || Array.isArray(stages)) return false;
      for (const [n, xp] of Object.entries(stages)) if (!/^\d+$/.test(n) || !Number.isInteger(xp) || xp < 0 || xp > 100000) return false;
    }
    if (p.started && (typeof p.started !== 'object' || Array.isArray(p.started))) return false;
    if (p.announced != null && (!Array.isArray(p.announced) || !p.announced.every(x => typeof x === 'string'))) return false;
    if (p.title != null && typeof p.title !== 'string') return false;
    if (p.tutorial != null && p.tutorial !== 'skipped') return false;
    if (p.last != null && typeof p.last !== 'string') return false;
    if (p.profile != null && (typeof p.profile !== 'object' || Array.isArray(p.profile))) return false;
    if (p.friends != null && !Array.isArray(p.friends)) return false;
    if (p.showFriends != null && (typeof p.showFriends !== 'object' || Array.isArray(p.showFriends))) return false;
    return true;
  }
  function normalize(p) { return { ...empty(), ...p, started: p.started || {}, warned: Array.isArray(p.warned) ? p.warned.filter(x => typeof x === 'string') : [], tutorial: p.tutorial === 'skipped' ? 'skipped' : null } }
  function load(storage = window.localStorage) {
    try { const p = JSON.parse(storage.getItem(STORE_KEY)); return validProgress(p) ? normalize(p) : empty() } catch { return empty() }
  }
  function save(p, storage = window.localStorage) { storage.setItem(STORE_KEY, JSON.stringify(p)) }
  // Clearing a stage locks its XP at the catalog value of that moment; clearing twice earns once.
  function clearStage(p, book, n, on = true) {
    const next = structuredClone(p), stages = next.cleared[book.id] || {};
    const stage = book.stages.find(s => s.n === n);
    if (!stage) return next;
    if (on) { if (!(n in stages)) stages[n] = stage.xp } else delete stages[n];
    if (Object.keys(stages).length) next.cleared[book.id] = stages; else delete next.cleared[book.id];
    next.started[book.id] = true; next.last = book.id;
    return next;
  }
  function start(p, book) { const next = structuredClone(p); next.started[book.id] = true; next.last = book.id; return next }

  // Level 1 begins at 0, level 2 at 100 and level 3 at 250 XP (as in the planner app).
  const threshold = level => { const n = level - 1; return 100 * n + 25 * n * (n - 1) };
  function level(total) {
    const n = Math.floor((Math.sqrt(5625 + 100 * total) - 75) / 50) + 1;
    return { level: n, within: total - threshold(n), needed: threshold(n + 1) - threshold(n), total };
  }

  // ---- summary: books, fields, roads and suggestions ----
  function summarize(cat, p) {
    const books = new Map();
    let xp = 0;
    for (const b of cat.books) {
      const got = p.cleared[b.id] || {};
      const done = b.stages.filter(s => s.n in got).length, earned = sum(Object.values(got));
      const status = b.scored && done === b.stages.length ? 'cleared' : done > 0 || p.started[b.id] ? 'in-progress' : 'unexplored';
      const next = status === 'cleared' ? null : b.stages.find(s => !(s.n in got)) || null;
      books.set(b.id, { id: b.id, title: b.title, author: b.author || '', edition: b.edition || '', categories: b.categories || [], primary: b.primary,
        chapters: b.stages.length, totalXP: b.totalXP, scored: b.scored, inCatalog: true, status, done, earnedXP: earned, next, book: b });
      xp += earned;
    }
    const roads = cat.roads.map(r => ({ ...r, ahead: books.get(r.from).status === 'cleared' && books.get(r.to).status === 'unexplored' && books.get(r.to).scored }));
    const kindRank = { prereq: 0, next: 1, bridge: 2 };
    const regions = cat.categories.map(k => {
      const r = { key: k.key, ko: k.ko, en: k.en, era: cat.eraOf(k.key), origin: k.origin || '', members: [], settled: [], inProgress: 0, cleared: 0, unexplored: 0, scored: 0, xp: 0, progress: 0, suggestions: [], suggestedByRoad: false };
      let chapters = 0, finished = 0;
      for (const b of books.values()) {
        if (!b.categories.includes(k.key)) continue;
        r.members.push(b.id);
        if (b.primary === k.key) { r.settled.push(b.id); r.xp += b.earnedXP }
        r[b.status === 'cleared' ? 'cleared' : b.status === 'in-progress' ? 'inProgress' : 'unexplored']++;
        if (b.scored) { r.scored++; chapters += b.chapters; finished += b.done }
      }
      r.progress = chapters ? finished / chapters : 0;
      const open = r.members.filter(id => books.get(id).status === 'unexplored' && books.get(id).scored);
      const by = new Map();
      for (const road of roads) if (road.ahead && open.includes(road.to)) by.set(road.to, Math.min(by.has(road.to) ? by.get(road.to) : 9, kindRank[road.kind]));
      if (by.size) { r.suggestedByRoad = true; r.suggestions = [...by.keys()].sort((a, b) => cmp([by.get(a), books.get(a).totalXP, a], [by.get(b), books.get(b).totalXP, b])).slice(0, 3) }
      else {
        const blocked = id => roads.some(x => x.kind === 'prereq' && x.to === id && books.get(x.from).status !== 'cleared') ? 1 : 0;
        r.suggestions = open.slice().sort((a, b) => cmp([blocked(a), books.get(a).totalXP, a], [blocked(b), books.get(b).totalXP, b])).slice(0, 3);
      }
      return r;
    });
    const map = { books, roads, regions, region: key => regions.find(r => r.key === key), xp, level: level(xp) };
    map.game = progression(map, cat, MA.friends ? MA.friends.social(p, map) : []);
    return map;
  }

  // ---- unlocks and quests (soft locks: never block study) ----
  function atomOf(a) {
    if (!a || typeof a !== 'object' || Array.isArray(a)) return { kind: 'unknown' };
    const keys = Object.keys(a).sort().join(','), int = v => Number.isInteger(v) && v >= 0, text = v => typeof v === 'string';
    if (keys === 'field,xp' && text(a.field) && int(a.xp)) return { kind: 'field', field: a.field, n: a.xp };
    if (keys === 'book' && text(a.book)) return { kind: 'book', book: a.book };
    if (keys === 'regions' && int(a.regions)) return { kind: 'regions', n: a.regions };
    if (keys === 'any' && int(a.any)) return { kind: 'any', n: a.any };
    if (keys === 'xp' && int(a.xp)) return { kind: 'total', n: a.xp };
    return { kind: 'unknown' };
  }
  function groupsOf(req) {
    if (req === undefined) return [];
    if (!Array.isArray(req) || !req.every(Array.isArray)) return [[{ kind: 'unknown' }]];
    return req.map(g => g.map(atomOf));
  }
  function progression(map, cat, extra = []) {
    const names = new Map(cat.categories.map(k => [k.key, k.ko]));
    const xp = new Map(map.regions.map(r => [r.key, r.xp])), visited = map.regions.filter(r => r.xp > 0).length;
    const best = Math.max(0, ...map.regions.map(r => r.xp)), total = sum(map.regions.map(r => r.xp));
    const atom = (a, have, need, met, label) => ({ atom: a, have, need, met, label, remaining: met ? 0 : need <= 0 ? 1 : Math.max(0, Math.min(1, 1 - have / need)), text: label + ' (' + Math.min(have, need) + '/' + need + ')' });
    const evaluate = a => {
      if (a.kind === 'field') { if (!names.has(a.field)) return atom(a, 0, Math.max(1, a.n), false, '알 수 없는 분야 ' + a.n + ' XP'); const have = xp.get(a.field) || 0; return atom(a, have, a.n, have >= a.n, names.get(a.field) + ' ' + a.n + ' XP') }
      if (a.kind === 'book') { const b = map.books.get(a.book); if (!b) return atom(a, 0, 1, false, '알 수 없는 책 완주'); const need = Math.max(1, b.chapters); return atom(a, b.status === 'cleared' ? need : Math.min(b.done, need), need, b.status === 'cleared', '『' + b.title + '』 완주') }
      if (a.kind === 'regions') return atom(a, visited, a.n, visited >= a.n, a.n + '개 분야에서 XP');
      if (a.kind === 'any') return atom(a, best, a.n, best >= a.n, '한 분야에서 ' + a.n + ' XP');
      if (a.kind === 'total') return atom(a, total, a.n, total >= a.n, '총 ' + a.n + ' XP');
      return atom(a, 0, 1, false, '알 수 없는 조건');
    };
    const requirement = req => {
      const groups = groupsOf(req).map(g => g.map(evaluate));
      return { groups, met: groups.every(g => g.some(x => x.met)), remaining: groups.length ? sum(groups.map(g => g.length ? Math.min(...g.map(x => x.remaining)) : 1)) / groups.length : 0,
        text: groups.filter(g => !g.some(x => x.met)).map(g => g.map(x => x.text).join(' 또는 ')).join(' · ') };
    };
    const rules = new Map();
    for (const u of cat.unlocks) { const f = u && typeof u.field === 'string' ? u.field : ''; if (names.has(f) && !rules.has(f)) rules.set(f, u) }
    const fields = new Map();
    for (const r of map.regions) {
      const rule = rules.get(r.key), req = requirement(rule ? rule.requires : []);
      fields.set(r.key, { key: r.key, state: req.groups.length === 0 ? 'open' : req.met ? 'unlocked' : 'locked', requirement: req, why: rule && typeof rule.why === 'string' ? rule.why : '' });
    }
    const quests = [], seen = new Set();
    for (const q of cat.quests) {
      const id = q && typeof q.id === 'string' ? q.id : ''; if (!id || seen.has(id)) continue; seen.add(id);
      const r = requirement(q.requires);
      const kind = QUEST_KINDS.includes(q.kind) ? q.kind : 'quest';
      quests.push({ id, kind, name: typeof q.name === 'string' ? q.name : id, title: typeof q.title === 'string' ? q.title : '', why: typeof q.why === 'string' ? q.why : '', requirement: r, done: r.met,
        step: Number.isInteger(q.step) ? q.step : null, field: typeof q.field === 'string' ? q.field : null, level: Number.isInteger(q.level) ? q.level : null });
    }
    quests.push(...extra);
    const state = k => fields.get(k)?.state || 'open';
    const order = map.regions.map(r => r.key), challenges = [];
    const lockedKeys = order.filter(k => state(k) === 'locked');
    if (lockedKeys.length) {
      const closest = lockedKeys.reduce((a, b) => cmp([fields.get(b).requirement.remaining, b], [fields.get(a).requirement.remaining, a]) < 0 ? b : a);
      challenges.push({ field: closest, reason: 'closest', starter: starter(closest, map) });
    }
    for (const reason of ['unlocked', 'open']) for (const key of order) {
      if (state(key) !== reason) continue;
      const r = map.region(key);
      if (r.cleared === 0 && r.inProgress === 0) challenges.push({ field: key, reason, starter: starter(key, map) });
    }
    const titles = [...new Set(quests.filter(q => q.done && q.title).map(q => q.title))];
    const achieved = [...map.regions.filter(r => state(r.key) === 'unlocked').map(r => ({ id: 'field:' + r.key, kind: 'field', key: r.key, text: '새 지역 개방: ' + r.ko + '!' })),
      ...quests.filter(q => q.done).map(q => ({ id: 'quest:' + q.id, kind: 'quest', key: q.id, text: ACHIEVED[q.kind] + q.name + (q.title && q.title !== q.name ? " — 칭호 '" + q.title + "'" : q.title ? ' — 칭호 획득' : '') }))];
    // Tutorial: steps in order; the first unfinished one is active.
    const steps = quests.filter(q => q.kind === 'tutorial').sort((a, b) => cmp([a.step ?? 99, a.id], [b.step ?? 99, b.id]));
    const tutorial = { steps, active: steps.find(q => !q.done) || null, done: steps.length > 0 && steps.every(q => q.done) };
    const ranks = key => quests.filter(q => q.kind === 'rank' && q.field === key).sort((a, b) => (a.level ?? 0) - (b.level ?? 0));
    const special = key => quests.find(q => q.kind === 'field' && q.field === key) || null;
    return { fields, quests, challenges, state, titles, achieved, tutorial, ranks, special };
  }
  function starter(key, map) {
    const r = map.region(key); if (!r) return null;
    const members = new Set(r.members), open = r.members.filter(id => map.books.get(id).status === 'unexplored' && map.books.get(id).scored);
    const blocked = id => map.roads.some(x => x.kind === 'prereq' && x.to === id && !members.has(x.from) && map.books.get(x.from)?.status !== 'cleared');
    const light = ids => ids.length ? ids.reduce((a, b) => cmp([map.books.get(b).totalXP, b], [map.books.get(a).totalXP, a]) < 0 ? b : a) : null;
    return light(open.filter(id => !blocked(id))) ?? light(open);
  }
  // New unlocks and quests since the last look. With no record yet (first visit or older data),
  // everything current counts as seen and nothing is announced.
  function announce(p, map) {
    const ids = map.game.achieved.map(x => x.id);
    if (!Array.isArray(p.announced)) return { progress: { ...p, announced: ids }, fresh: [] };
    const fresh = map.game.achieved.filter(x => !p.announced.includes(x.id));
    if (!fresh.length) return { progress: p, fresh };
    return { progress: { ...p, announced: [...p.announced, ...fresh.map(x => x.id)] }, fresh };
  }

  // ---- search ----
  const fold = s => String(s || '').toLowerCase().normalize('NFC');
  function search(cat, query, limit = 30) {
    const q = fold(query).trim(); if (!q) return [];
    const out = [];
    for (const k of cat.categories) if (fold(k.ko).includes(q) || fold(k.en).includes(q) || fold(k.key).includes(q)) out.push({ kind: 'field', key: k.key, rank: 0 });
    for (const b of cat.books) {
      if (fold(b.title).includes(q) || fold(b.author).includes(q)) out.push({ kind: 'book', id: b.id, rank: 1 });
      else { const s = b.stages.find(s => fold(s.title).includes(q)); if (s) out.push({ kind: 'book', id: b.id, stage: s.n, rank: 2 }) }
    }
    return out.sort((a, b) => a.rank - b.rank).slice(0, limit);
  }
  return { prepare, empty, validProgress, normalize, load, save, clearStage, start, level, threshold, summarize, atomOf, groupsOf, announce, search, STORE_KEY };
})();
