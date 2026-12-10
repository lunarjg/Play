// The pixel interface around the map: 9-slice frames and icons drawn at start-up, a tiny DOM
// helper, toasts, the tooltip and the panel contents (book, field, quests, shelf, list, data).
'use strict';
MA.ui = (() => {
  // ---- pixel chrome: 12×12 frames (slice 4) and 12×12 icons, drawn at 2× ----
  const FRAME = ['.kkkkkkkkkk.', 'kllllllllllk', 'klppppppppsk', 'klppppppppsk', 'klppppppppsk', 'klppppppppsk', 'klppppppppsk', 'klppppppppsk', 'klppppppppsk', 'klppppppppsk', 'kssssssssssk', '.kkkkkkkkkk.'];
  const BTN = ['.kkkkkkkkkk.', 'kllllllllllk', 'klppppppppsk', 'klppppppppsk', 'klppppppppsk', 'klppppppppsk', 'klppppppppsk', 'klppppppppsk', 'klppppppppsk', 'kssssssssssk', 'kssssssssssk', '.kkkkkkkkkk.'];
  const BTN_DOWN = ['.kkkkkkkkkk.', 'kssssssssssk', 'kssssssssssk', 'kspppppppplk', 'kspppppppplk', 'kspppppppplk', 'kspppppppplk', 'kspppppppplk', 'kspppppppplk', 'kspppppppplk', 'kllllllllllk', '.kkkkkkkkkk.'];
  // Wax seal: a red button with a rough, darker rim.
  const SEAL = ['..kkkkkkkk..', '.kllllllllk.', 'klppppppppsk', 'klppppppppsk', 'klppppppppsk', 'klppppppppsk', 'klppppppppsk', 'klppppppppsk', 'klppppppppsk', 'kspppppppssk', '.kssssssssk.', '..kkkkkkkk..'];
  const ICONS = {
    quest: ['.kkkkkkkkk..', 'kpppppppppk.', '.kpppkkpppk.', '.kpppkkpppk.', '.kpppkkpppk.', '.kpppkkpppk.', '.kpppkkpppk.', '.kppppppppk.', '.kpppkkpppk.', '.kpppkkpppk.', 'kpppppppppk.', '.kkkkkkkkk..'],
    shelf: ['.kkk........', '.krk.kkk....', '.krk.kbk..kk', '.kgk.kbk.kgk', '.krk.kbk.kgk', '.krk.kwk.kgk', '.krk.kbk.kgk', '.kgk.kbk.kgk', '.krk.kbk.kgk', '.krk.kbk.kgk', 'kkkkkkkkkkkk', 'ks........sk'],
    list: ['............', 'kk.kkkkkkkk.', 'kk.kkkkkkkk.', '............', 'kk.kkkkkk...', 'kk.kkkkkk...', '............', 'kk.kkkkkkkk.', 'kk.kkkkkkkk.', '............', 'kk.kkkkk....', 'kk.kkkkk....'],
    data: ['kkkkkkkkkkk.', 'kbkwwwwwkbkk', 'kbkwwwkwkbbk', 'kbkwwwkwkbbk', 'kbkkkkkkkbbk', 'kbbbbbbbbbbk', 'kbkkkkkkkkbk', 'kbkwwwwwwkbk', 'kbkwkkkkwkbk', 'kbkwwwwwwkbk', 'kbkwwwwwwkbk', 'kkkkkkkkkkkk'],
    plus: ['............', '.....kk.....', '.....kk.....', '.....kk.....', '.....kk.....', '.kkkkkkkkkk.', '.kkkkkkkkkk.', '.....kk.....', '.....kk.....', '.....kk.....', '.....kk.....', '............'],
    minus: ['............', '............', '............', '............', '............', '.kkkkkkkkkk.', '.kkkkkkkkkk.', '............', '............', '............', '............', '............'],
    fit: ['kkkk....kkkk', 'k..........k', 'k..........k', 'k..........k', '............', '....kkkk....', '....kkkk....', '............', 'k..........k', 'k..........k', 'k..........k', 'kkkk....kkkk'],
    close: ['............', '.kk......kk.', '.kkk....kkk.', '..kkk..kkk..', '...kkkkkk...', '....kkkk....', '....kkkk....', '...kkkkkk...', '..kkk..kkk..', '.kkk....kkk.', '.kk......kk.', '............'],
  };
  const CHECK = ['kkkkkkkk', 'kggggggk', 'kgggggkk', 'kggggkgk', 'kkggkggk', 'kgkkgggk', 'kggggggk', 'kkkkkkkk'];
  const RIBBON = ['kkkk', 'krrk', 'krrk', 'krrk', 'krrk', 'krrk', 'krrk', 'krrk', 'k..k'];
  const PALETTE = {
    day: { k: '#3b2412', l: '#f8ecd0', p: '#efdfb6', s: '#b8935a', b: '#e2c994', r: '#a8321e', g: '#c89a3a', w: '#f4e6c0' },
    night: { k: '#d8b46a', l: '#6c4e32', p: '#4a3420', s: '#1e130a', b: '#3c2a18', r: '#e0644a', g: '#e8c060', w: '#4a3420' },
  };
  let styleEl = null;
  function chrome(night) {
    const P = PALETTE[night ? 'night' : 'day'], url = (rows, cols) => 'url(' + MA.art.spriteURL(rows, cols, 2) + ')';
    const btn = { ...P, p: night ? '#3c2a18' : '#e6d0a0' };
    const icon = { k: night ? '#f0dcb0' : '#3b2412', p: P.p, r: P.r, g: P.g, b: night ? '#9aa8a8' : '#6a7a80', w: night ? '#f0dcb0' : '#f4e6c0', s: P.s };
    const vars = {
      '--panel-img': url(FRAME, P), '--btn-img': url(BTN, btn), '--btn-down-img': url(BTN_DOWN, btn),
      '--btn-primary-img': url(SEAL, { k: '#4a140a', l: '#d0563c', p: '#a8321e', s: '#6e1c10' }),
      '--toast-img': url(FRAME, { k: '#c89a3a', l: '#6a4428', p: '#3b2412', s: '#1e1208' }),
      '--check-img': url(CHECK, { k: '#3b2412', g: '#c89a3a' }), '--ribbon-img': url(RIBBON, { k: '#3b2412', r: '#a8321e' }),
    };
    let css = ':root{' + Object.entries(vars).map(([k, v]) => k + ':' + v).join(';') + '}';
    for (const [name, rows] of Object.entries(ICONS)) css += '.ic-' + name + '{background-image:' + url(rows, icon) + '}';
    css += '.px-btn.primary .ic{filter:invert(1)}';
    if (!styleEl) { styleEl = document.createElement('style'); document.head.append(styleEl) }
    styleEl.textContent = css;
  }

  // ---- DOM helper: h('div', {class: 'x', onclick}, child, 'text', [more]) ----
  function h(tag, attrs, ...kids) {
    const el = document.createElement(tag);
    for (const [k, v] of Object.entries(attrs || {})) {
      if (v === undefined || v === null || v === false) continue;
      if (k.startsWith('on')) el.addEventListener(k.slice(2), v);
      else if (k === 'class') el.className = v;
      else if (k === 'style') el.style.cssText = v;
      else if (k in el && typeof v !== 'string') el[k] = v;
      else el.setAttribute(k, v === true ? '' : v);
    }
    for (const kid of kids.flat(Infinity)) if (kid !== null && kid !== undefined && kid !== false) el.append(kid instanceof Node ? kid : String(kid));
    return el;
  }
  const bar = (have, need, label) => h('div', { class: 'bar', role: 'progressbar', 'aria-label': label, 'aria-valuemin': '0', 'aria-valuemax': String(need), 'aria-valuenow': String(Math.min(have, need)) },
    h('span', { style: 'width:' + Math.round(100 * Math.min(1, need ? have / need : 1)) + '%' }));

  // ---- toasts and tooltip ----
  function toast(text, sub, ms = 4200) {
    const el = h('div', { class: 'toast', role: 'status' }, text, sub ? h('small', null, sub) : null);
    document.getElementById('toasts').append(el);
    setTimeout(() => el.remove(), ms);
    return el;
  }
  function tip(nodes, x, y) {
    const t = document.getElementById('tip');
    t.replaceChildren(...nodes); t.hidden = false;
    const r = t.getBoundingClientRect(), W = innerWidth, H = innerHeight;
    t.style.left = Math.round(Math.min(W - r.width - 6, x + 14)) + 'px';
    t.style.top = Math.round(y + 16 + r.height > H ? y - r.height - 8 : y + 16) + 'px';
  }
  const hideTip = () => { document.getElementById('tip').hidden = true };

  // ---- shared bits ----
  const KIND = { prereq: '선수', next: '다음 단계', bridge: '연결' };
  const STATUS = { cleared: '완주', 'in-progress': '진행 중', unexplored: '미탐험' };
  const STATE = { open: '처음부터 열린 지역', unlocked: '개방된 지역', locked: '잠긴 지역' };
  const author = b => (b.author || '').trim();
  function coverOf(A, id, size = 'list') { const s = A.map.books.get(id); return MA.covers.element(A.cat.byId.get(id), size, s.status === 'unexplored' ? null : s.status) }
  function bookLine(A, id, sub) {
    const b = A.map.books.get(id);
    return h('button', { class: 'line', type: 'button', onclick: () => A.openBook(id, { push: true, fly: true }) },
      coverOf(A, id), h('div', null, h('span', null, b.title), h('small', null, [author(b), b.edition, sub].filter(Boolean).join(' · '))));
  }
  function requirement(A, req) {
    return req.groups.map((g, gi) => h('div', { class: 'req-group' }, gi ? h('small', null, '그리고') : null,
      g.map((x, i) => h('div', { class: 'req' + (x.met ? ' met' : '') },
        i ? h('small', null, '또는') : null,
        h('div', { class: 'row' }, x.atom.kind === 'book' && A.map.books.has(x.atom.book) ? h('button', { class: 'cover-btn', type: 'button', 'aria-label': x.label, onclick: () => A.openBook(x.atom.book, { push: true, fly: true }) }, coverOf(A, x.atom.book)) : null,
          h('span', null, (x.met ? '✓ ' : '') + x.text)),
        bar(x.have, x.need, x.label)))));
  }
  const heading = (text, sub) => h('h2', { tabindex: '-1' }, text, sub ? h('small', { style: 'display:block;font:11px/1.4 var(--font)' }, sub) : null);

  // ---- panels ----
  function book(A, id) {
    const b = A.map.books.get(id), cat = A.cat.byId.get(id), got = A.progress.cleared[id] || {}, field = b.primary, game = A.map.game;
    const locked = field && game.state(field) === 'locked';
    const ins = A.map.roads.filter(r => r.to === id), outs = A.map.roads.filter(r => r.from === id);
    const roadLine = (r, other) => bookLine(A, other, KIND[r.kind] + (r.ahead ? ' · 앞길' : '') + (r.why ? ' — ' + r.why : ''));
    return [
      heading(b.title),
      h('div', { class: 'book-head' }, coverOf(A, id, 'big'),
        h('div', null,
          h('p', null, [author(b), b.edition].filter(Boolean).join(' · ')),
          h('div', { class: 'chips' }, b.categories.map(k => h('button', { class: 'chip', type: 'button', onclick: () => A.openField(k, { push: true, fly: true }) }, A.cat.catByKey.get(k)?.ko || k))),
          h('p', null, h('strong', null, STATUS[b.status]), b.scored ? ' · ' + b.done + '/' + b.chapters + '장 · ' + b.earnedXP + '/' + b.totalXP + ' XP' : ' · 장 정보 없음'),
          cat.scope ? h('small', null, '범위: ' + cat.scope) : null)),
      locked ? h('p', { class: 'notice' }, '잠긴 지역의 책입니다. 권장 선행: ' + game.fields.get(field).requirement.text) : null,
      h('div', { class: 'row' },
        b.status === 'unexplored' ? h('button', { class: 'px-btn primary', type: 'button', onclick: () => A.start(id) }, '시작하기') : null,
        b.next ? h('button', { class: 'px-btn' + (b.status === 'unexplored' ? '' : ' primary'), type: 'button', 'data-action': 'clear-next', onclick: () => A.clearNext(id) }, '다음 장 클리어 +' + b.next.xp + ' XP') : null,
        h('button', { class: 'px-btn', type: 'button', onclick: () => A.flyToBook(id) }, '지도에서 보기')),
      b.scored ? [h('h3', null, '단계 · Stages'),
        cat.stages.map(s => h('label', { class: 'stage' + (s.n in got ? ' done' : '') },
          h('input', { type: 'checkbox', checked: s.n in got, 'data-stage': String(s.n), onchange: e => A.toggleStage(id, s.n, e.target.checked) }),
          h('span', { class: 'name' }, (s.label || s.n) + '. ' + s.title, s.why ? h('small', { style: 'display:block;opacity:.75' }, s.why) : null),
          h('span', { class: 'xp' }, (s.n in got ? got[s.n] : s.xp) + ' XP')))] : null,
      ins.length ? [h('h3', null, '들어오는 길 · Roads in'), ins.map(r => roadLine(r, r.from))] : null,
      outs.length ? [h('h3', null, '나가는 길 · Roads out'), outs.map(r => roadLine(r, r.to))] : null,
    ];
  }
  function field(A, key) {
    const r = A.map.region(key), f = A.map.game.fields.get(key), era = r.era;
    const others = r.members.filter(id => !r.settled.includes(id));
    return [
      heading(r.ko, r.en),
      era ? h('div', { class: 'era' }, h('strong', null, era.ko + ' · ' + era.en), h('small', null, era.years), era.style ? h('small', null, era.style) : null) : null,
      r.origin ? h('p', null, r.origin) : null,
      h('p', null, h('strong', { class: f.state === 'locked' ? 'ahead' : '' }, (f.state === 'locked' ? '🔒 ' : '') + STATE[f.state]), f.why ? ' — ' + f.why : ''),
      f.requirement.groups.length ? [h('h3', null, '도전 조건 · Requirement'), requirement(A, f.requirement)] : null,
      h('h3', null, '진행 · Progress'),
      h('p', null, '정착 ' + r.settled.length + '권 · 완주 ' + r.cleared + ' · 진행 ' + r.inProgress + ' · ' + r.xp + ' XP'),
      h('div', { class: 'req' }, bar(Math.round(r.progress * 1000), 1000, '장 진행률')),
      (() => { const fr = fieldRanks(A, key); if (!fr) return null; return [h('h3', null, '등급 · Rank'), h('p', null, '현재 ' + fr.label + ' (' + fr.got + '/' + fr.total + ')'),
        fr.next ? h('div', null, h('small', null, '다음 등급: ' + fr.next.name), requirement(A, fr.next.requirement)) : null,
        fr.special ? h('p', null, "특별 칭호 '" + fr.special.title + "'" + (fr.special.done ? ' — 획득' : ' — ' + fr.special.requirement.text)) : null] })(),
      r.members.length ? null : h('p', { class: 'notice' }, '곧 도착: 이 분야의 책을 고르는 중입니다.'),
      h('div', { class: 'row', style: 'margin-top:6px' }, h('button', { class: 'px-btn', type: 'button', onclick: () => A.flyToField(key) }, '지도에서 보기')),
      r.suggestions.length ? [h('h3', null, r.suggestedByRoad ? '앞길의 추천 · Suggested' : '추천 출발점 · Suggested'), r.suggestions.map(id => bookLine(A, id, '추천'))] : null,
      h('h3', null, '이 지역의 책 · Books'), r.settled.map(id => bookLine(A, id, STATUS[A.map.books.get(id).status])),
      others.length ? [h('h3', null, '다른 지역에서 걸쳐 온 책'), others.map(id => bookLine(A, id, STATUS[A.map.books.get(id).status]))] : null,
    ];
  }
  const RANKS = ['입문자', '순례자', '학자', '대가', '정복자'];
  const KIND_GROUP = { tutorial: '튜토리얼', quest: '도전 과제', rank: '분야 등급', field: '분야 칭호' };
  function titlePicker(A) {
    const g = A.map.game, chosen = g.titles.includes(A.progress.title) ? A.progress.title : '', seen = new Set();
    const groups = ['tutorial', 'quest', 'field', 'rank'].map(kind => {
      const ts = g.quests.filter(q => q.kind === kind && q.done && q.title && !seen.has(q.title) && seen.add(q.title)).map(q => q.title);
      return ts.length ? h('optgroup', { label: KIND_GROUP[kind] }, ts.map(t => h('option', { value: t, selected: t === chosen }, t))) : null;
    });
    return h('div', { class: 'row' }, h('label', { for: 'titleSelect' }, '칭호'),
      h('select', { id: 'titleSelect', onchange: e => A.setTitle(e.target.value || null) },
        h('option', { value: '' }, g.titles.length ? '칭호 없음' : '아직 얻은 칭호가 없습니다'), groups));
  }
  // Tutorial checklist: finished steps, the active step with its progress, later steps hidden.
  function tutorial(A, compact) {
    const t = A.map.game.tutorial; if (!t.steps.length) return null;
    const skipped = A.progress.tutorial === 'skipped';
    if (compact && (skipped || !t.active)) return null;
    const items = t.steps.map((q, i) => q.done ? h('li', { class: 'tut done' }, '✓ ' + q.name)
      : q === t.active ? h('li', { class: 'tut active' }, h('strong', null, q.name), q.why ? h('small', null, q.why) : null, compact ? h('small', null, q.requirement.text) : requirement(A, q.requirement))
      : h('li', { class: 'tut later' }, '???'));
    return [
      h('ol', { class: 'tutorial' }, items),
      t.active ? h('button', { class: 'px-link', type: 'button', onclick: () => A.skipTutorial(!skipped) }, skipped ? '튜토리얼 다시 보기' : '튜토리얼 건너뛰기') : h('p', null, '튜토리얼을 마쳤습니다.'),
    ];
  }
  function fieldRanks(A, key) {
    const g = A.map.game, ranks = g.ranks(key), sp = g.special(key);
    if (!ranks.length && !sp) return null;
    const got = ranks.filter(q => q.done).length, next = ranks.find(q => !q.done);
    return { got, total: ranks.length, next, special: sp, label: got ? RANKS[got - 1] || ranks[got - 1].name : '등급 없음' };
  }
  function quests(A) {
    const g = A.map.game;
    const reason = { closest: '가장 가까운 잠긴 지역', unlocked: '새로 열린 지역', open: '아직 발을 들이지 않은 지역' };
    const main = g.quests.filter(q => q.kind === 'quest').sort((a, b) => a.done - b.done);
    return [
      heading('퀘스트 · Quests'),
      titlePicker(A),
      g.tutorial.steps.length ? [h('h3', null, '튜토리얼 · Tutorial'), tutorial(A, false)] : null,
      h('h3', null, '다음 도전 · Next challenges'),
      g.challenges.slice(0, 5).map(c => h('div', { class: 'quest' },
        h('h4', null, h('button', { class: 'px-link', type: 'button', onclick: () => A.openField(c.field, { push: true, fly: true }) }, A.map.region(c.field).ko), ' · ', reason[c.reason]),
        c.reason === 'closest' ? requirement(A, g.fields.get(c.field).requirement) : null,
        c.starter ? bookLine(A, c.starter, '시작 추천') : null)),
      h('h3', null, '도전 과제 · Quests'),
      main.map(q => h('div', { class: 'quest' + (q.done ? ' done' : '') },
        h('h4', null, q.name), q.why ? h('p', null, q.why) : null, q.title ? h('small', null, "칭호 '" + q.title + "'") : null,
        q.done ? null : requirement(A, q.requirement))),
      h('h3', null, '분야 등급과 칭호 · Field ranks'),
      A.map.regions.map(r => {
        const fr = fieldRanks(A, r.key); if (!fr) return null;
        return h('details', { class: 'ranks' }, h('summary', null, r.ko + ' — ' + fr.label + ' (' + fr.got + '/' + fr.total + ')' + (fr.special && fr.special.done ? ' ★' : '')),
          g.ranks(r.key).map(q => h('div', { class: 'quest' + (q.done ? ' done' : '') }, h('h4', null, q.name), q.done ? null : requirement(A, q.requirement))),
          fr.special ? h('div', { class: 'quest' + (fr.special.done ? ' done' : '') }, h('h4', null, "특별 칭호 '" + fr.special.title + "'"), fr.special.why ? h('p', null, fr.special.why) : null, fr.special.done ? null : requirement(A, fr.special.requirement)) : null);
      }),
    ];
  }
  function shelf(A) {
    const books = [...A.map.books.values()], cleared = books.filter(b => b.status === 'cleared'), going = books.filter(b => b.status === 'in-progress');
    return [
      heading('책장 · Bookshelf', '완주 ' + cleared.length + '권 · 진행 중 ' + going.length + '권'),
      cleared.length ? h('div', { class: 'shelf' }, cleared.map(b => h('button', { class: 'cover-btn', type: 'button', title: b.title, 'aria-label': b.title, onclick: () => A.openBook(b.id, { push: true, fly: true }) }, coverOf(A, b.id))))
        : h('p', null, '아직 완주한 책이 없습니다. 한 권을 끝까지 클리어하면 이 책장에 꽂힙니다.'),
      going.length ? [h('h3', null, '진행 중 · In progress'), going.map(b => bookLine(A, b.id, b.done + '/' + b.chapters + '장 · ' + b.earnedXP + ' XP'))] : null,
    ];
  }
  function list(A) {
    const areas = A.world.conts.map(c => ({ ko: c.ko, en: c.en, fields: c.provinces.map(p => p.key) }));
    return [
      heading('분야 목록 · Fields', '지도 대신 목록으로 둘러보기'),
      areas.map(a => [h('h3', null, a.ko + ' · ' + a.en),
        a.fields.filter(k => A.map.region(k)).map(k => {
          const r = A.map.region(k), st = A.map.game.state(k);
          return h('button', { class: 'line', type: 'button', onclick: () => A.openField(k, { push: true, fly: true }) },
            h('div', null, h('span', null, (st === 'locked' ? '🔒 ' : '') + r.ko + ' · ' + r.en),
              h('small', null, STATE[st] + ' · 책 ' + r.settled.length + '권 · 완주 ' + r.cleared + ' · ' + r.xp + ' XP · ' + Math.round(r.progress * 100) + '%')));
        })]),
    ];
  }
  function data(A) {
    const lv = A.map.level;
    return [
      heading('데이터 · Data'),
      h('p', null, '진행 상황은 이 브라우저(localStorage)에만 저장됩니다. 계정도 서버도 없습니다.'),
      h('p', null, 'Lv ' + lv.level + ' · 총 ' + lv.total + ' XP · 완주 ' + [...A.map.books.values()].filter(b => b.status === 'cleared').length + '권'),
      h('div', { class: 'row' },
        h('button', { class: 'px-btn', type: 'button', id: 'exportBtn', onclick: () => A.exportProgress() }, '내보내기 (JSON)'),
        h('button', { class: 'px-btn', type: 'button', id: 'importBtn', onclick: () => document.getElementById('importFile').click() }, '가져오기'),
        h('button', { class: 'px-btn', type: 'button', id: 'resetBtn', onclick: () => A.resetProgress() }, '초기화')),
      h('h3', null, '단축키 · Keys'),
      h('p', null, '+ / − 확대·축소 · 0 전체 지도 · 화살표 이동 · / 검색 · Q 퀘스트 · B 책장 · L 목록 · Esc 닫기'),
      h('h3', null, '표지 · Covers'),
      h('p', null, '표지 그림이 있는 책은 그 그림을 픽셀화해 쓰고, 없는 책은 시리즈 색조와 분야 문양으로 만든 원본 표지를 씁니다. 출판사 로고는 그리지 않습니다.'),
      h('h3', null, '글꼴 · Font'),
      h('p', null, 'Galmuri (SIL Open Font License 1.1) — fonts/LICENSE.txt'),
    ];
  }
  return { chrome, h, toast, tip, hideTip, panels: { book, field, quests, shelf, list, data }, tutorial, KIND, STATUS, coverOf };
})();
