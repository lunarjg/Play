// Boot and state: load the catalog and saved progress, generate the world, paint it, and wire the
// map, HUD, search, panels and keys together. Every progress change goes through setProgress().
'use strict';
(() => {
  const { game, ui } = MA, { h } = ui;
  const $ = id => document.getElementById(id);
  const dark = matchMedia('(prefers-color-scheme: dark)'), still = matchMedia('(prefers-reduced-motion: reduce)');
  const A = { cat: null, world: null, map: null, progress: null, view: null, night: dark.matches, base: {}, stack: [], canvas: null, mini: null };
  window.MA.app = A; // for tests and debugging

  function fail(msg) { const l = $('loading'); l.hidden = false; l.textContent = msg }

  // ---- painting ----
  function paint() {
    const key = A.night ? 'night' : 'day';
    if (!A.base[key]) A.base[key] = MA.art.paintBase(A.world, A.night);
    const dyn = MA.art.paintDynamic(A.base[key], A.world, A.map, A.night);
    const c = A.canvas || (A.canvas = document.createElement('canvas'));
    c.width = A.world.W; c.height = A.world.H;
    const g = c.getContext('2d'); g.putImageData(MA.art.toImageData(dyn, g), 0, 0);
    const m = A.mini || (A.mini = document.createElement('canvas'));
    m.width = 400; m.height = Math.round(400 * A.world.H / A.world.W);
    const mg = m.getContext('2d'); mg.imageSmoothingEnabled = true; mg.imageSmoothingQuality = 'high'; mg.drawImage(c, 0, 0, m.width, m.height);
    A.view.v.map = A.map; A.view.v.night = A.night; A.view.v.friendMarks = MA.friends.marks(A.progress);
    if (!A.tiles) A.tiles = {};
    if (!A.tiles[key]) { const t = MA.art.seaTile(A.night), tc = document.createElement('canvas'); tc.width = t.w; tc.height = t.h; const tg = tc.getContext('2d'); tg.putImageData(MA.art.toImageData(t, tg), 0, 0); A.tiles[key] = tc }
    A.view.v.seaTile = A.tiles[key];
    A.view.setImage(c, m);
  }

  // ---- HUD and scale bar ----
  function hud() {
    const lv = A.map.level, g = A.map.game, title = g.titles.includes(A.progress.title) ? A.progress.title : '';
    $('lv').textContent = 'Lv ' + lv.level;
    $('title').textContent = title ? "'" + title + "'" : '';
    $('xpfill').style.width = Math.round(100 * lv.within / lv.needed) + '%';
    const xb = $('xpbar'); xb.setAttribute('aria-valuemax', lv.needed); xb.setAttribute('aria-valuenow', lv.within);
    $('xptext').textContent = lv.within + ' / ' + lv.needed + ' XP · 총 ' + lv.total + ' XP';
    const c = g.challenges[0], btn = $('nextChallenge');
    btn.hidden = !c;
    if (c) {
      const s = c.starter && A.map.books.get(c.starter);
      const need = g.fields.get(c.field).requirement.groups.filter(x => !x.some(a => a.met)).map(x => x.map(a => a.label).join(' 또는 ')).join(' · ');
      btn.textContent = '다음: ' + A.map.region(c.field).ko + (c.reason === 'closest' ? ' · ' + need : s ? ' · 『' + s.title + '』' : '');
      btn.title = c.reason === 'closest' ? g.fields.get(c.field).requirement.text : '';
      btn.onclick = () => openField(c.field, { fly: true });
    }
  }
  function scaleBar() {
    const z = A.view.scale() / A.view.v.dpr, L = [10, 20, 50, 100, 200, 500, 1000].find(l => l * z >= 60) || 1000;
    const el = $('scale'); el.querySelector('span').style.width = Math.round(L * z) + 'px'; el.querySelector('small').textContent = (L / 10) + ' 리그';
  }

  // ---- panels ----
  function renderPanel(focus) {
    const top = A.stack[A.stack.length - 1]; if (!top) return closePanel();
    const body = $('panelBody'), panel = $('panel'), y = panel.scrollTop;
    body.replaceChildren(...[top()].flat(Infinity).filter(Boolean));
    panel.hidden = false; document.body.classList.add('panel-open'); measureInsets();
    $('panelBack').hidden = A.stack.length < 2;
    if (focus) { panel.scrollTop = 0; body.querySelector('h2')?.focus({ preventScroll: true }) } else panel.scrollTop = y;
  }
  function openPanel(render, push) { if (!push) A.stack = []; A.stack.push(render); renderPanel(true) }
  function closePanel() {
    A.stack = []; $('panel').hidden = true; document.body.classList.remove('panel-open'); measureInsets();
    if (A.view) { A.view.v.selected = null; A.view.v.focusProvince = null; A.view.redraw() }
  }
  function openBook(id, o = {}) {
    if (!A.map.books.has(id)) return;
    A.view.v.selected = id; A.view.v.focusProvince = null;
    openPanel(() => ui.panels.book(A, id), o.push); if (o.fly) flyToBook(id); A.view.redraw();
  }
  function openField(key, o = {}) {
    if (!A.map.region(key)) return;
    A.view.v.focusProvince = key; A.view.v.selected = null;
    openPanel(() => ui.panels.field(A, key), o.push); if (o.fly) flyToField(key); A.view.redraw();
  }
  // Keep the target clear of the panel: left of it on desktop, above the bottom sheet on phones.
  function offset(z) {
    if ($('panel').hidden) return [0, 0];
    return innerWidth > 700 ? [210 / z, 0] : [0, innerHeight * 0.3 / z];
  }
  function flyToBook(id) {
    const st = A.world.books.get(id); if (!st) return;
    const z = Math.max(A.view.v.cam.z, 3), [dx, dy] = offset(z);
    A.view.flyTo(st.x + dx, st.y + dy, z);
  }
  function flyToField(key) {
    const p = A.world.provinces.find(q => q.key === key); if (!p) return;
    const v = A.view.v, saved = v.insets, phone = innerWidth <= 700, open = !$('panel').hidden;
    if (open) v.insets = phone ? { ...saved, bottom: innerHeight * 0.62 } : { ...saved, right: 420 };
    const c = frame(p.x, p.y, p.w, p.h, 4); v.insets = saved;
    A.view.flyTo(c.x, c.y, c.z);
  }

  // ---- progress ----
  function setProgress(next) {
    const before = A.map.level.level;
    A.progress = next; A.map = game.summarize(A.cat, next);
    const a = game.announce(A.progress, A.map); A.progress = a.progress;
    game.save(A.progress);
    paint(); hud(); tutorialCard();
    if (A.stack.length) renderPanel(false);
    if (A.map.level.level > before) ui.toast('레벨 업! Lv ' + A.map.level.level, '총 ' + A.map.level.total + ' XP');
    for (const x of a.fresh) ui.toast(x.text, x.kind === 'field' ? '지도에서 안개가 걷혔습니다' : null, 5200);
  }
  // Soft locks: studying in a locked field is allowed; the first time, say what is recommended first.
  function warnLocked(id) {
    const f = A.cat.byId.get(id).primary;
    if (!f || A.map.game.state(f) !== 'locked' || A.progress.warned.includes(f)) return;
    ui.toast('권장 선행 미충족', A.map.region(f).ko + ': ' + A.map.game.fields.get(f).requirement.text, 5200);
    A.progress = { ...A.progress, warned: [...A.progress.warned, f] };
  }
  async function toggleStage(id, n, on) {
    const b = A.cat.byId.get(id);
    const stage = b?.stages.find(s => s.n === n);
    if (!stage || (n in (A.progress.cleared[id] || {})) === on || $('dialogWrap')) return;
    if (on && !await ui.chapterChallenge(b, stage)) return;
    if (!on && !MA.challenge.bank(id, n) && !await ui.confirmBox('이 장의 완료 기록을 지울까요?',
      '획득한 XP가 차감됩니다. 이 장은 문제가 준비된 뒤에 다시 클리어할 수 있습니다.', '완료 취소')) return;
    if ((n in (A.progress.cleared[id] || {})) === on) return;
    warnLocked(id);
    setProgress(game.clearStage(A.progress, b, n, on));
    if (on) ui.toast('+' + stage.xp + ' XP', stage.label + '. ' + stage.title, 2600);
  }
  const clearNext = id => { const b = A.map.books.get(id); if (b.next) toggleStage(id, b.next.n, true) };
  const start = id => { warnLocked(id); setProgress(game.start(A.progress, A.cat.byId.get(id))) };
  const setTitle = t => setProgress({ ...A.progress, title: t });
  const skipTutorial = on => setProgress({ ...A.progress, tutorial: on ? 'skipped' : null });
  function tutorialCard() {
    const card = $('tutorialCard'), body = ui.tutorial(A, true);
    card.hidden = !body;
    if (body) { const t = A.map.game.tutorial; card.replaceChildren(h('h2', null, '튜토리얼 ' + (t.steps.indexOf(t.active) + 1) + '/' + t.steps.length), ...[body].flat(Infinity).filter(Boolean)) }
    measureInsets();
  }
  // Screen areas covered by the HUD and toolbars; the fit view and home view stay clear of them.
  function measureInsets() {
    if (!A.view) return;
    const r = id => $(id).hidden ? null : $(id).getBoundingClientRect(), hud = r('hud'), tools = r('tools'), phone = innerWidth <= 700;
    A.view.v.blocked = ['hud', 'tools', 'tutorialCard', 'zoom', 'miniWrap', 'panel'].map(r).filter(x => x && x.width).map(x => ({ x: x.left, y: x.top, w: x.width, h: x.height }));
    A.view.redraw();
    A.view.v.insets = phone ? { top: hud ? hud.bottom + 4 : 0, bottom: tools ? innerHeight - tools.top + 4 : 0, left: 0, right: 0 }
      : { top: Math.max(hud ? hud.bottom : 0, tools ? tools.bottom : 0) + 4, bottom: 0, left: 0, right: 0 };
  }
  // Camera framing a map rectangle inside the free area, at a whole-pixel zoom when zoomed in.
  function frame(x, y, w, hh, maxZ = 4) {
    const v = A.view.v, I = v.insets, fw = v.w - I.left - I.right - 40, fh = v.h - I.top - I.bottom - 40;
    let z = Math.min(fw / w, fh / hh, maxZ); const d = z * v.dpr; if (d >= 1) z = Math.floor(d) / v.dpr;
    return { x: x + w / 2 - (I.left - I.right) / 2 / z, y: y + hh / 2 - (I.top - I.bottom) / 2 / z, z };
  }
  function exportProgress() {
    const blob = new Blob([JSON.stringify(A.progress, null, 2)], { type: 'application/json' }), url = URL.createObjectURL(blob);
    const a = h('a', { href: url, download: 'math-atlas-progress-' + new Date().toISOString().slice(0, 10) + '.json' });
    document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(url), 5000);
  }
  const tidy = p => MA.friends.ensureProfile(MA.friends.normalize(game.normalize(p), A.cat));
  async function importText(text) {
    let p; try { p = JSON.parse(text) } catch { p = null }
    if (!game.validProgress(p)) { ui.toast('가져오기 실패', '올바른 Math Atlas 진행 데이터가 아닙니다.'); return false }
    if (!await ui.confirmBox('가져오기', '가져온 데이터로 현재 진행, 프로필, 친구 목록을 덮어쓸까요?', '덮어쓰기')) return false;
    setProgress(tidy(p)); ui.toast('가져오기 완료', 'Lv ' + A.map.level.level + ' · ' + A.map.level.total + ' XP');
    return true;
  }
  const importProgress = async file => importText(await file.text());
  async function resetProgress() {
    if (!await ui.confirmBox('초기화', '진행, 프로필, 친구 목록을 모두 지울까요? 먼저 내보내기나 복사를 해 두면 되돌릴 수 있습니다.', '모두 지우기')) return;
    setProgress(MA.friends.ensureProfile(game.empty())); ui.toast('초기화했습니다');
  }
  // Clipboard copy from a click; if the host refuses, select the text so it can be copied by hand.
  async function copyText(text, field) {
    try { await navigator.clipboard.writeText(text); ui.toast('복사했습니다'); return true }
    catch {
      if (!field) { field = h('textarea', { rows: '6', readonly: true, class: 'copy-field' }, text); ui.dialog('직접 복사하기', [h('p', null, '자동 복사가 막혔습니다. 아래 내용을 선택해 복사하세요.'), field], [{ label: '닫기', value: true, primary: true }]) }
      field.focus(); field.select(); ui.toast('자동 복사가 막혔습니다', '선택된 내용을 Ctrl+C(⌘C)로 복사하세요');
      return false;
    }
  }
  const copyProgress = () => copyText(JSON.stringify(A.progress, null, 1));

  // ---- friends ----
  function setProfile(patch) {
    const pr = MA.friends.profileOf(A.progress), next = { ...pr, ...patch };
    next.nick = MA.friends.cleanText(next.nick, 20) || '탐험가';
    setProgress({ ...A.progress, profile: next });
  }
  async function openShare() {
    const card = MA.friends.card(A.cat, A.map, A.progress), code = await MA.friends.encode(card);
    openPanel(() => ui.panels.share(A, card, code), true);
  }
  async function previewFriend(text) {
    const box = $('friendPreview'); if (!box) return;
    const r = await MA.friends.decode(text, A.cat);
    if (r.error) { box.replaceChildren(h('p', { class: 'notice', role: 'alert' }, r.error)); return }
    const old = MA.friends.list(A.progress).find(f => f.id === r.card.id);
    box.replaceChildren(h('p', null, old ? '이미 있는 친구의 카드입니다. 더 새로운 카드면 갱신됩니다.' : '이 카드를 추가할까요?'),
      ui.friendCard(A, r.card, h('div', { class: 'row' }, h('button', { class: 'px-btn primary', type: 'button', id: 'friendAdd', onclick: () => addFriend(r.card) }, old ? '갱신' : '추가'))));
  }
  function addFriend(card) {
    const r = MA.friends.add(A.progress, card);
    const msg = { added: ['친구 추가: ' + card.nick], updated: ['업데이트됨: ' + card.nick], older: ['더 오래된 카드입니다', '갖고 있는 카드가 더 새롭습니다.'], same: ['이미 같은 카드가 있습니다'], self: ['내 카드입니다', '내 카드는 친구로 추가할 수 없습니다.'] }[r.result];
    ui.toast(msg[0], msg[1]);
    if (r.progress !== A.progress) setProgress(r.progress);
    return r.result;
  }
  async function removeFriend(id) {
    const f = MA.friends.list(A.progress).find(x => x.id === id); if (!f) return;
    if (!await ui.confirmBox('친구 삭제', f.nick + ' 님을 친구 목록에서 지울까요?', '삭제')) return;
    setProgress(MA.friends.remove(A.progress, id));
  }
  const showFriend = (id, on) => setProgress({ ...A.progress, showFriends: { ...(A.progress.showFriends || {}), [id]: !!on } });
  Object.assign(A, { openPanel, importText, copyProgress, copyText, setProfile, openShare, previewFriend, addFriend, removeFriend, showFriend, skipTutorial, openBook, openField, flyToBook, flyToField, closePanel, toggleStage, clearNext, start, setTitle, exportProgress, resetProgress, setProgress });

  // ---- search ----
  function search() {
    const q = $('search').value, box = $('results'), hits = game.search(A.cat, q, 30);
    if (!q.trim()) { box.hidden = true; box.replaceChildren(); return }
    box.hidden = false;
    if (!hits.length) { box.replaceChildren(h('p', { style: 'padding:6px' }, '찾는 책이나 분야가 없습니다.')); return }
    box.replaceChildren(...hits.map(x => {
      if (x.kind === 'field') { const r = A.map.region(x.key); return h('button', { class: 'result', role: 'option', type: 'button', onclick: () => pick(() => openField(x.key, { fly: true })) }, h('div', null, '분야 · ' + r.ko, h('small', null, r.en))) }
      const b = A.map.books.get(x.id), s = x.stage && A.cat.byId.get(x.id).stages.find(t => t.n === x.stage);
      return h('button', { class: 'result', role: 'option', type: 'button', onclick: () => pick(() => openBook(x.id, { fly: true })) }, ui.coverOf(A, x.id),
        h('div', null, b.title, h('small', null, [b.author, s ? (s.label || s.n) + '. ' + s.title : ''].filter(Boolean).join(' · '))));
    }));
  }
  function pick(go) { $('results').hidden = true; go() }

  // ---- map hooks ----
  function roadTip(road) {
    const a = A.map.books.get(road.from), b = A.map.books.get(road.to), r = A.map.roads.find(x => x.from === road.from && x.to === road.to && x.kind === road.kind);
    return [h('b', null, ui.KIND[road.kind] + (r && r.ahead ? ' · 앞길' : '')), h('div', null, (a.author ? a.author + ' 『' : '『') + a.title + '』'), h('div', null, '→ ' + (b.author ? b.author + ' 『' : '『') + b.title + '』'), road.why ? h('small', null, road.why) : null].filter(Boolean);
  }
  const hooks = {
    onTap(hit, road, p) {
      ui.hideTip();
      if (hit.book) openBook(hit.book);
      else if (road) ui.tip(roadTip(road), p[0], p[1]);
      else if (hit.province) openField(hit.province);
      else closePanel();
    },
    onHover(hit, road, p) {
      if (hit.book) { const b = A.map.books.get(hit.book); ui.tip([h('b', null, b.title), h('div', null, [b.author, ui.STATUS[b.status], b.scored ? b.earnedXP + '/' + b.totalXP + ' XP' : ''].filter(Boolean).join(' · '))], p[0], p[1]) }
      else if (road) ui.tip(roadTip(road), p[0], p[1]);
      else ui.hideTip();
    },
    onCamera() { scaleBar() },
  };

  // Where to start: a new player on the Tutorial Island; a returning one in the region of the
  // book they are reading (else of their latest progress, else the next challenge).
  function home() {
    const v = A.view.v, p = A.progress, books = [...A.map.books.values()];
    const fresh = !Object.keys(p.cleared).length && !Object.keys(p.started).length;
    const going = books.filter(b => b.status === 'in-progress').sort((a, b) => b.done - a.done || (a.id < b.id ? -1 : 1))[0];
    const tut = A.world.conts.find(c => c.key === 'tutorial');
    let cam = null;
    if (fresh && tut) cam = frame(tut.x, tut.y, tut.w, tut.h, 3);
    else {
      const last = p.last && A.map.books.get(p.last), key = last ? last.primary : going ? going.primary : (books.filter(b => b.earnedXP).sort((a, b) => b.earnedXP - a.earnedXP)[0] || {}).primary || A.map.game.challenges[0]?.field;
      const pr = key && A.world.provinces.find(q => q.key === key);
      if (pr) cam = frame(pr.x, pr.y, pr.w, pr.h, 3);
    }
    v.cam = cam || { ...A.view.fitView() };
    A.view.resize(); scaleBar();
  }

  async function boot() {
    ui.chrome(A.night);
    if (!window.CATALOG) return fail('catalog.js를 불러오지 못했습니다.');
    A.cat = game.prepare(window.CATALOG);
    MA.covers.init(A.cat, () => A.view && A.view.redraw());
    const loaded = tidy(game.load());
    A.map = game.summarize(A.cat, loaded);
    const first = game.announce(loaded, A.map); A.progress = first.progress;
    try { game.save(A.progress) } catch { }
    await new Promise(r => requestAnimationFrame(() => setTimeout(r, 0))); // let the loading card paint
    A.world = MA.world.generate(A.cat);
    try { await Promise.all([document.fonts.load('11px Galmuri11'), document.fonts.load('11px "Galmuri11 Bold"')]) } catch { }
    A.view = MA.view.create($('map'), $('minimap'), hooks);
    Object.assign(A.view.v, { covers: MA.covers, reduce: still.matches, night: A.night });
    A.view.setWorld(A.world);
    paint(); hud(); tutorialCard(); home();
    $('loading').hidden = true;
    for (const x of first.fresh) ui.toast(x.text);
    wire();
    const openInvitation = () => { if (MA.accounts.inviteToken()) $('btnFriends').click(); };
    window.addEventListener('hashchange', openInvitation);
    openInvitation();
    document.body.dataset.ready = '1';
  }

  function wire() {
    $('zoomIn').onclick = () => A.view.zoomBy(1.5);
    $('zoomOut').onclick = () => A.view.zoomBy(1 / 1.5);
    $('zoomFit').onclick = () => A.view.fit();
    $('btnQuests').onclick = () => openPanel(() => ui.panels.quests(A));
    $('btnShelf').onclick = () => openPanel(() => ui.panels.shelf(A));
    $('btnList').onclick = () => openPanel(() => ui.panels.list(A));
    $('btnData').onclick = () => openPanel(() => ui.panels.data(A));
    $('btnFriends').onclick = () => openPanel(() => ui.panels.friends(A));
    $('panelClose').onclick = closePanel;
    $('panelBack').onclick = () => { A.stack.pop(); renderPanel(true) };
    $('importFile').onchange = e => { const f = e.target.files[0]; e.target.value = ''; if (f) importProgress(f) };
    const s = $('search');
    s.addEventListener('input', search);
    s.addEventListener('keydown', e => {
      if (e.key === 'Enter') { const first = $('results').querySelector('.result'); if (first) first.click() }
      if (e.key === 'ArrowDown') { const first = $('results').querySelector('.result'); if (first) { e.preventDefault(); first.focus() } }
    });
    $('results').addEventListener('keydown', e => {
      const items = [...$('results').querySelectorAll('.result')], i = items.indexOf(document.activeElement);
      if (e.key === 'ArrowDown' && i < items.length - 1) { e.preventDefault(); items[i + 1].focus() }
      if (e.key === 'ArrowUp') { e.preventDefault(); (i > 0 ? items[i - 1] : s).focus() }
    });
    $('map').addEventListener('pointerleave', ui.hideTip);
    window.addEventListener('keydown', e => {
      if ($('dialogWrap')) return;
      if (e.key === 'Escape') {
        if (!$('results').hidden) { $('results').hidden = true; s.focus() }
        else if (!$('tip').hidden) ui.hideTip();
        else if (!$('panel').hidden) { closePanel(); $('map').focus() }
        return;
      }
      if (e.ctrlKey || e.metaKey || e.altKey || e.target.closest('input,textarea,select')) return;
      if (e.key === '/') { e.preventDefault(); s.focus(); return }
      const k = e.key.toLowerCase();
      if (k === 'q') return $('btnQuests').click();
      if (k === 'b') return $('btnShelf').click();
      if (k === 'l') return $('btnList').click();
      if (k === 'f') return $('btnFriends').click();
      if (e.key.startsWith('Arrow') && e.target.closest('#panel,#results')) return;
      A.view.key(e);
    });
    dark.addEventListener('change', () => { A.night = dark.matches; ui.chrome(A.night); paint() });
    still.addEventListener('change', () => { A.view.v.reduce = still.matches });
    window.addEventListener('resize', () => { measureInsets(); scaleBar() });
  }

  boot().catch(err => { console.error(err); fail('지도를 그리지 못했습니다: ' + err.message) });
})();
