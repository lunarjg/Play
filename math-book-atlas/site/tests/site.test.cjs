// End-to-end check of the Math Atlas website in Chromium, loaded from file:// with synthetic
// fixture progress. Run: NODE_PATH=$(npm root -g) node site/tests/site.test.cjs
// Screenshots go to $SHOTS (default: <tmp>/math-atlas-shots).
'use strict';
const { chromium } = require('playwright');
const path = require('path'), fs = require('fs'), os = require('os');

const { pathToFileURL } = require('url');
const SITE = process.env.ATLAS_TEST_URL || pathToFileURL(path.resolve(__dirname, '..', 'index.html')).href;
const OUT = process.env.SHOTS || path.join(os.tmpdir(), 'math-atlas-shots');
const FIXTURE = path.join(__dirname, 'fixture-progress.json');
const KEY = 'math-atlas-progress-v1';
const DESKTOP = { width: 1440, height: 900 }, PHONE = { width: 390, height: 844 };
fs.mkdirSync(OUT, { recursive: true });

let failures = 0, passes = 0;
const errors = [];
function check(ok, name, detail = '') {
  if (ok) { passes++; console.log('PASS', name) } else { failures++; console.log('FAIL', name, detail) }
}
const wait = ms => new Promise(r => setTimeout(r, ms));

async function open(browser, { viewport = DESKTOP, scheme = 'light', progress = null, phone = false, name }) {
  const ctx = await browser.newContext({ viewport, colorScheme: scheme, deviceScaleFactor: phone ? 2 : 1, isMobile: phone, hasTouch: phone, acceptDownloads: true, permissions: ['clipboard-read', 'clipboard-write'] });
  // Seed progress once per context (a marker in localStorage stops reseeding on reload).
  await ctx.addInitScript(([key, json, site]) => {
    if (location.href === site && !localStorage.getItem('test-seeded')) { localStorage.setItem('test-seeded', '1'); if (json) localStorage.setItem(key, json); else localStorage.removeItem(key) }
  }, [KEY, progress ? JSON.stringify(progress) : null, SITE]);
  const page = await ctx.newPage();
  page.on('console', m => { if (m.type() === 'error') errors.push(name + ': ' + m.text()) });
  page.on('pageerror', e => errors.push(name + ': ' + e.message));
  page.on('dialog', d => { errors.push(name + ': native dialog used: ' + d.message()); d.dismiss() });
  await page.goto(SITE);
  await page.waitForSelector('body[data-ready]', { timeout: 60000 });
  await wait(300);
  return { ctx, page };
}
const shot = (page, file) => page.screenshot({ path: path.join(OUT, file) });
const app = (page, fn, arg) => page.evaluate(fn, arg);
const settle = page => wait(750);
const cam = page => app(page, () => ({ ...MA.app.view.v.cam }));
const total = page => app(page, () => MA.app.map.level.total);
async function lookAt(page, key, z) {
  await app(page, ([key, z]) => { const p = MA.app.world.provinces.find(q => q.key === key); MA.app.view.v.cam = { x: p.x + p.w / 2, y: p.y + p.h / 2 + 10, z }; MA.app.view.resize() }, [key, z]);
  await settle(page);
}

(async () => {
  const browser = await chromium.launch({ executablePath: process.env.CHROMIUM_PATH });
  const fixture = JSON.parse(fs.readFileSync(FIXTURE, 'utf8'));

  // ---- desktop, light: zoom levels, panels and the progress loop ----
  {
    const { ctx, page } = await open(browser, { progress: fixture, name: 'desktop-light' });
    check(await app(page, () => document.documentElement.scrollHeight <= innerHeight && getComputedStyle(document.body).overflow === 'hidden'), 'no page scroll');
    const size = await app(page, () => { const c = document.getElementById('map'); return [c.clientWidth, c.clientHeight, innerWidth, innerHeight] });
    check(size[0] === size[2] && size[1] === size[3], 'map canvas fills the viewport', size.join(','));
    check(await app(page, () => MA.app.view.v.cam.z >= 2), 'home view is zoomed in (2+ screen px per art px)');
    check(await app(page, () => { const c = MA.app.view.v.cam, p = MA.app.world.provinces.find(q => q.key === 'basic-analysis'); return c.x > p.x - 100 && c.x < p.x + p.w + 100 }), 'returning player starts in the region in progress');
    await shot(page, 'desktop-light-mid.png');

    // Zoom by keys, anchored at the centre, then snapped to whole pixels.
    const z0 = (await cam(page)).z;
    await page.keyboard.press('+'); await settle(page);
    const z1 = (await cam(page)).z;
    check(z1 > z0 && Math.abs(z1 - Math.round(z1)) < 1e-6, 'key + zooms in to a whole-pixel scale', z0 + ' -> ' + z1);
    await page.keyboard.press('+'); await settle(page);
    await shot(page, 'desktop-light-near.png');
    // Wheel zoom keeps the point under the cursor fixed.
    const before = await app(page, () => MA.app.view.toWorld(500, 400));
    await page.mouse.move(500, 400); await page.mouse.wheel(0, 240); await wait(60);
    const after = await app(page, () => MA.app.view.toWorld(500, 400));
    check(Math.hypot(before[0] - after[0], before[1] - after[1]) < 2, 'wheel zoom anchored at the cursor', JSON.stringify([before, after]));
    await settle(page);
    // Drag pans; arrow keys pan.
    const c0 = await cam(page);
    await page.mouse.move(700, 500); await page.mouse.down(); await page.mouse.move(600, 450, { steps: 5 }); await page.mouse.up(); await settle(page);
    const c1 = await cam(page);
    check(c1.x > c0.x && c1.y > c0.y, 'drag pans the map', JSON.stringify([c0, c1]));
    await page.focus('#map'); await page.keyboard.press('ArrowLeft'); await settle(page);
    check((await cam(page)).x < c1.x, 'arrow key pans');
    await page.click('#zoomOut'); await settle(page);
    check((await cam(page)).z < c1.z, 'zoom-out button');
    // Fit (0): the whole map in view.
    await page.keyboard.press('0'); await settle(page);
    const fit = await app(page, () => { const v = MA.app.view.v; return v.cam.z <= Math.min(v.w / MA.app.world.W, v.h / MA.app.world.H) + 1e-6 });
    check(fit, 'key 0 fits the whole map');
    await shot(page, 'desktop-light-far.png');

    // Locked region close up.
    const locked = await app(page, () => MA.app.map.regions.find(r => MA.app.map.game.state(r.key) === 'locked' && r.key === 'alg-geom') ? 'alg-geom' : MA.app.map.regions.find(r => MA.app.map.game.state(r.key) === 'locked').key);
    await lookAt(page, locked, 2);
    await shot(page, 'desktop-light-locked.png');

    // Hovering a road shows why it exists.
    await lookAt(page, 'basic-analysis', 3);
    const roadPt = await app(page, () => {
      const A = MA.app, r = A.world.roads.find(r => r.why && A.world.books.get(r.from).province === 'basic-analysis' && r.pts.length > 4);
      const [x, y] = r.pts[Math.floor(r.pts.length / 2)], [sx, sy] = A.view.toScreen(x, y);
      return { sx, sy, why: r.why };
    });
    await page.mouse.move(roadPt.sx, roadPt.sy); await wait(100);
    check(await page.isVisible('#tip') && (await page.textContent('#tip')).length > 0, 'road tooltip on hover', JSON.stringify(roadPt));
    await page.mouse.move(5, 450);

    // Search (Korean and English, chapter titles).
    await page.fill('#search', '선형대수');
    check(await page.locator('#results .result').count() > 0, 'search finds Korean or chapter text');
    await page.fill('#search', 'Lebesgue');
    check(await page.locator('#results .result').count() > 0, 'search finds English titles');
    await page.keyboard.press('Escape');
    await page.fill('#search', '');

    // Book panel, then clear a chapter: XP, unlock toast and quest progress.
    await app(page, () => MA.app.openBook('pugh', { fly: true })); await settle(page);
    await shot(page, 'desktop-light-book-panel.png');
    const xp0 = await total(page);
    const stageXP = await app(page, () => MA.app.map.books.get('pugh').next.xp);
    const locked0 = await app(page, () => MA.app.map.game.state('measure'));
    await page.click('[data-action=clear-next]');
    const quiz = page.getByRole('dialog');
    const grade = quiz.getByRole('button', { name: '채점하기' });
    check(await grade.isDisabled() && await total(page) === xp0, 'opening a challenge grants no XP');
    const questions = quiz.locator('fieldset');
    check([2, 3].includes(await questions.count()), 'a chapter draws two or three questions');
    await page.keyboard.press('Escape');
    check(!await quiz.count() && await total(page) === xp0, 'leaving a challenge preserves progress');
    await page.click('[data-stage="4"]');
    async function answerQuiz(shouldPass) {
      const keys = await app(page, () => MA.challenge.bank('pugh', 4).map(q => [q.prompt, q.answer]));
      for (const [i, group] of (await questions.all()).entries()) {
        const prompt = (await group.locator('legend').textContent()).replace(/^\d+\. /, '');
        const correct = keys.find(([text]) => text === prompt)[1];
        for (const choice of await group.getByRole('radio').all()) {
          if (((await choice.inputValue()) === correct) === (shouldPass || i > 0)) {
            await choice.check(); break;
          }
        }
      }
      await grade.click();
    }
    await answerQuiz(false);
    check(await quiz.getByRole('heading', { name: '오답 풀이' }).isVisible() && await total(page) === xp0,
      'one wrong answer opens explanations and earns zero XP');
    await quiz.getByRole('button', { name: '다시 도전' }).click();
    await answerQuiz(true);
    await wait(300);
    const xp1 = await total(page);
    check(xp1 === xp0 + stageXP, 'clearing a chapter adds its XP', xp0 + ' + ' + stageXP + ' = ' + xp1);
    check(locked0 === 'locked' && await app(page, () => MA.app.map.game.state('measure')) === 'unlocked', 'measure theory unlocks');
    const toasts = await page.locator('#toasts .toast').allTextContents();
    check(toasts.some(t => t.includes('새 지역 개방')), 'unlock toast shown', JSON.stringify(toasts));
    check(toasts.some(t => t.includes('+' + stageXP + ' XP')), 'XP toast shown');
    check((await page.textContent('#xptext')).includes('총 ' + xp1 + ' XP'), 'HUD shows the new total');
    // Clearing the same chapter again earns nothing.
    const n = await app(page, () => { const s = MA.app.cat.byId.get('pugh').stages.find(s => s.n in MA.app.progress.cleared.pugh); return s.n });
    await app(page, n => MA.app.toggleStage('pugh', n, true), n);
    check(await total(page) === xp1, 'a cleared chapter earns once');
    await shot(page, 'desktop-light-after-clear.png');
    await wait(4500);

    // Quest log: progress moved with the new XP.
    await page.keyboard.press('q'); await wait(200);
    const log = await page.textContent('#panelBody');
    const baXP = await app(page, () => MA.app.map.region('basic-analysis').xp);
    check(log.includes('(' + baXP + '/'), 'quest log shows updated field progress', 'basic-analysis ' + baXP);
    await shot(page, 'desktop-light-quests.png');
    // Bookshelf and field list.
    await page.keyboard.press('b'); await wait(200);
    check(await page.locator('#panelBody .shelf .cover').count() >= 2, 'bookshelf lists cleared books');
    await shot(page, 'desktop-light-shelf.png');
    await page.keyboard.press('l'); await wait(200);
    check(await page.locator('#panelBody .line').count() >= 30, 'field list fallback lists the fields');
    await page.keyboard.press('Escape');

    // Export, reset, import: the round trip restores the same progress.
    await page.click('#btnData'); await wait(200);
    const [download] = await Promise.all([page.waitForEvent('download'), page.click('#exportBtn')]);
    const file = path.join(OUT, 'exported-progress.json'); await download.saveAs(file);
    const exported = JSON.parse(fs.readFileSync(file, 'utf8'));
    const stored = await app(page, key => JSON.parse(localStorage.getItem(key)), KEY);
    check(JSON.stringify(exported) === JSON.stringify(stored), 'export matches stored progress');
    await page.click('#resetBtn'); await page.click('[data-dialog=true]'); await wait(300);
    check(await total(page) === 0, 'reset clears progress');
    await page.setInputFiles('#importFile', file); await page.click('[data-dialog=true]'); await wait(500);
    check(await total(page) === xp1, 'import restores progress', String(await total(page)));
    const again = await app(page, key => JSON.parse(localStorage.getItem(key)), KEY);
    check(JSON.stringify(again.cleared) === JSON.stringify(exported.cleared), 'import round trip is exact');
    // Clipboard copy, then import by pasting into the textarea.
    await page.click('#btnData'); await wait(150);
    await page.click('#copyBtn'); await wait(200);
    const copied = await app(page, () => navigator.clipboard.readText()).catch(() => null);
    check(copied && JSON.parse(copied).cleared && JSON.stringify(JSON.parse(copied).cleared) === JSON.stringify(exported.cleared), 'copy puts the progress JSON on the clipboard');
    await page.click('#resetBtn'); await page.click('[data-dialog=true]'); await wait(300);
    await page.click('#btnData'); await wait(150);
    await page.fill('#importText', fs.readFileSync(file, 'utf8')); await page.click('#importTextBtn'); await page.click('[data-dialog=true]'); await wait(400);
    check(await total(page) === xp1, 'import from pasted text restores progress');
    const storedBefore = await app(page, k => localStorage.getItem(k), KEY);
    await wait(3000); // let Chromium commit localStorage before the reload (it may swap processes; slower on a busy machine)
    await page.reload(); await page.waitForSelector('body[data-ready]');
    { const t = await total(page); const after = await app(page, k => localStorage.getItem(k), KEY); const dbg = [storedBefore.length, after.length, storedBefore === after, await app(page, () => JSON.stringify(MA.app.progress).length)]; if (t !== xp1) fs.writeFileSync(path.join(OUT, 'reload-debug.json'), JSON.stringify({ before: JSON.parse(storedBefore), after: JSON.parse(after) }, null, 1)); check(t === xp1, 'progress survives a reload', t + ' vs ' + xp1 + ' ' + JSON.stringify(dbg)) }
    await ctx.close();
  }

  // ---- desktop, dark ----
  {
    const { ctx, page } = await open(browser, { scheme: 'dark', progress: fixture, name: 'desktop-dark' });
    await shot(page, 'desktop-dark-mid.png');
    await page.keyboard.press('0'); await settle(page);
    await shot(page, 'desktop-dark-far.png');
    await lookAt(page, 'functional', 3);
    await shot(page, 'desktop-dark-near.png');
    await ctx.close();
  }

  // ---- a new player: the Tutorial Island and the tutorial card ----
  {
    const { ctx, page } = await open(browser, { progress: null, name: 'new-player' });
    const where = await app(page, () => { const t = MA.app.world.conts.find(c => c.key === 'tutorial'), c = MA.app.view.v.cam; return t ? c.x >= t.x - 50 && c.x <= t.x + t.w + 50 && c.y >= t.y - 200 && c.y <= t.y + t.h + 200 : null });
    check(where === true, 'a new player starts on the Tutorial Island');
    check(await page.isVisible('#tutorialCard'), 'tutorial card shown to a new player');
    await shot(page, 'desktop-light-new-player.png');
    await ctx.close();
  }

  // ---- phone, light and dark ----
  for (const scheme of ['light', 'dark']) {
    const { ctx, page } = await open(browser, { viewport: PHONE, scheme, phone: true, progress: fixture, name: 'phone-' + scheme });
    const vp = await app(page, () => [document.getElementById('map').clientWidth, document.getElementById('map').clientHeight, innerWidth, innerHeight]);
    check(vp[0] === vp[2] && vp[1] === vp[3], 'phone map fills the screen (' + scheme + ')');
    const small = await app(page, () => [...document.querySelectorAll('button:not([hidden])')].filter(b => b.offsetParent && (b.getBoundingClientRect().height < 44 || b.getBoundingClientRect().width < 44) && b.closest('#tools,#zoom')).length);
    check(small === 0, 'phone toolbar touch targets are at least 44px (' + scheme + ')');
    await shot(page, 'phone-' + scheme + '-mid.png');
    // Two-finger pinch zooms in around the pinch centre.
    const z0 = (await cam(page)).z;
    await page.evaluate(() => {
      const c = document.getElementById('map'), ev = (type, id, x, y) => c.dispatchEvent(new PointerEvent(type, { pointerId: id, clientX: x, clientY: y, pointerType: 'touch', bubbles: true, isPrimary: id === 1 }));
      ev('pointerdown', 1, 150, 400); ev('pointerdown', 2, 240, 400);
      for (let k = 1; k <= 6; k++) { ev('pointermove', 1, 150 - k * 10, 400); ev('pointermove', 2, 240 + k * 10, 400) }
      ev('pointerup', 1, 90, 400); ev('pointerup', 2, 300, 400);
    });
    await settle(page);
    check((await cam(page)).z > z0, 'pinch zooms in (' + scheme + ')');
    await shot(page, 'phone-' + scheme + '-near.png');
    await page.click('#zoomFit'); await settle(page);
    await require('./world-labels.cjs')(page);
    await shot(page, 'phone-' + scheme + '-far.png');
    await app(page, () => MA.app.openBook('pugh', { fly: true })); await settle(page);
    const sheet = await app(page, () => { const r = document.getElementById('panel').getBoundingClientRect(); return r.bottom >= innerHeight - 1 && r.left <= 0 && r.top > innerHeight * 0.3 });
    check(sheet, 'book panel is a bottom sheet on phones (' + scheme + ')');
    await shot(page, 'phone-' + scheme + '-book-panel.png');
    if (scheme === 'light') {
      await app(page, () => MA.app.openBook('velleman', { fly: true }));
      await page.click('[data-stage="1"]');
      const modal = page.getByRole('dialog');
      const fits = await modal.evaluate(el => el.getBoundingClientRect().width <= innerWidth && el.scrollWidth <= el.clientWidth);
      check(fits && await modal.getByRole('radio').count() >= 6, 'phone challenge fits and shows answer choices');
      await shot(page, 'phone-chapter-challenge.png');
      await modal.getByRole('button', { name: '나가기' }).click();
    }
    await page.click('#panelClose');
    await page.click('#btnQuests'); await wait(200);
    await shot(page, 'phone-' + scheme + '-quests.png');
    await ctx.close();
  }

  // ---- friends: share codes (synthetic cards only), validation, map marks, compare ----
  {
    const { ctx, page } = await open(browser, { progress: fixture, name: 'friends' });
    const mk = (id, nick, t, extra = {}) => ({ v: 1, id, nick, avatar: 3, title: '정착민', level: 5, totalXP: 900, fieldXP: { 'linear-algebra': 420, 'basic-analysis': 300, 'general-algebra': 180 },
      cleared: ['leon', 'abbott', 'anton'], reading: [['pugh', 2, 6], ['wade', 4, 14]], quests: ['first-steps'], updatedAt: t, books: 178, ...extra });
    const T1 = '2026-12-01T10:00:00.000Z', T2 = '2026-12-05T10:00:00.000Z', T0 = '2026-11-20T10:00:00.000Z';
    const a = mk('a1b2c3d4e5f60718', '수학하는 고양이', T1);
    const rt = await app(page, async c => { const code = await MA.friends.encode(c), r = await MA.friends.decode(code, MA.app.cat); return { code, card: r.card, want: MA.friends.sanitize(c, MA.app.cat) } }, a);
    check(rt.code.startsWith('MA1.z.') && JSON.stringify(rt.card) === JSON.stringify(rt.want), 'friend code round trip (compressed)', rt.code.slice(0, 20));
    const bad = await app(page, async code => {
      const D = c => MA.friends.decode(c, MA.app.cat).then(r => !!r.error);
      const mid = Math.floor(code.length / 2), flip = code.slice(0, mid) + (code[mid] === 'A' ? 'B' : 'A') + code.slice(mid + 1);
      const plain = o => 'MA1.j.' + btoa(unescape(encodeURIComponent(JSON.stringify(o)))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
      return { truncated: await D(code.slice(0, -12)), flipped: await D(flip), oversized: await D('MA1.j.' + 'A'.repeat(20000)), garbage: await D('hello world'), badChars: await D('MA1.z.!!!!'),
        badId: await D(plain({ v: 1, id: 'xyz', nick: 'n', updatedAt: '2026-12-01' })), noDate: await D(plain({ v: 1, id: 'a1b2c3d4e5f60718', nick: 'n' })), bomb: await D('MA1.z.' + 'A'.repeat(16000)) };
    }, rt.code);
    check(Object.values(bad).every(Boolean), 'tampered, oversized and garbage codes are rejected', JSON.stringify(bad));
    // Add through the UI with HTML in the nickname: shown as text, never parsed.
    const evil = mk('0f0e0d0c0b0a0908', '<img src=x onerror="window.__xss=1">', T1, { reading: [['pugh', 1, 6]] });
    const evilCode = await app(page, c => MA.friends.encode(c), evil);
    await page.keyboard.press('f'); await wait(150);
    await page.fill('#friendCode', evilCode); await page.click('#friendCheck'); await wait(300);
    await page.click('#friendAdd'); await wait(300);
    const shown = await app(page, () => ({ text: document.getElementById('panelBody').textContent, img: !!document.querySelector('#panel img[src="x"]'), xss: window.__xss === 1 }));
    check(shown.text.includes('<img src=x') && !shown.img && !shown.xss, 'HTML in a nickname is shown as text');
    const codeA = rt.code;
    await page.fill('#friendCode', codeA); await page.click('#friendCheck'); await wait(300); await page.click('#friendAdd'); await wait(300);
    check(await app(page, () => MA.friends.list(MA.app.progress).length) === 2, 'two friends added');
    const upd = await app(page, async ([c2, c0]) => [MA.app.addFriend(MA.friends.sanitize(c2, MA.app.cat)), MA.app.addFriend(MA.friends.sanitize(c0, MA.app.cat))], [{ ...a, totalXP: 1200, level: 6, updatedAt: T2 }, { ...a, updatedAt: T0 }]);
    check(upd[0] === 'updated' && upd[1] === 'older' && await app(page, () => MA.friends.list(MA.app.progress).find(f => f.id === 'a1b2c3d4e5f60718').totalXP) === 1200, 'newer card replaces, older is ignored', JSON.stringify(upd));
    check(await app(page, () => ['social-first-friend', 'social-same-road'].every(id => MA.app.map.game.quests.find(q => q.id === id).done)), 'social quests: first friend and same road');
    await shot(page, 'desktop-light-friends.png');
    // Map marks and their toggle.
    check(await app(page, () => MA.app.view.v.friendMarks.size) > 0, 'friend marks on the map');
    await page.uncheck('[data-friend-toggle="a1b2c3d4e5f60718"]'); await page.uncheck('[data-friend-toggle="0f0e0d0c0b0a0908"]'); await wait(200);
    check(await app(page, () => MA.app.view.v.friendMarks.size) === 0, 'friend marks toggle off');
    await page.check('[data-friend-toggle="a1b2c3d4e5f60718"]'); await page.check('[data-friend-toggle="0f0e0d0c0b0a0908"]'); await wait(200);
    // Compare view and share card.
    await page.click('[data-compare="a1b2c3d4e5f60718"]'); await wait(200);
    check((await page.textContent('#panelBody')).includes('같이 가는 길'), 'compare view');
    await shot(page, 'desktop-light-compare.png');
    await page.keyboard.press('f'); await wait(150);
    await page.click('#shareBtn'); await wait(400);
    const code = await page.inputValue('#shareCode');
    check(code.startsWith('MA1.') && (await page.textContent('#panelBody')).includes('아래 내용만 공유됩니다'), 'share card shows what is shared and the code');
    const mine = await app(page, async c => (await MA.friends.decode(c, MA.app.cat)).card, code);
    check(mine && Object.keys(mine).sort().join() === 'avatar,books,cleared,fieldXP,id,level,nick,quests,reading,title,totalXP,updatedAt,v', 'shared card holds only the listed fields');
    await shot(page, 'desktop-light-share.png');
    await page.click('#copyCode'); await wait(150);
    check(await app(page, () => navigator.clipboard.readText()) === code, 'copy friend code');
    check(await app(page, async c => (await MA.friends.decode(c, MA.app.cat)).card && MA.app.addFriend((await MA.friends.decode(c, MA.app.cat)).card), code) === 'self', 'own card cannot be added as a friend');
    // Book panel lists friends; map shows pennants.
    await app(page, () => MA.app.openBook('leon')); await wait(150);
    check((await page.textContent('#panelBody')).includes('수학하는 고양이'), 'book panel lists friends who cleared it');
    await app(page, () => MA.app.closePanel());
    await lookAt(page, 'basic-analysis', 3);
    await shot(page, 'desktop-light-friend-pennants.png');
    // Export carries friends; remove one.
    check(await app(page, key => JSON.parse(localStorage.getItem(key)).friends.length, KEY) === 2, 'saved progress includes friends');
    await page.keyboard.press('f'); await wait(150);
    await page.click('[data-remove="0f0e0d0c0b0a0908"]'); await page.click('[data-dialog=true]'); await wait(200);
    check(await app(page, () => MA.friends.list(MA.app.progress).length) === 1, 'remove a friend');
    await ctx.close();
    // Phone layout of the friends panel.
    const ph = await open(browser, { viewport: PHONE, phone: true, progress: { ...fixture, friends: [a], showFriends: { [a.id]: true } }, name: 'phone-friends' });
    await ph.page.click('#btnFriends'); await wait(200);
    check(await ph.page.isVisible('#nickInput'), 'friends panel on phone');
    await shot(ph.page, 'phone-light-friends.png');
    await ph.ctx.close();
  }

  // ---- cover gallery: about 24 covers, real and procedural, with status overlays ----
  {
    const { ctx, page } = await open(browser, { progress: fixture, name: 'covers' });
    await page.evaluate(() => {
      const A = MA.app, books = A.cat.books, real = books.filter(b => b.cover && b.cover.image).slice(0, 12), made = books.filter(b => !(b.cover && b.cover.image)).slice(0, 12);
      const g = document.createElement('div');
      g.style.cssText = 'position:fixed;inset:0;z-index:99;background:#f1e2b8;display:flex;flex-wrap:wrap;gap:14px;padding:16px;align-content:flex-start;overflow:hidden';
      [...real, ...made].forEach((b, i) => {
        const cell = document.createElement('div'); cell.style.cssText = 'width:150px;font:11px Galmuri11;color:#2e2218;text-align:center';
        cell.append(MA.covers.element(b, 'big', i % 5 === 0 ? 'cleared' : i % 5 === 1 ? 'in-progress' : null));
        const t = document.createElement('div'); t.textContent = b.title.slice(0, 26) + (b.cover && b.cover.image ? '' : ' *'); cell.append(t); g.append(cell);
      });
      document.body.append(g);
    });
    await wait(800);
    await shot(page, 'covers-gallery.png');
    await ctx.close();
  }

  await browser.close();
  check(errors.length === 0, 'no console errors', errors.join('\n'));
  console.log(`\n${passes} passed, ${failures} failed. Screenshots: ${OUT}`);
  process.exit(failures ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1) });
