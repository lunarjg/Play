// End-to-end check of the Math Atlas website in Chromium, loaded from file:// with synthetic
// fixture progress. Run: NODE_PATH=$(npm root -g) node site/tests/site.test.cjs
// Screenshots go to $SHOTS (default: <tmp>/math-atlas-shots).
'use strict';
const { chromium } = require('playwright');
const path = require('path'), fs = require('fs'), os = require('os');

const SITE = 'file://' + path.resolve(__dirname, '..', 'index.html');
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
  const ctx = await browser.newContext({ viewport, colorScheme: scheme, deviceScaleFactor: phone ? 2 : 1, isMobile: phone, hasTouch: phone, acceptDownloads: true });
  // Seed progress once per context (a marker in localStorage stops reseeding on reload).
  await ctx.addInitScript(([key, json]) => {
    if (location.protocol === 'file:' && !localStorage.getItem('test-seeded')) { localStorage.setItem('test-seeded', '1'); if (json) localStorage.setItem(key, json); else localStorage.removeItem(key) }
  }, [KEY, progress ? JSON.stringify(progress) : null]);
  const page = await ctx.newPage();
  page.on('console', m => { if (m.type() === 'error') errors.push(name + ': ' + m.text()) });
  page.on('pageerror', e => errors.push(name + ': ' + e.message));
  page.on('dialog', d => d.accept());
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
  const browser = await chromium.launch();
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
    await page.click('#resetBtn'); await wait(300);
    check(await total(page) === 0, 'reset clears progress');
    await page.setInputFiles('#importFile', file); await wait(500);
    check(await total(page) === xp1, 'import restores progress', String(await total(page)));
    const again = await app(page, key => JSON.parse(localStorage.getItem(key)), KEY);
    check(JSON.stringify(again.cleared) === JSON.stringify(exported.cleared), 'import round trip is exact');
    await page.reload(); await page.waitForSelector('body[data-ready]');
    { const t = await total(page); check(t === xp1, 'progress survives a reload', t + ' vs ' + xp1) }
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
    await shot(page, 'phone-' + scheme + '-far.png');
    await app(page, () => MA.app.openBook('pugh', { fly: true })); await settle(page);
    const sheet = await app(page, () => { const r = document.getElementById('panel').getBoundingClientRect(); return r.bottom >= innerHeight - 1 && r.left <= 0 && r.top > innerHeight * 0.3 });
    check(sheet, 'book panel is a bottom sheet on phones (' + scheme + ')');
    await shot(page, 'phone-' + scheme + '-book-panel.png');
    await page.click('#panelClose');
    await page.click('#btnQuests'); await wait(200);
    await shot(page, 'phone-' + scheme + '-quests.png');
    await ctx.close();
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
