// App shell: routing, library (문서), favorites, search, settings and Drive sync.

import { DEFAULT_CLIENT_ID, APP_VERSION } from './config.js';
import { settings, saveSettings, library, localFiles, docState, updateDocState, allDocStates, cache, idb, kv } from './store.js';
import * as drive from './drive.js';
import { makeCover, openPdf, extractText } from './pdf.js';
import { Viewer } from './viewer.js';
import { icon, hydrateIcons, LOGO } from './icons.js';
import { $, $$, esc, toast, actionSheet, dialog, modalPage, fmtDate, fmtAgo, fmtSize, coverColor } from './ui.js';

if (!settings.clientId && DEFAULT_CLIENT_ID) saveSettings({ clientId: DEFAULT_CLIENT_ID });

// Inside the Android app (android/) sign-in goes through Play services: no web client ID needed.
const NATIVE = drive.native;
const PACKAGE = NATIVE ? NATIVE.packageName() : '';
const configured = () => !!NATIVE || !!settings.clientId;
const driveUsable = () => navigator.onLine && drive.isConnected() && (drive.hasValidToken() || !!NATIVE);

const ROOT = 'root';
const LOCAL_FOLDER = 'v:local';
const DEMO_FOLDER = 'v:demo';
const DEMOS = [
  { id: 'demo:lecture', name: '선형대수 강의 노트', url: 'demo/lecture.pdf', modifiedTime: '2026-09-22T09:30:00Z', size: 139485 },
  { id: 'demo:planner', name: '2026 디지털 플래너', url: 'demo/planner.pdf', modifiedTime: '2026-09-27T21:10:00Z', size: 29238 },
];

const main = $('#main');
const status = { syncing: false, detail: '', error: '', reauth: kv.get('needsReauth', false) };
let currentRoute = null;
let openedFromApp = false;
const scrollMemory = new Map();

// ====================================================================== data
function snapshot() {
  return library.get() || { folders: {}, files: {}, syncedAt: 0 };
}

function demoVisible() {
  return !drive.isConnected() && !kv.get('hideDemo', false);
}

/**
 * Drive notes/folders deleted from the list: {id: modifiedTime | true}. The Drive original is
 * untouched (read-only access). A hidden note that gets edited again on the iPad shows up again.
 */
function hiddenMap() {
  return kv.get('hidden', {});
}
function isHiddenItem(item, hidden = hiddenMap()) {
  const v = hidden[item.id];
  return v === true || (v !== undefined && v === item.modifiedTime);
}

function allFolders() {
  const lib = snapshot();
  const hidden = hiddenMap();
  const visible = {};
  const reachable = (id, depth = 0) => {
    if (id === ROOT) return true;
    if (id in visible) return visible[id];
    const f = lib.folders[id];
    visible[id] = !!f && depth < 60 && !isHiddenItem(f, hidden) && reachable(f.parent, depth + 1);
    return visible[id];
  };
  const out = {};
  for (const id of Object.keys(lib.folders)) if (reachable(id)) out[id] = lib.folders[id];
  if (Object.keys(localFiles.get()).length) out[LOCAL_FOLDER] = { id: LOCAL_FOLDER, name: '이 기기에서 가져옴', parent: ROOT, virtual: true };
  if (demoVisible()) out[DEMO_FOLDER] = { id: DEMO_FOLDER, name: '샘플 노트', parent: ROOT, virtual: true };
  return out;
}

function allFiles() {
  const lib = snapshot();
  const hidden = hiddenMap();
  const folders = allFolders();
  const out = {};
  for (const f of Object.values(lib.files)) {
    if (!isHiddenItem(f, hidden) && (f.parent === ROOT || folders[f.parent])) out[f.id] = f;
  }
  for (const f of Object.values(localFiles.get())) out[f.id] = { ...f, parent: LOCAL_FOLDER, source: 'local' };
  if (demoVisible()) for (const d of DEMOS) out[d.id] = { ...d, parent: DEMO_FOLDER, source: 'demo' };
  return out;
}

function findFile(id) {
  return allFiles()[id] || null;
}

function folderPath(folderId, folders = allFolders()) {
  const names = [];
  let f = folders[folderId];
  let guard = 0;
  while (f && guard++ < 50) {
    names.unshift(f.name);
    f = folders[f.parent];
  }
  return names;
}

function sortItems(items) {
  const byName = (a, b) => a.name.localeCompare(b.name, 'ko', { numeric: true });
  if (settings.sort === 'name') return items.sort(byName);
  return items.sort((a, b) => (b.modifiedTime || '').localeCompare(a.modifiedTime || '') || byName(a, b));
}

function childrenOf(folderId) {
  const folders = Object.values(allFolders()).filter((f) => f.parent === folderId);
  const files = Object.values(allFiles()).filter((f) => f.parent === folderId);
  const virt = folders.filter((f) => f.virtual);
  const real = folders.filter((f) => !f.virtual);
  return { folders: [...virt, ...sortItems(real)], files: sortItems(files) };
}

function countIn(folderId) {
  const folders = Object.values(allFolders()).filter((f) => f.parent === folderId).length;
  const files = Object.values(allFiles()).filter((f) => f.parent === folderId).length;
  return folders + files;
}

// ====================================================================== PDF access
/** True on Wi‑Fi (or wired). The app asks Android; browsers use the Network Information API. */
function onWifi() {
  if (NATIVE && NATIVE.isWifi) return NATIVE.isWifi();
  const c = navigator.connection;
  if (!c || !c.type || c.type === 'unknown' || c.type === 'other') return true; // can't tell
  return c.type === 'wifi' || c.type === 'ethernet';
}

function canAutoDownload() {
  if (!settings.autoDownload) return false;
  const c = navigator.connection;
  if (c && c.saveData) return false;
  if ((settings.wifiOnly || settings.syncWifiOnly) && !onWifi()) return false;
  return true;
}

async function getPdf(f, onProgress) {
  if (f.source === 'demo') {
    const res = await fetch(f.url);
    if (!res.ok) throw new Error('샘플 파일을 불러오지 못했습니다.');
    return res.blob();
  }
  if (f.source === 'local') {
    const b = await cache.getPdf(f.id);
    if (!b) throw new Error('기기에 저장된 파일을 찾을 수 없습니다.');
    return b;
  }
  if (cache.isFresh(f)) {
    const b = await cache.getPdf(f.id);
    if (b) return b;
  }
  const cachedInfo = cache.info(f.id);
  if (driveUsable()) {
    try {
      const blob = await drive.download(f.id, { size: f.size, onProgress });
      await cache.putPdf(f.id, blob, f.modifiedTime);
      queueCover(f);
      return blob;
    } catch (e) {
      if (!cachedInfo) throw e;
      console.warn(e);
    }
  }
  if (cachedInfo) {
    const b = await cache.getPdf(f.id);
    if (b) {
      toast(navigator.onLine ? '최신 버전을 받을 수 없어 저장된 버전을 표시합니다' : '오프라인 · 저장된 버전을 표시합니다');
      return b;
    }
  }
  if (!navigator.onLine) throw new Error('오프라인 상태이고 이 노트의 저장된 사본이 없습니다.');
  const err = new Error('Google 드라이브 연결이 만료되었습니다. 다시 연결해 주세요.');
  err.auth = true;
  throw err;
}

// ====================================================================== covers
const coverURLs = new Map(); // id -> {url, modifiedTime}
const coverQueue = [];
let coverBusy = false;

async function coverURL(f) {
  const mem = coverURLs.get(f.id);
  if (mem) return mem;
  const rec = await idb.get('covers', f.id).catch(() => null);
  if (!rec) return null;
  const v = { url: URL.createObjectURL(rec.blob), modifiedTime: rec.modifiedTime, pages: rec.pages };
  coverURLs.set(f.id, v);
  return v;
}

function queueCover(f) {
  if (!coverQueue.some((x) => x.id === f.id)) coverQueue.push(f);
  pumpCovers();
}

async function pumpCovers() {
  if (coverBusy) return;
  coverBusy = true;
  try {
    while (coverQueue.length) {
      const f = coverQueue.shift();
      try {
        const existing = await idb.get('covers', f.id);
        if (existing && existing.modifiedTime === f.modifiedTime) continue;
        let blob;
        if (f.source === 'demo') blob = await (await fetch(f.url)).blob();
        else if (f.source === 'local' || cache.isFresh(f)) blob = await cache.getPdf(f.id);
        if (!blob) continue;
        const { blob: jpeg, pages } = await makeCover(blob);
        await idb.put('covers', f.id, { blob: jpeg, modifiedTime: f.modifiedTime, pages });
        const old = coverURLs.get(f.id);
        if (old) URL.revokeObjectURL(old.url);
        coverURLs.delete(f.id);
        refreshCells(f.id);
      } catch (e) {
        console.warn('cover failed', f.name, e);
      }
    }
  } finally {
    coverBusy = false;
  }
}

async function fillCover(cell, f) {
  const img = $('img', cell);
  if (!img) return;
  const c = await coverURL(f);
  if (c) {
    img.src = c.url;
    if (c.pages) {
      const pc = $('.pagecount', cell);
      if (pc) pc.textContent = `${c.pages}페이지`;
    }
    if (c.modifiedTime !== f.modifiedTime && (f.source !== 'drive' || cache.isFresh(f))) queueCover(f);
    return;
  }
  if (f.source !== 'drive' || cache.isFresh(f)) queueCover(f);
  else if (f.thumb) {
    img.referrerPolicy = 'no-referrer';
    img.src = f.thumb;
  }
}

// ====================================================================== background download
let prefetching = false;
async function prefetch() {
  if (prefetching || !driveUsable()) return;
  prefetching = true;
  try {
    const files = sortItems(Object.values(allFiles()).filter((f) => f.source === 'drive'));
    for (const f of files) {
      if (cache.isFresh(f)) { queueCover(f); continue; }
      if (!canAutoDownload() || !driveUsable()) continue;
      status.detail = `노트 받는 중 · ${f.name}`;
      renderStatus();
      try {
        const blob = await drive.download(f.id, { size: f.size });
        await cache.putPdf(f.id, blob, f.modifiedTime);
        queueCover(f);
        refreshCells(f.id);
      } catch (e) {
        console.warn('prefetch failed', f.name, e);
        if (e instanceof drive.AuthError) break;
      }
    }
  } finally {
    prefetching = false;
    status.detail = '';
    renderStatus();
  }
}

// ====================================================================== sync
function markReauth(v) {
  status.reauth = v;
  kv.set('needsReauth', v);
}

let lastNativeSilent = 0;
function trySilentAuth() {
  if (NATIVE) {
    // Same guard as the web redirect: at most one silent attempt every 2 minutes, so a token
    // that Drive keeps rejecting can't cause a sync → 401 → re-auth → sync loop.
    if (Date.now() - lastNativeSilent < 120_000) return false;
    lastNativeSilent = Date.now();
    drive.nativeAuthorize(false).then((r) => {
      markReauth(!r.ok);
      if (r.ok) sync();
      else renderStatus();
    });
    return true;
  }
  // Avoid redirect loops: at most one silent attempt every 2 minutes.
  const last = Number(sessionStorage.getItem('gnv.silentAt') || 0);
  if (Date.now() - last < 120_000) return false;
  sessionStorage.setItem('gnv.silentAt', String(Date.now()));
  drive.startAuth({ silent: true, returnTo: location.hash });
  return true;
}

async function sync({ manual = false } = {}) {
  if (status.syncing) return;
  if (!configured()) { if (manual) openSetupGuide(); return; }
  if (!drive.isConnected()) { if (manual) connectDrive(); return; }
  if (!navigator.onLine) { if (manual) toast('오프라인 상태입니다'); renderStatus(); return; }
  if (settings.syncWifiOnly && !onWifi()) {
    if (!manual) { status.waitWifi = true; renderStatus(); return; }
    const ok = await dialog({ title: 'Wi‑Fi에 연결되어 있지 않습니다', message: '모바일 데이터로 지금 동기화할까요?', okText: '동기화' });
    if (!ok) return;
  }
  status.waitWifi = false;
  if (!drive.hasValidToken() && !NATIVE) {
    if (viewer.isOpen && !manual) return; // don't yank the reader away with a redirect
    if (manual) sessionStorage.removeItem('gnv.silentAt');
    if (!trySilentAuth() && manual) connectDrive();
    return;
  }
  if (!settings.rootId) {
    if (!rootPickerOpen) await pickRootAutomatically();
    if (!settings.rootId) return;
  }
  status.syncing = true;
  status.error = '';
  status.detail = '';
  renderStatus();
  try {
    if (!drive.account()) drive.fetchAccount().then(() => currentRoute && currentRoute.tab === 'settings' && render()).catch(() => {});
    const { folders, files } = await drive.listTree(settings.rootId, (n) => {
      status.detail = `폴더 ${n}개 확인함`;
      renderStatus();
    });
    for (const x of [...Object.values(folders), ...Object.values(files)]) {
      if (x.parent === settings.rootId) x.parent = ROOT;
    }
    library.set({ rootId: settings.rootId, folders, files, syncedAt: Date.now() });
    markReauth(false);
    // Drop offline copies of notes that were deleted from Drive.
    for (const id of cache.ids()) {
      if (!id.startsWith('local:') && !files[id]) cache.remove(id);
    }
    if (currentRoute && !currentRoute.doc) render({ keepScroll: true });
    const open = viewer.meta;
    if (open && open.source === 'drive' && files[open.id] && files[open.id].modifiedTime !== open.modifiedTime) {
      toast('이 노트의 새 버전이 있습니다', { action: '새로고침', onAction: () => reloadOpenDoc() });
    }
    prefetch();
  } catch (e) {
    console.error(e);
    if (e instanceof drive.AuthError) {
      if (!viewer.isOpen && trySilentAuth()) return;
      markReauth(true);
    } else {
      status.error = e.message || String(e);
      if (manual) toast(status.error);
    }
  } finally {
    status.syncing = false;
    renderStatus();
  }
}

let rootPickerOpen = false;
async function pickRootAutomatically() {
  if (rootPickerOpen) return;
  rootPickerOpen = true; // held until the picker below closes (or we picked a folder ourselves)
  try {
    const named = await drive.findNoteFolders();
    if (named.length === 1) {
      saveSettings({ rootId: named[0].id, rootName: named[0].name });
      toast(`‘${named[0].name}’ 폴더를 노트 폴더로 선택했습니다`);
      rootPickerOpen = false;
      return;
    }
    // No (or several) note-app folders by name: also suggest the folders holding the most PDFs.
    openFolderPicker(suggestFolders(), () => { rootPickerOpen = false; });
  } catch (e) {
    rootPickerOpen = false;
    if (e instanceof drive.AuthError) markReauth(true);
    else toast(e.message);
  }
}

const AUTH_ERRORS = {
  developer_error: '앱이 Google Cloud에 등록되지 않았습니다. 설정 방법의 패키지 이름과 SHA-1을 확인하세요.',
  network_error: '네트워크 오류로 연결하지 못했습니다',
  canceled: '',
  superseded: '',
};

function connectDrive() {
  if (!configured()) { openSetupGuide(); return; }
  if (!navigator.onLine) { toast('인터넷에 연결되어 있지 않습니다'); return; }
  if (NATIVE) {
    drive.nativeAuthorize(true).then((r) => {
      if (r.ok) {
        markReauth(false);
        toast('Google 드라이브에 연결했습니다');
        drive.fetchAccount().then(() => currentRoute && currentRoute.tab === 'settings' && render({ keepScroll: true })).catch(() => {});
        render({ keepScroll: true });
        sync();
        return;
      }
      const msg = r.error in AUTH_ERRORS ? AUTH_ERRORS[r.error] : '연결하지 못했습니다: ' + r.error;
      if (msg) toast(msg);
      if (r.error === 'developer_error') openSetupGuide();
    });
    return;
  }
  drive.startAuth({ silent: false, returnTo: location.hash || '#/docs' });
}

// ====================================================================== routing
function parseRoute() {
  const h = decodeURIComponent(location.hash.replace(/^#\/?/, ''));
  const [a, b, c] = h.split('/');
  if (a === 'doc' && b) return { doc: b, page: parseInt(c, 10) || 0 };
  if (a === 'fav') return { tab: 'fav' };
  if (a === 'search') return { tab: 'search' };
  if (a === 'settings') return { tab: 'settings' };
  return { tab: 'docs', folder: b || ROOT };
}

function routeKey(r) {
  return r.tab + ':' + (r.folder || '');
}

function go(hash, { replace = false } = {}) {
  if (replace) location.replace(hash);
  else location.hash = hash;
}

function onRoute() {
  const r = parseRoute();
  if (r.doc) {
    if (!currentRoute) { currentRoute = { tab: 'docs', folder: ROOT }; render(); }
    openDoc(r.doc, r.page);
    return;
  }
  if (viewer.isOpen) {
    viewer.close();
    refreshCells();
  }
  if (currentRoute && !currentRoute.doc) scrollMemory.set(routeKey(currentRoute), main.scrollTop);
  const same = currentRoute && routeKey(currentRoute) === routeKey(r);
  if (selecting && !same) { selecting = false; selected.clear(); document.body.classList.remove('selecting'); renderSelbar(); }
  currentRoute = r;
  if (!same) render();
  main.scrollTop = scrollMemory.get(routeKey(r)) || 0;
}

function render({ keepScroll = false } = {}) {
  const r = currentRoute;
  const top = main.scrollTop;
  const tab = r.tab === 'fav' ? 'docs' : r.tab;
  $$('#tabbar a').forEach((a) => a.classList.toggle('on', a.dataset.tab === tab));
  if (r.tab === 'docs') renderDocs(r.folder);
  else if (r.tab === 'fav') renderFavorites();
  else if (r.tab === 'search') renderSearch();
  else if (r.tab === 'settings') renderSettings();
  hydrateIcons(main);
  if (keepScroll) main.scrollTop = top;
}

// ====================================================================== library screens
/** Short sync state for the header chip (tap it to sync now). */
function statusLine() {
  const warn = (ic, text) => `<span class="warn">${icon(ic)}<span>${esc(text)}</span></span>`;
  if (!configured()) return warn('cloudOff', '연결 전');
  if (status.syncing) return `<span class="spinner sm"></span><span>${status.detail ? '받는 중' : '동기화 중'}</span>`;
  if (!navigator.onLine) return `${icon('cloudOff')}<span>오프라인</span>`;
  if (status.waitWifi && settings.syncWifiOnly && !onWifi()) return `${icon('wifi')}<span>Wi‑Fi 대기</span>`;
  if (!drive.isConnected()) return `${icon('cloudOff')}<span>연결 안 됨</span>`;
  if (status.reauth) return warn('cloudOff', '다시 연결');
  if (status.error) return warn('cloudOff', '동기화 실패');
  const lib = snapshot();
  return `${icon('sync')}<span>${lib.syncedAt ? esc(fmtAgo(lib.syncedAt)) : '동기화'}</span>`;
}

function renderStatus() {
  $$('.syncline').forEach((el) => { el.innerHTML = statusLine(); });
  $$('[data-a=sync]').forEach((b) => b.classList.toggle('spinning', status.syncing));
  const banner = $('.banner-slot');
  if (banner) { banner.innerHTML = bannerHTML(); hydrateIcons(banner); }
}

function bannerHTML() {
  if (!configured()) {
    return `<div class="banner">
      <div class="banner-ic">${icon('google')}</div>
      <div class="banner-txt"><b>노트 폴더 연결하기</b><p>노트 앱의 PDF 자동 백업(Google 드라이브)을 연결하면 노트가 자동으로 동기화됩니다.</p></div>
      <button class="pill-btn" data-a="setup">설정</button></div>`;
  }
  if (!drive.isConnected()) {
    return `<div class="banner">
      <div class="banner-ic">${icon('google')}</div>
      <div class="banner-txt"><b>Google 드라이브 연결</b><p>노트가 있는 드라이브 폴더를 읽기 전용으로 가져옵니다.</p></div>
      <button class="pill-btn" data-a="connect">연결</button></div>`;
  }
  if (status.reauth) {
    return `<div class="banner warn">
      <div class="banner-ic">${icon('google')}</div>
      <div class="banner-txt"><b>Google 계정 다시 연결</b><p>보안을 위해 연결이 만료되었습니다. 저장된 노트는 계속 볼 수 있어요.</p></div>
      <button class="pill-btn" data-a="connect">연결</button></div>`;
  }
  return '';
}

function largeHeader({ title, back, actions = '', brand = false, sub = '' }) {
  const main = brand
    ? `<div class="brand">${LOGO}<span>${esc(title)}</span></div>`
    : `${back ? `<a class="ibtn back" href="${back.href}" aria-label="${esc(back.label)}">${icon('chevronLeft')}</a>` : ''}
       <div class="hdr-title">${sub ? `<small>${esc(sub)}</small>` : ''}<b>${esc(title)}</b></div>`;
  return `<header class="hdr"><div class="hdr-main">${main}</div><div class="hdr-actions">${actions}</div></header>`;
}

function folderSVG(color = 'var(--folder)') {
  return `<svg class="foldersvg" viewBox="0 0 120 90" aria-hidden="true">
    <path d="M6 14a8 8 0 0 1 8-8h30l9 9h53a8 8 0 0 1 8 8v53a8 8 0 0 1-8 8H14a8 8 0 0 1-8-8z" fill="${color}" opacity=".55"/>
    <path d="M6 28a8 8 0 0 1 8-8h92a8 8 0 0 1 8 8v48a8 8 0 0 1-8 8H14a8 8 0 0 1-8-8z" fill="${color}"/>
  </svg>`;
}

function folderCell(f) {
  const n = countIn(f.id);
  const special = f.id === LOCAL_FOLDER ? icon('phone') : f.id === DEMO_FOLDER ? icon('star') : '';
  return `<a class="item folder ${selected.has(f.id) ? 'sel' : ''}" data-fid="${esc(f.id)}" href="#/docs/${encodeURIComponent(f.id)}">
    <div class="thumb"><span class="selmark">${icon('check')}</span>${folderSVG(f.id === DEMO_FOLDER ? 'var(--folder-demo)' : 'var(--folder)')}${special ? `<span class="folder-badge">${special}</span>` : ''}</div>
    <div class="name"><span>${esc(f.name)}</span></div>
    <div class="meta">${n}개 항목</div>
  </a>`;
}

function fileBadges(f) {
  const st = docState(f.id);
  const updated = f.source === 'drive' && st.seenModified && st.seenModified !== f.modifiedTime;
  const notCached = f.source === 'drive' && !cache.isFresh(f);
  return { updated, notCached, fav: !!st.fav };
}

function docCell(f, { showPath = false, variant = '' } = {}) {
  const b = fileBadges(f);
  const st = docState(f.id);
  const path = showPath ? folderPath(f.parent).join(' › ') : '';
  const pct = st.lastPage && st.pages ? Math.min(100, Math.round((st.lastPage / st.pages) * 100)) : 0;
  const meta = variant === 'resume' && st.lastPage && st.pages ? `${st.lastPage} / ${st.pages}쪽 · ${fmtAgo(st.lastOpened)}` : (path || fmtDate(f.modifiedTime));
  return `<div class="item doc ${selected.has(f.id) ? 'sel' : ''}" data-id="${esc(f.id)}">
    <a class="thumb" href="#/doc/${encodeURIComponent(f.id)}" data-open>
      <span class="selmark">${icon('check')}</span>
      <div class="cover" style="--c:${coverColor(f.name)}">
        <img alt="" decoding="async" onload="this.parentNode.classList.add('has-img')" onerror="this.removeAttribute('src')">
        <div class="cover-ph"></div>
      </div>
      ${b.updated ? '<span class="newtag">NEW</span>' : ''}
      ${b.notCached ? `<span class="badge cloud" title="아직 받지 않음">${icon('cloud')}</span>` : ''}
      ${b.fav ? `<span class="badge fav">${icon('starFill')}</span>` : ''}
    </a>
    <button class="name" data-menu="${esc(f.id)}">${b.updated ? '<i class="newdot" title="업데이트됨"></i>' : ''}<span>${esc(f.name)}</span>${icon('chevronDown', 'chev')}</button>
    <div class="meta">${esc(meta)}${variant === 'resume' ? '' : '<span class="pagecount"></span>'}</div>
    ${pct ? `<div class="progress-line" title="${pct}% 읽음"><i style="width:${pct}%"></i></div>` : ''}
  </div>`;
}

function itemsHTML(folders, files, opts = {}) {
  const cls = settings.view === 'list' ? 'list' : 'grid';
  return `<div class="items ${cls}">${folders.map(folderCell).join('')}${files.map((f) => docCell(f, opts)).join('')}</div>`;
}

function hydrateCovers(root = main) {
  const files = allFiles();
  $$('.item.doc', root).forEach((cell) => {
    const f = files[cell.dataset.id];
    if (f) fillCover(cell, f);
  });
}

/** Re-render cells for one file (or all) after covers/cache changed. */
function refreshCells(id) {
  const files = allFiles();
  $$(id ? `.item.doc[data-id="${CSS.escape(id)}"]` : '.item.doc', main).forEach((cell) => {
    const f = files[cell.dataset.id];
    if (!f) return;
    const tmp = document.createElement('div');
    const shelf = cell.closest('[data-variant]');
    tmp.innerHTML = docCell(f, { showPath: cell.closest('[data-showpath]') !== null, variant: shelf ? shelf.dataset.variant : '' });
    const fresh = tmp.firstElementChild;
    cell.replaceWith(fresh);
    fillCover(fresh, f);
  });
}

function libActions() {
  if (selecting) return `<button class="textbtn strong" data-a="selectdone">완료</button>`;
  return `
    <button class="chip syncline" data-a="sync" aria-label="지금 동기화">${statusLine()}</button>
    <button class="textbtn" data-a="select">선택</button>
    <button class="ibtn" data-a="viewmenu" aria-label="보기 옵션">${icon('more')}</button>`;
}

// ---------------------------------------------------------------------- selection mode (선택)
let selecting = false;
const selected = new Set();

function setSelecting(on, firstId) {
  selecting = on;
  selected.clear();
  if (on && firstId) selected.add(firstId);
  document.body.classList.toggle('selecting', on);
  render({ keepScroll: true });
  renderSelbar();
}

function toggleSelected(id) {
  if (selected.has(id)) selected.delete(id); else selected.add(id);
  $$('.item', main).forEach((el) => {
    const iid = el.dataset.id || el.dataset.fid;
    el.classList.toggle('sel', selected.has(iid));
  });
  renderSelbar();
}

function renderSelbar() {
  let bar = $('#selbar');
  if (!bar) {
    bar = document.createElement('nav');
    bar.id = 'selbar';
    bar.className = 'selbar';
    $('#app').appendChild(bar);
    bar.addEventListener('click', onSelbarClick);
  }
  bar.hidden = !selecting;
  if (!selecting) return;
  const n = selected.size;
  const docsInView = $$('.item', main).length;
  bar.innerHTML = `
    <button class="textbtn" data-s="all">${n && n === docsInView ? '선택 해제' : '전체 선택'}</button>
    <span class="selcount">${n ? `${n}개 선택됨` : '항목 선택'}</span>
    <div class="selbar-actions">
      <button class="ibtn" data-s="fav" ${n ? '' : 'disabled'} aria-label="즐겨찾기">${icon('star')}</button>
      <button class="ibtn danger" data-s="delete" ${n ? '' : 'disabled'} aria-label="삭제">${icon('trash')}</button>
    </div>`;
}

function onSelbarClick(e) {
  const b = e.target.closest('[data-s]');
  if (!b) return;
  const act = b.dataset.s;
  if (act === 'all') {
    const ids = $$('.item', main).map((el) => el.dataset.id || el.dataset.fid);
    const all = selected.size === ids.length;
    selected.clear();
    if (!all) ids.forEach((id) => selected.add(id));
    $$('.item', main).forEach((el) => el.classList.toggle('sel', !all));
    renderSelbar();
  } else if (act === 'fav') {
    const files = allFiles();
    const docs = [...selected].filter((id) => files[id]);
    if (!docs.length) { toast('노트만 즐겨찾기에 추가할 수 있습니다'); return; }
    const makeFav = docs.some((id) => !docState(id).fav);
    docs.forEach((id) => updateDocState(id, { fav: makeFav }));
    toast(makeFav ? `${docs.length}개를 즐겨찾기에 추가했습니다` : `${docs.length}개를 즐겨찾기에서 제거했습니다`);
    setSelecting(false);
  } else if (act === 'delete') {
    confirmDelete([...selected]).then((done) => { if (done) setSelecting(false); });
  }
}

/** Ask, then delete: imported PDFs are removed from the phone, Drive items are hidden from the list. */
async function confirmDelete(ids) {
  const files = allFiles();
  const folders = allFolders();
  const items = ids.map((id) => files[id] || folders[id]).filter(Boolean);
  if (!items.length) return false;
  const isLocal = (x) => x.source === 'local' || x.id === LOCAL_FOLDER;
  const isDrive = (x) => x.source === 'drive' || (!x.virtual && !x.source);
  const lines = [];
  if (items.some(isLocal)) lines.push('휴대폰에서 가져온 PDF는 완전히 삭제됩니다.');
  if (items.some(isDrive)) lines.push('Google 드라이브 노트는 이 앱 목록에서만 사라지고 드라이브 원본은 그대로 남습니다. (설정 → 삭제한 항목 다시 보이기)');
  const title = items.length === 1 ? `‘${items[0].name}’ 삭제` : `${items.length}개 항목 삭제`;
  if (!(await dialog({ title, message: lines.join('\n'), okText: '삭제', danger: true }))) return false;
  await deleteItems(items);
  return true;
}

/** Items currently hidden with 삭제 (Drive notes/folders still in the backup, plus the samples). */
function hiddenEntries() {
  const lib = snapshot();
  const hidden = hiddenMap();
  const out = [];
  for (const [id, v] of Object.entries(hidden)) {
    const folder = lib.folders[id];
    const file = lib.files[id];
    if (folder && v === true) out.push({ id, kind: 'folder', name: folder.name, parent: folder.parent, modifiedTime: folder.modifiedTime });
    else if (file && isHiddenItem(file, hidden)) out.push({ id, kind: 'file', name: file.name, parent: file.parent, modifiedTime: file.modifiedTime });
  }
  if (kv.get('hideDemo', false) && !drive.isConnected()) out.push({ id: DEMO_FOLDER, kind: 'demo', name: '샘플 노트', parent: ROOT });
  return out.sort((a, b) => a.name.localeCompare(b.name, 'ko', { numeric: true }));
}

/** Folder path using every Drive folder, including hidden ones. */
function rawPath(folderId) {
  const folders = snapshot().folders;
  const names = [];
  for (let f = folders[folderId], guard = 0; f && guard < 60; f = folders[f.parent], guard++) names.unshift(f.name);
  return names;
}

function restoreHidden(ids) {
  const hidden = hiddenMap();
  for (const id of ids) {
    if (id === DEMO_FOLDER) kv.set('hideDemo', false);
    else delete hidden[id];
  }
  kv.set('hidden', hidden);
}

function openHiddenList() {
  // Forget entries for notes that were removed from Drive or reappeared after an edit.
  if (snapshot().syncedAt) {
    const keep = new Set(hiddenEntries().map((e) => e.id));
    const hidden = hiddenMap();
    for (const id of Object.keys(hidden)) if (!keep.has(id)) delete hidden[id];
    kv.set('hidden', hidden);
  }
  const { el } = modalPage({
    title: '삭제한 항목',
    body: '<div class="hiddenlist"></div>',
    rightButton: {
      label: '모두 복구',
      onClick: (done) => {
        const ids = hiddenEntries().map((e) => e.id);
        if (!ids.length) { done(); return; }
        restoreHidden(ids);
        toast(`${ids.length}개 항목을 복구했습니다`);
        done();
      },
    },
    onClose: () => render({ keepScroll: true }),
  });
  const box = $('.hiddenlist', el);
  const draw = () => {
    const entries = hiddenEntries();
    if (!entries.length) {
      box.innerHTML = `<div class="empty">${icon('check')}<b>삭제한 항목 없음</b><p>모두 복구되었습니다.</p></div>`;
      return;
    }
    const hidden = hiddenMap();
    box.innerHTML = `
      <p class="muted small pad">목록에서만 삭제된 항목입니다. Google 드라이브 원본은 그대로 있으며, 복구하면 문서 목록에 다시 나타납니다.</p>
      <div class="glist">${entries.map((e) => {
        const path = e.kind === 'demo' ? '연결 전 둘러보기용' : ['문서', ...rawPath(e.parent)].join(' › ');
        const parentHidden = e.kind !== 'demo' && rawPathIds(e.parent).some((pid) => hidden[pid] === true);
        return `<div class="glist-row">
          <span class="glist-ic ${e.kind === 'file' ? 'blue' : 'orange'}">${icon(e.kind === 'file' ? 'page' : 'folder')}</span>
          <span class="glist-label">${esc(e.name)}<small>${esc(path)}${e.modifiedTime && e.kind === 'file' ? ' · ' + esc(fmtDate(e.modifiedTime)) : ''}${parentHidden ? ' · 상위 폴더도 삭제됨' : ''}</small></span>
          <button class="pill-btn" data-restore="${esc(e.id)}">복구</button>
        </div>`;
      }).join('')}</div>`;
    $$('[data-restore]', box).forEach((b) => {
      b.onclick = () => {
        const e = entries.find((x) => x.id === b.dataset.restore);
        restoreHidden([e.id]);
        const blocked = e.kind !== 'demo' && rawPathIds(e.parent).find((pid) => hiddenMap()[pid] === true);
        toast(blocked
          ? `‘${e.name}’ 항목을 복구했습니다. 상위 폴더 ‘${snapshot().folders[blocked].name}’도 복구해야 보입니다`
          : `‘${e.name}’ 항목을 복구했습니다`);
        draw();
      };
    });
  };
  draw();
}

function rawPathIds(folderId) {
  const folders = snapshot().folders;
  const ids = [];
  for (let f = folders[folderId], guard = 0; f && guard < 60; f = folders[f.parent], guard++) ids.push(f.id);
  return ids;
}

async function deleteItems(items) {
  const hidden = hiddenMap();
  const locals = localFiles.get();
  const files = Object.values(allFiles());
  const insideFolder = (f, folderId) => {
    const folders = snapshot().folders;
    for (let p = f.parent, guard = 0; p && p !== ROOT && guard < 60; p = folders[p] && folders[p].parent, guard++) {
      if (p === folderId) return true;
    }
    return false;
  };
  const dropLocal = async (id) => { await cache.remove(id); delete locals[id]; };
  for (const it of items) {
    if (it.source === 'local') await dropLocal(it.id);
    else if (it.source === 'demo' || it.id === DEMO_FOLDER) kv.set('hideDemo', true);
    else if (it.id === LOCAL_FOLDER) { for (const id of Object.keys(locals)) await dropLocal(id); }
    else if (it.source === 'drive') { hidden[it.id] = it.modifiedTime; await cache.remove(it.id); }
    else {
      hidden[it.id] = true; // a Drive folder: hide it and drop offline copies inside
      for (const f of files) if (f.source === 'drive' && insideFolder(f, it.id)) await cache.remove(f.id);
    }
    updateDocState(it.id, { fav: false });
  }
  kv.set('hidden', hidden);
  localFiles.set(locals);
  toast(items.length === 1 ? '삭제했습니다' : `${items.length}개 항목을 삭제했습니다`);
  render({ keepScroll: true });
}

function renderDocs(folderId) {
  const folders = allFolders();
  const isRoot = folderId === ROOT;
  const folder = folders[folderId];
  if (!isRoot && !folder) { go('#/docs', { replace: true }); return; }
  const parent = !isRoot ? folder.parent : null;
  const back = isRoot ? null : {
    href: parent === ROOT ? '#/docs' : `#/docs/${encodeURIComponent(parent)}`,
    label: parent === ROOT ? '문서' : folders[parent] ? folders[parent].name : '뒤로',
  };
  const { folders: subs, files } = childrenOf(folderId);
  const empty = !subs.length && !files.length;
  const desk = isRoot && !selecting ? homeSections() : '';
  main.innerHTML = `
    ${isRoot
      ? largeHeader({ title: '노트 뷰어', brand: true, actions: libActions() })
      : largeHeader({ title: folder.name, back, sub: ['서재', ...folderPath(folder.parent)].join(' › '), actions: libActions() })}
    ${isRoot ? '<div class="banner-slot">' + bannerHTML() + '</div>' : ''}
    ${desk}
    ${desk && !empty ? '<div class="section-title"><span>모든 노트</span></div>' : ''}
    ${empty ? emptyHTML(isRoot) : itemsHTML(subs, files)}
  `;
  hydrateCovers();
}

/** Home "reading desk": continue reading, notes changed on the tablet, favorites. */
function homeSections() {
  const files = allFiles();
  const states = allDocStates();
  const recent = Object.entries(states)
    .filter(([id, st]) => st.lastOpened && files[id])
    .sort((a, b) => b[1].lastOpened - a[1].lastOpened)
    .slice(0, 10)
    .map(([id]) => files[id]);
  const updated = Object.values(files)
    .filter((f) => { const st = states[f.id] || {}; return f.source === 'drive' && st.seenModified && st.seenModified !== f.modifiedTime; })
    .sort((a, b) => (b.modifiedTime || '').localeCompare(a.modifiedTime || ''))
    .slice(0, 10);
  const favs = sortItems(Object.values(files).filter((f) => (states[f.id] || {}).fav));
  return [
    recent.length ? shelfHTML('이어 읽기', recent, 'resume') : '',
    updated.length ? shelfHTML('새로 바뀐 노트', updated, 'updated') : '',
    favs.length ? shelfHTML('즐겨찾기', favs.slice(0, 12), 'fav', favs.length > 3 ? '#/fav' : '') : '',
  ].join('');
}

function shelfHTML(title, files, variant, moreHref = '') {
  return `<div class="section-title"><span>${esc(title)}<span class="count">${files.length}</span></span>${moreHref ? `<a href="${moreHref}">모두 보기</a>` : ''}</div>
    <div class="items row" data-variant="${variant}">${files.map((f) => docCell(f, { variant })).join('')}</div>`;
}

function emptyHTML(isRoot) {
  if (!isRoot) return `<div class="empty">${icon('folder')}<b>빈 폴더</b><p>이 폴더에는 노트가 없습니다.</p></div>`;
  if (drive.isConnected() && !snapshot().syncedAt) return `<div class="empty"><div class="spinner"></div><b>노트를 불러오는 중</b></div>`;
  return `<div class="empty">${icon('docs')}<b>노트가 없습니다</b><p>노트 앱에서 Google 드라이브로 자동 백업을 켰는지, 백업 형식이 PDF인지 확인하세요.</p></div>`;
}

function renderFavorites() {
  const files = Object.values(allFiles()).filter((f) => docState(f.id).fav);
  main.innerHTML = `
    ${largeHeader({ title: '즐겨찾기', back: { href: '#/docs', label: '서재' }, actions: `<button class="ibtn" data-a="viewmenu" aria-label="보기 옵션">${icon('more')}</button>` })}
    ${files.length ? `<div data-showpath>${itemsHTML([], sortItems(files), { showPath: true })}</div>`
      : `<div class="empty">${icon('star')}<b>즐겨찾기 없음</b><p>노트 이름을 누르거나 길게 눌러 즐겨찾기에 추가하세요.</p></div>`}
  `;
  hydrateCovers();
}

// ---------------------------------------------------------------------- search tab
let searchQuery = '';
let fullTextResults = null;

function renderSearch() {
  main.innerHTML = `
    ${largeHeader({ title: '검색' })}
    <div class="searchwrap">
      <div class="searchfield big">${icon('search')}<input type="search" id="q" enterkeyhint="search" placeholder="노트 및 폴더 이름 검색" value="${esc(searchQuery)}" autocomplete="off"></div>
    </div>
    <div id="sresults"></div>`;
  const input = $('#q');
  input.addEventListener('input', () => { searchQuery = input.value; fullTextResults = null; renderSearchResults(); });
  input.addEventListener('keydown', (e) => { if (e.key === 'Enter') input.blur(); });
  renderSearchResults();
  if (!searchQuery) setTimeout(() => input.focus(), 50);
}

function renderSearchResults() {
  const box = $('#sresults');
  if (!box) return;
  const q = searchQuery.trim().toLowerCase();
  if (!q) {
    const recent = Object.entries(allDocStates())
      .filter(([id, s]) => s.lastOpened && findFile(id))
      .sort((a, b) => b[1].lastOpened - a[1].lastOpened)
      .slice(0, 8)
      .map(([id]) => findFile(id));
    box.innerHTML = recent.length ? `<h3 class="sechead">최근에 본 노트</h3><div data-showpath>${itemsHTML([], recent, { showPath: true })}</div>` : '';
    hydrateCovers(box);
    return;
  }
  const folders = Object.values(allFolders()).filter((f) => f.name.toLowerCase().includes(q));
  const files = Object.values(allFiles()).filter((f) => f.name.toLowerCase().includes(q));
  box.innerHTML = `
    ${folders.length || files.length ? `<h3 class="sechead">이름 일치 ${folders.length + files.length}개</h3><div data-showpath>${itemsHTML(sortItems(folders), sortItems(files), { showPath: true })}</div>` : '<p class="muted pad">이름이 일치하는 항목이 없습니다.</p>'}
    <h3 class="sechead">노트 내용</h3>
    <div id="ftresults">${fullTextResults ? fullTextHTML(fullTextResults) : `
      <button class="glist-btn" data-a="fulltext">${icon('search')} 저장된 노트 본문에서 ‘${esc(searchQuery.trim())}’ 검색</button>
      <p class="muted small pad">키보드로 입력한 텍스트와 PDF 텍스트만 검색됩니다. 손글씨는 검색되지 않을 수 있어요.</p>`}</div>`;
  hydrateCovers(box);
  hydrateIcons(box);
}

function fullTextHTML(results) {
  if (!results.length) return '<p class="muted pad">본문에서 찾지 못했습니다.</p>';
  return `<div class="glist">${results.map((r) => `
    <a class="glist-row ft" href="#/doc/${encodeURIComponent(r.id)}/${r.page + 1}">
      <span class="glist-label"><b>${esc(r.name)}</b> <small>${r.page + 1}페이지</small><br><span class="snippet">…${esc(r.before)}<mark>${esc(r.match)}</mark>${esc(r.after)}…</span></span>
      ${icon('chevronRight', 'chev')}
    </a>`).join('')}</div>`;
}

async function runFullText() {
  const q = searchQuery.trim();
  if (!q) return;
  const box = $('#ftresults');
  box.innerHTML = '<div class="empty small"><div class="spinner"></div><p>검색 중…</p></div>';
  const needle = q.toLowerCase();
  const results = [];
  // Only index up-to-date copies; a stale PDF would be stored under the new version's timestamp.
  const files = Object.values(allFiles()).filter((f) => f.source !== 'drive' || cache.isFresh(f));
  for (const f of files) {
    try {
      let rec = await idb.get('texts', f.id);
      if (!rec || rec.modifiedTime !== f.modifiedTime) {
        const blob = f.source === 'demo' ? await (await fetch(f.url)).blob() : await cache.getPdf(f.id);
        if (!blob) continue;
        const doc = await openPdf(blob);
        const pages = await extractText(doc);
        doc.destroy();
        rec = { modifiedTime: f.modifiedTime, pages };
        await idb.put('texts', f.id, rec);
      }
      rec.pages.forEach((t, page) => {
        const at = t.toLowerCase().indexOf(needle);
        if (at >= 0) results.push({ id: f.id, name: f.name, page, before: t.slice(Math.max(0, at - 20), at), match: t.slice(at, at + q.length), after: t.slice(at + q.length, at + q.length + 30) });
      });
    } catch (e) {
      console.warn('text search failed', f.name, e);
    }
    if (searchQuery.trim() !== q) return; // query changed meanwhile
  }
  fullTextResults = results;
  const cur = $('#ftresults');
  if (cur) { cur.innerHTML = fullTextHTML(results); hydrateIcons(cur); }
}

// ---------------------------------------------------------------------- settings tab
function renderSettings() {
  const hiddenCount = hiddenEntries().length;
  const acc = drive.account();
  const connected = drive.isConnected();
  const theme = settings.theme;
  main.innerHTML = `
    ${largeHeader({ title: '설정' })}
    <div class="settings">
      <h3 class="sechead">Google 드라이브</h3>
      <div class="glist">
        ${configured() ? `
        <div class="glist-row">
          <span class="glist-ic g">${icon('google')}</span>
          <span class="glist-label">${connected ? esc(acc ? acc.email : '연결됨') : '연결 안 됨'}${connected && acc && acc.name ? `<small>${esc(acc.name)}</small>` : ''}</span>
          <button class="pill-btn ${connected ? 'ghost' : ''}" data-a="${connected ? 'disconnect' : 'connect'}">${connected ? '연결 해제' : '연결'}</button>
        </div>
        <button class="glist-row" data-a="pickroot" ${connected ? '' : 'disabled'}>
          <span class="glist-ic blue">${icon('folder')}</span>
          <span class="glist-label">노트 폴더</span>
          <span class="glist-value">${esc(settings.rootName || '선택 안 됨')}</span>${icon('chevronRight', 'chev')}
        </button>
        <button class="glist-row" data-a="sync" ${connected ? '' : 'disabled'}>
          <span class="glist-ic green">${icon('sync')}</span>
          <span class="glist-label">지금 동기화</span>
          <span class="glist-value">${snapshot().syncedAt ? fmtAgo(snapshot().syncedAt) : ''}</span>
        </button>` : `
        <button class="glist-row" data-a="setup">
          <span class="glist-ic g">${icon('google')}</span>
          <span class="glist-label">연결 설정 시작하기<small>처음 한 번만 하면 됩니다 (약 5분)</small></span>${icon('chevronRight', 'chev')}
        </button>`}
      </div>

      <h3 class="sechead">동기화 및 다운로드</h3>
      <div class="glist">
        <label class="glist-row">
          <span class="glist-ic green">${icon('sync')}</span>
          <span class="glist-label">Wi‑Fi에서만 동기화<small>모바일 데이터에서는 자동으로 동기화하지 않습니다</small></span>
          <input type="checkbox" class="switch" data-set="syncWifiOnly" ${settings.syncWifiOnly ? 'checked' : ''}>
        </label>
        <label class="glist-row">
          <span class="glist-ic orange">${icon('download')}</span>
          <span class="glist-label">새 노트 자동 다운로드<small>오프라인에서도 볼 수 있게 미리 받아 둡니다</small></span>
          <input type="checkbox" class="switch" data-set="autoDownload" ${settings.autoDownload ? 'checked' : ''}>
        </label>
        <label class="glist-row">
          <span class="glist-ic blue">${icon('wifi')}</span>
          <span class="glist-label">Wi‑Fi에서만 자동 다운로드</span>
          <input type="checkbox" class="switch" data-set="wifiOnly" ${settings.wifiOnly ? 'checked' : ''}>
        </label>
        <div class="glist-row">
          <span class="glist-ic gray">${icon('hdd')}</span>
          <span class="glist-label">저장된 노트</span>
          <span class="glist-value">${cache.ids().length}개 · ${fmtSize(cache.totalBytes())}</span>
        </div>
        <button class="glist-row danger" data-a="clearcache">
          <span class="glist-ic red">${icon('trash')}</span>
          <span class="glist-label">오프라인 사본 모두 삭제</span>
        </button>
        ${hiddenCount ? `
        <button class="glist-row" data-a="hiddenlist">
          <span class="glist-ic gray">${icon('refresh')}</span>
          <span class="glist-label">삭제한 항목<small>목록에서 삭제한 노트·폴더를 골라서 복구합니다</small></span>
          <span class="glist-value">${hiddenCount}개</span>${icon('chevronRight', 'chev')}
        </button>` : ''}
      </div>

      <h3 class="sechead">이 기기</h3>
      <div class="glist">
        <button class="glist-row" data-a="import">
          <span class="glist-ic purple">${icon('plus')}</span>
          <span class="glist-label">휴대폰의 PDF 가져오기<small>다른 앱에서 내보낸 PDF를 직접 열 수 있어요</small></span>${icon('chevronRight', 'chev')}
        </button>
      </div>

      <h3 class="sechead">화면</h3>
      <div class="glist">
        <div class="glist-row">
          <span class="glist-ic indigo">${icon('moon')}</span>
          <span class="glist-label">테마</span>
          <div class="seg small" data-seg="theme">
            <button data-v="system" class="${theme === 'system' ? 'on' : ''}">자동</button>
            <button data-v="light" class="${theme === 'light' ? 'on' : ''}">라이트</button>
            <button data-v="dark" class="${theme === 'dark' ? 'on' : ''}">다크</button>
          </div>
        </div>
        <div class="glist-row">
          <span class="glist-ic teal">${icon('grid')}</span>
          <span class="glist-label">문서 보기</span>
          <div class="seg small" data-seg="view">
            <button data-v="grid" class="${settings.view === 'grid' ? 'on' : ''}">격자</button>
            <button data-v="list" class="${settings.view === 'list' ? 'on' : ''}">목록</button>
          </div>
        </div>
      </div>

      <h3 class="sechead">고급</h3>
      <div class="glist">
        ${NATIVE ? `
        <button class="glist-row" data-a="copy" data-copy="${esc(PACKAGE)}">
          <span class="glist-label">패키지 이름<small class="mono">${esc(PACKAGE)}</small></span>
          <span class="glist-value">복사</span>
        </button>
        <button class="glist-row" data-a="copy" data-copy="${esc(NATIVE.signingSha1())}">
          <span class="glist-label">SHA-1 인증서 지문<small class="mono">${esc(NATIVE.signingSha1())}</small></span>
          <span class="glist-value">복사</span>
        </button>` : `
        <button class="glist-row" data-a="clientid">
          <span class="glist-label">OAuth 클라이언트 ID</span>
          <span class="glist-value mono">${settings.clientId ? esc(settings.clientId.slice(0, 14)) + '…' : '없음'}</span>${icon('chevronRight', 'chev')}
        </button>
        <button class="glist-row" data-a="copyredirect">
          <span class="glist-label">리디렉션 URI<small class="mono">${esc(drive.redirectUri())}</small></span>
          <span class="glist-value">복사</span>
        </button>`}
        <button class="glist-row" data-a="setup">
          <span class="glist-label">연결 설정 방법 보기</span>${icon('chevronRight', 'chev')}
        </button>
      </div>
      <h3 class="sechead">정보</h3>
      <div class="glist">
        <button class="glist-row" data-a="doc" data-page="privacy.html" data-title="개인정보처리방침">
          <span class="glist-label">개인정보처리방침</span>${icon('chevronRight', 'chev')}
        </button>
        <button class="glist-row" data-a="doc" data-page="licenses.html" data-title="오픈소스 라이선스">
          <span class="glist-label">오픈소스 라이선스</span>${icon('chevronRight', 'chev')}
        </button>
        <div class="glist-row">
          <span class="glist-label">버전</span>
          <span class="glist-value">${APP_VERSION}</span>
        </div>
      </div>
      <p class="footnote">노트 뷰어 · 읽기 전용<br>노트는 Google 드라이브와 이 기기에만 저장되며 개발자나 다른 서버로 전송되지 않습니다.<br>GoodNotes, Notability, Noteshelf는 각 소유자의 상표이며, 이 앱은 해당 회사들과 제휴 관계가 없습니다.</p>
    </div>`;
  $$('[data-set]', main).forEach((inp) => {
    inp.onchange = () => {
      saveSettings({ [inp.dataset.set]: inp.checked });
      if (inp.dataset.set === 'syncWifiOnly') { if (!inp.checked) sync(); } else if (inp.checked) prefetch();
    };
  });
  $$('.seg[data-seg] button', main).forEach((b) => {
    b.onclick = () => {
      const key = b.parentElement.dataset.seg;
      saveSettings({ [key]: b.dataset.v });
      if (key === 'theme') applyTheme();
      render({ keepScroll: true });
    };
  });
}

// ====================================================================== setup guide & folder picker
const GUIDE_BACKUP = `
        <section><h4><i>1</i> 노트 앱에서 PDF 자동 백업 켜기</h4>
        <ol><li>태블릿의 노트 앱 설정에서 <b>자동 백업</b>을 켭니다</li>
        <li>백업 위치는 <b>Google 드라이브</b>, 파일 형식은 <b>PDF</b>로 선택합니다</li></ol>
        <p class="muted small">예: GoodNotes는 <b>설정 → 클라우드 및 백업 → 자동 백업</b>에 있습니다. 노트를 수정하면 앱이 드라이브에 PDF를 다시 올리고, 이 뷰어가 그 PDF를 읽어 옵니다.</p></section>`;

function openNativeSetupGuide() {
  const sha1 = NATIVE.signingSha1();
  const { el, close } = modalPage({
    title: '연결 설정',
    body: `
      <div class="guide">
        <p class="lead">처음 한 번만 설정하면, 이후에는 iPad에서 필기한 내용이 자동으로 이 휴대폰에 나타납니다.</p>
        ${GUIDE_BACKUP}
        <section><h4><i>2</i> Google Cloud에 이 앱 등록하기 (무료)</h4>
        <ol>
          <li><a href="https://console.cloud.google.com/projectcreate" target="_blank" rel="noopener">Google Cloud 콘솔</a>에서 새 프로젝트 만들기</li>
          <li><a href="https://console.cloud.google.com/apis/library/drive.googleapis.com" target="_blank" rel="noopener">Google Drive API</a> → <b>사용</b></li>
          <li><a href="https://console.cloud.google.com/auth/branding" target="_blank" rel="noopener">OAuth 동의 화면</a> 구성 → 대상 <b>외부</b></li>
          <li><a href="https://console.cloud.google.com/auth/audience" target="_blank" rel="noopener">대상(Audience)</a> → <b>테스트 사용자 → + Add users</b> → 휴대폰에서 쓰는 Gmail 주소 추가 → 저장 <b>(빠뜨리면 “Access blocked” 오류)</b></li>
          <li><a href="https://console.cloud.google.com/auth/clients" target="_blank" rel="noopener">클라이언트</a> → <b>클라이언트 만들기</b> → 유형 <b>Android</b></li>
          <li>패키지 이름: <code class="copy" data-copy="${esc(PACKAGE)}">${esc(PACKAGE)}</code></li>
          <li>SHA-1 인증서 지문: <code class="copy" data-copy="${esc(sha1)}">${esc(sha1)}</code></li>
          <li><b>만들기</b>를 누르면 끝 (클라이언트 ID를 복사할 필요 없음)</li>
        </ol>
        <p class="muted small">코드를 누르면 복사됩니다. 콘솔은 PC에서 여는 것이 편합니다. 앱은 ‘테스트’ 상태 그대로 두세요. 7일쯤 지나 연결이 풀리면 앱에서 <b>연결</b>만 다시 누르면 됩니다.</p></section>

        <section><h4><i>3</i> 연결</h4>
          <button class="primary-btn" id="nconnect">${icon('google')} Google 드라이브 연결</button>
          <p class="muted small">노트 백업 폴더를 찾아 자동으로 선택합니다. 여러 개면 직접 고를 수 있어요.</p>
        </section>

        <p class="muted small center"><button class="linkbtn" id="justdemo">지금은 샘플 노트로 둘러보기</button></p>
      </div>`,
  });
  hydrateIcons(el);
  $$('.copy', el).forEach((c) => { c.onclick = () => copyText(c.dataset.copy); });
  $('#justdemo', el).onclick = () => { close(); go('#/docs/' + DEMO_FOLDER); };
  $('#nconnect', el).onclick = () => { close(); connectDrive(); };
}

function openSetupGuide() {
  if (NATIVE) { openNativeSetupGuide(); return; }
  const origin = location.origin;
  const redirect = drive.redirectUri();
  const { el, close } = modalPage({
    title: '연결 설정',
    body: `
      <div class="guide">
        <p class="lead">처음 한 번만 설정하면, 이후에는 iPad에서 필기한 내용이 자동으로 이 휴대폰에 나타납니다.</p>
        ${GUIDE_BACKUP}

        <section><h4><i>2</i> Google OAuth 클라이언트 ID 만들기 (무료)</h4>
        <ol>
          <li><a href="https://console.cloud.google.com/projectcreate" target="_blank" rel="noopener">Google Cloud 콘솔</a>에서 새 프로젝트 만들기</li>
          <li><a href="https://console.cloud.google.com/apis/library/drive.googleapis.com" target="_blank" rel="noopener">Google Drive API</a> → <b>사용</b></li>
          <li><a href="https://console.cloud.google.com/auth/branding" target="_blank" rel="noopener">OAuth 동의 화면</a> 구성 → 대상 <b>외부</b></li>
          <li><a href="https://console.cloud.google.com/auth/audience" target="_blank" rel="noopener">대상(Audience)</a> → <b>테스트 사용자 → + Add users</b> → 휴대폰에서 쓰는 Gmail 주소 추가 → 저장 <b>(빠뜨리면 “Access blocked” 오류)</b></li>
          <li><a href="https://console.cloud.google.com/auth/clients" target="_blank" rel="noopener">클라이언트</a> → <b>클라이언트 만들기</b> → 유형 <b>웹 애플리케이션</b></li>
          <li>승인된 JavaScript 원본: <code class="copy" data-copy="${esc(origin)}">${esc(origin)}</code></li>
          <li>승인된 리디렉션 URI: <code class="copy" data-copy="${esc(redirect)}">${esc(redirect)}</code></li>
          <li>만들어진 <b>클라이언트 ID</b>를 아래에 붙여넣기</li>
        </ol>
        <p class="muted small">앱은 ‘테스트’ 상태 그대로 두세요. 7일쯤 지나 로그인이 풀리면 <b>연결</b>만 다시 누르면 됩니다.</p></section>

        <section><h4><i>3</i> 연결</h4>
          <input class="field" id="cid" placeholder="123456-abc.apps.googleusercontent.com" value="${esc(settings.clientId)}" autocomplete="off" autocapitalize="off" spellcheck="false">
          <button class="primary-btn" id="cidsave">${icon('google')} 저장하고 Google 드라이브 연결</button>
        </section>

        <section><h4><i>4</i> 홈 화면에 추가</h4>
        <p>Chrome 메뉴(⋮) → <b>홈 화면에 추가</b> (또는 <b>앱 설치</b>)를 누르면 앱처럼 전체 화면으로 열립니다.</p></section>

        <p class="muted small center"><button class="linkbtn" id="justdemo">지금은 샘플 노트로 둘러보기</button></p>
      </div>`,
  });
  hydrateIcons(el);
  $$('.copy', el).forEach((c) => { c.onclick = () => copyText(c.dataset.copy); });
  $('#justdemo', el).onclick = () => { close(); go('#/docs/' + DEMO_FOLDER); };
  $('#cidsave', el).onclick = () => {
    const v = $('#cid', el).value.trim();
    if (!/\.apps\.googleusercontent\.com$/.test(v)) {
      toast('클라이언트 ID는 …apps.googleusercontent.com 으로 끝나야 합니다');
      return;
    }
    saveSettings({ clientId: v });
    close();
    connectDrive();
  };
}

/** Suggested note folders: known note-app names first, then folders with the most PDFs. */
async function suggestFolders() {
  const named = await drive.findNoteFolders().catch(() => []);
  const dense = await drive.findPdfFolders().catch(() => []);
  return [...named, ...dense.filter((d) => !named.some((n) => n.id === d.id))];
}

/** candidates: an array, or a promise of one (the picker opens right away and fills them in). */
function openFolderPicker(candidates = null, onClosed = null) {
  const stack = [{ id: 'root', name: '내 드라이브' }];
  if (candidates && candidates.then) {
    candidates.then((c) => { candidates = c; if (stack.length === 1) show(); });
  }
  const { el, close } = modalPage({
    title: '노트 폴더 선택',
    body: '<div class="picker"></div>',
    onClose: onClosed,
    rightButton: {
      label: '선택',
      onClick: (done) => {
        const cur = stack[stack.length - 1];
        if (cur.id === 'root') { toast('노트가 있는 폴더를 열고 선택을 누르세요'); return; }
        choose(cur);
        done();
      },
    },
  });
  const choose = (f) => {
    const changed = f.id !== settings.rootId;
    saveSettings({ rootId: f.id, rootName: f.name });
    if (changed) { library.set(null); render(); }
    toast(`‘${f.name}’ 폴더를 동기화합니다`);
    sync({ manual: true });
  };
  const box = $('.picker', el);

  async function show() {
    const cur = stack[stack.length - 1];
    box.innerHTML = `
      <div class="crumbs">${stack.map((s, i) => `<button data-i="${i}">${esc(s.name)}</button>`).join(`${icon('chevronRight')}`)}</div>
      ${candidates && candidates.then && stack.length === 1 ? '<p class="muted small pad"><span class="spinner sm"></span> 추천 폴더를 찾는 중…</p>' : ''}
      ${Array.isArray(candidates) && candidates.length && stack.length === 1 ? `
        <h3 class="sechead">추천 폴더</h3>
        <div class="glist">${candidates.map((c) => `<button class="glist-row" data-pick="${esc(c.id)}" data-name="${esc(c.name)}"><span class="glist-ic blue">${icon('folder')}</span><span class="glist-label">${esc(c.name)}${c.hint ? `<small>${esc(c.hint)}</small>` : ''}</span><span class="pill-btn">선택</span></button>`).join('')}</div>` : ''}
      <h3 class="sechead">${esc(cur.name)}</h3>
      <div class="glist" id="plist"><div class="empty small"><div class="spinner"></div></div></div>
      <p class="muted small pad">노트 앱의 자동 백업은 보통 앱 이름으로 된 폴더(예: <b>GoodNotes</b>)에 저장됩니다. 폴더를 열고 오른쪽 위 <b>선택</b>을 누르세요.</p>`;
    $$('.crumbs button', box).forEach((b) => { b.onclick = () => { stack.length = +b.dataset.i + 1; show(); }; });
    $$('[data-pick]', box).forEach((b) => { b.onclick = () => { choose({ id: b.dataset.pick, name: b.dataset.name }); close(); }; });
    try {
      const items = await drive.listFolders(cur.id);
      if (stack[stack.length - 1] !== cur) return;
      const list = $('#plist', box);
      list.innerHTML = items.length ? items.map((f) => `
        <button class="glist-row" data-id="${esc(f.id)}" data-name="${esc(f.name)}">
          <span class="glist-ic blue">${icon('folder')}</span><span class="glist-label">${esc(f.name)}</span>${icon('chevronRight', 'chev')}
        </button>`).join('') : '<p class="muted pad">하위 폴더가 없습니다.</p>';
      $$('[data-id]', list).forEach((b) => { b.onclick = () => { stack.push({ id: b.dataset.id, name: b.dataset.name }); show(); }; });
    } catch (e) {
      $('#plist', box).innerHTML = `<p class="muted pad">${esc(e.message)}</p>`;
      if (e instanceof drive.AuthError) markReauth(true);
    }
  }
  show();
}

/** Show a bundled static page (privacy policy, licenses) in a sheet. */
function openDocPage(title, page) {
  modalPage({ title, body: `<iframe class="docframe" src="${esc(page)}" title="${esc(title)}"></iframe>` });
}

function copyText(t) {
  if (NATIVE) { NATIVE.copy(t); toast('복사했습니다'); return; }
  (navigator.clipboard ? navigator.clipboard.writeText(t) : Promise.reject())
    .then(() => toast('복사했습니다'))
    .catch(() => dialog({ title: '복사', input: t, cancelText: '' }));
}

// ====================================================================== item menu
function itemMenu(id) {
  const f = findFile(id);
  if (!f) return;
  const st = docState(id);
  const items = [
    { label: '열기', icon: 'docs', onClick: () => openFromApp(id) },
    { label: st.fav ? '즐겨찾기에서 제거' : '즐겨찾기에 추가', icon: st.fav ? 'star' : 'starFill', onClick: () => toggleFav(id) },
  ];
  if (f.source === 'drive') {
    if (cache.isFresh(f)) items.push({ label: '오프라인 사본 삭제', icon: 'trash', onClick: async () => { await cache.remove(id); refreshCells(id); toast('오프라인 사본을 삭제했습니다'); } });
    else items.push({ label: '오프라인용으로 받기', icon: 'download', onClick: () => downloadOne(f) });
  }
  items.push({ label: '삭제', icon: 'trash', danger: true, onClick: () => confirmDelete([id]) });
  const path = folderPath(f.parent).join(' › ');
  actionSheet({
    title: f.name,
    subtitle: [fmtDate(f.modifiedTime), f.size ? fmtSize(f.size) : '', path].filter(Boolean).join(' · '),
    items,
  });
}

function toggleFav(id) {
  const fav = !docState(id).fav;
  updateDocState(id, { fav });
  toast(fav ? '즐겨찾기에 추가했습니다' : '즐겨찾기에서 제거했습니다');
  if (currentRoute.tab === 'fav') render({ keepScroll: true }); else refreshCells(id);
}

async function downloadOne(f) {
  if (!driveUsable()) { toast('Google 드라이브에 다시 연결해 주세요'); return; }
  toast(`‘${f.name}’ 받는 중…`);
  try {
    const blob = await drive.download(f.id, { size: f.size });
    await cache.putPdf(f.id, blob, f.modifiedTime);
    queueCover(f);
    refreshCells(f.id);
    toast('오프라인에서도 볼 수 있습니다');
  } catch (e) {
    toast(e.message);
  }
}

function viewMenu() {
  actionSheet({
    title: '보기',
    items: [
      { label: `${settings.sort === 'date' ? '✓ ' : ''}날짜순 정렬`, icon: 'sort', onClick: () => { saveSettings({ sort: 'date' }); render({ keepScroll: true }); } },
      { label: `${settings.sort === 'name' ? '✓ ' : ''}이름순 정렬`, icon: 'sort', onClick: () => { saveSettings({ sort: 'name' }); render({ keepScroll: true }); } },
      settings.view === 'grid'
        ? { label: '목록으로 보기', icon: 'list', onClick: () => { saveSettings({ view: 'list' }); render({ keepScroll: true }); } }
        : { label: '격자로 보기', icon: 'grid', onClick: () => { saveSettings({ view: 'grid' }); render({ keepScroll: true }); } },
      { label: '휴대폰의 PDF 가져오기', icon: 'plus', onClick: () => $('#filepick').click() },
    ],
  });
}

// ====================================================================== import local PDFs
async function importFiles(fileList) {
  let last = null;
  for (const file of fileList) {
    if (!/pdf$/i.test(file.type) && !/\.pdf$/i.test(file.name)) continue;
    const id = 'local:' + Math.random().toString(36).slice(2, 10);
    const modifiedTime = new Date(file.lastModified || Date.now()).toISOString();
    await cache.putPdf(id, file, modifiedTime);
    // Re-read right before writing so concurrent imports don't overwrite each other.
    const all = localFiles.get();
    all[id] = { id, name: file.name.replace(/\.pdf$/i, ''), modifiedTime, size: file.size };
    localFiles.set(all);
    last = id;
  }
  if (!last) { toast('PDF 파일만 가져올 수 있습니다'); return; }
  toast('가져왔습니다');
  if (fileList.length === 1) openFromApp(last);
  else go('#/docs/' + LOCAL_FOLDER);
}

// ====================================================================== viewer glue
const viewer = new Viewer($('#viewer'), {
  onBack: () => closeViewer(),
  onMenu: (meta) => {
    const st = docState(meta.id);
    const items = [
      { label: st.fav ? '즐겨찾기에서 제거' : '즐겨찾기에 추가', icon: st.fav ? 'star' : 'starFill', onClick: () => toggleFav(meta.id) },
    ];
    if (meta.source === 'drive') items.push({ label: '최신 버전 다시 받기', icon: 'refresh', onClick: () => reloadOpenDoc(true) });
    return items;
  },
});
hydrateIcons($('#viewer'));

function openFromApp(id, page) {
  openedFromApp = true;
  go(`#/doc/${encodeURIComponent(id)}${page ? '/' + page : ''}`);
}

function closeViewer() {
  if (openedFromApp) {
    openedFromApp = false;
    history.back();
    return;
  }
  const meta = viewer.meta;
  const parent = meta && meta.parent && meta.parent !== ROOT ? '#/docs/' + encodeURIComponent(meta.parent) : '#/docs';
  go(parent, { replace: true });
}

async function openDoc(id, page) {
  const f = findFile(id);
  if (!f) {
    toast('노트를 찾을 수 없습니다');
    go('#/docs', { replace: true });
    return;
  }
  f.path = folderPath(f.parent).join(' › ');
  if (viewer.meta && viewer.meta.id === id) {
    if (page) viewer.goToPage(page - 1);
    return;
  }
  viewer.prepare(f);
  try {
    const needDownload = f.source === 'drive' && !cache.isFresh(f);
    if (needDownload) viewer.showLoading('Google 드라이브에서 받는 중…', 0);
    const blob = await getPdf(f, (p) => viewer.showLoading('Google 드라이브에서 받는 중…', p));
    if (!viewer.meta || viewer.meta.id !== id) return;
    await viewer.open(f, blob, { page });
    if (needDownload) refreshCells(id);
  } catch (e) {
    console.error(e);
    if (!viewer.meta || viewer.meta.id !== id) return;
    const loading = $('.vloading', viewer.root);
    loading.hidden = false;
    loading.innerHTML = `
      <div class="empty">${icon('cloudOff')}<b>노트를 열 수 없습니다</b><p>${esc(e.message || e)}</p>
      <button class="pill-btn" data-retry>${e.auth ? '다시 연결' : '다시 시도'}</button></div>`;
    $('[data-retry]', loading).onclick = () => {
      loading.innerHTML = '<div class="spinner"></div><div class="vloading-text"></div><div class="progress"><i></i></div>';
      if (e.auth) { sessionStorage.removeItem('gnv.silentAt'); if (!trySilentAuth()) connectDrive(); return; }
      viewer.meta = null;
      openDoc(id, page);
    };
  }
}

async function reloadOpenDoc(force = false) {
  const meta = viewer.meta;
  if (!meta) return;
  const f = findFile(meta.id);
  if (!f) return;
  f.path = meta.path;
  try {
    let blob;
    if (force && f.source === 'drive') {
      // Fetch first and only then replace the cached copy, so a failed download keeps it.
      if (!driveUsable()) throw new Error('인터넷 또는 Google 드라이브 연결을 확인해 주세요.');
      viewer.showLoading('최신 버전 받는 중…', 0);
      blob = await drive.download(f.id, { size: f.size, onProgress: (p) => viewer.showLoading('최신 버전 받는 중…', p) });
      await cache.putPdf(f.id, blob, f.modifiedTime);
      queueCover(f);
    } else {
      viewer.showLoading('최신 버전 받는 중…', 0);
      blob = await getPdf(f, (p) => viewer.showLoading('최신 버전 받는 중…', p));
    }
    await viewer.reload(f, blob);
    toast('최신 버전으로 업데이트했습니다');
  } catch (e) {
    viewer.loading.hidden = true;
    toast(e.message);
  }
}

// ====================================================================== global events
let suppressClick = false;
document.addEventListener('click', (e) => {
  if (suppressClick) { suppressClick = false; e.preventDefault(); e.stopPropagation(); return; }
  if (selecting && main.contains(e.target)) {
    const item = e.target.closest('.item');
    if (item) {
      e.preventDefault();
      toggleSelected(item.dataset.id || item.dataset.fid);
      return;
    }
  }
  const open = e.target.closest('[data-open]');
  if (open && main.contains(open)) {
    e.preventDefault();
    openFromApp(open.closest('[data-id]').dataset.id);
    return;
  }
  const ft = e.target.closest('.glist-row.ft');
  if (ft) { openedFromApp = true; return; }
  const menu = e.target.closest('[data-menu]');
  if (menu) { itemMenu(menu.dataset.menu); return; }
  const a = e.target.closest('[data-a]');
  if (!a || !main.contains(a)) return;
  const act = a.dataset.a;
  if (act === 'sync') sync({ manual: true });
  else if (act === 'select') setSelecting(true);
  else if (act === 'selectdone') setSelecting(false);
  else if (act === 'hiddenlist') openHiddenList();
  else if (act === 'doc') openDocPage(a.dataset.title, a.dataset.page);
  else if (act === 'viewmenu') viewMenu();
  else if (act === 'setup') openSetupGuide();
  else if (act === 'connect') { sessionStorage.removeItem('gnv.silentAt'); connectDrive(); }
  else if (act === 'disconnect') {
    dialog({ title: 'Google 드라이브 연결 해제', message: '저장된 오프라인 사본은 남아 있습니다.', okText: '연결 해제', danger: true }).then((ok) => {
      if (!ok) return;
      drive.disconnect();
      markReauth(false);
      render();
    });
  } else if (act === 'pickroot') openFolderPicker(suggestFolders());
  else if (act === 'clearcache') {
    dialog({ title: '오프라인 사본 모두 삭제', message: 'Google 드라이브의 원본은 삭제되지 않습니다. 가져온 PDF도 함께 삭제됩니다.', okText: '삭제', danger: true }).then(async (ok) => {
      if (!ok) return;
      await cache.clearAll();
      localFiles.set({});
      coverURLs.forEach((c) => URL.revokeObjectURL(c.url));
      coverURLs.clear();
      render();
      toast('삭제했습니다');
    });
  } else if (act === 'import') $('#filepick').click();
  else if (act === 'clientid') {
    dialog({ title: 'OAuth 클라이언트 ID', input: settings.clientId, placeholder: '…apps.googleusercontent.com', okText: '저장' }).then((v) => {
      if (v === null) return;
      const changed = v.trim() !== settings.clientId;
      saveSettings({ clientId: v.trim() });
      if (changed) { drive.disconnect(); markReauth(false); }
      render();
    });
  } else if (act === 'copyredirect') copyText(drive.redirectUri());
  else if (act === 'copy') copyText(a.dataset.copy);
  else if (act === 'fulltext') runFullText();
});

// Pull down at the top of the library to sync now.
const ptrEl = $('.ptr');
let ptr = null;
main.addEventListener('touchstart', (e) => {
  if (main.scrollTop > 0 || e.touches.length !== 1 || selecting || !currentRoute || currentRoute.tab !== 'docs') return;
  ptr = { y0: e.touches[0].clientY, d: 0 };
}, { passive: true });
main.addEventListener('touchmove', (e) => {
  if (!ptr) return;
  const dy = e.touches[0].clientY - ptr.y0;
  if (dy <= 0 || main.scrollTop > 0) { ptr.d = 0; ptrEl.style.cssText = ''; ptrEl.classList.remove('ready'); return; }
  ptr.d = Math.min(120, dy * 0.5);
  ptrEl.style.transition = 'none';
  ptrEl.style.opacity = String(Math.min(1, ptr.d / 50));
  ptrEl.style.transform = `translateY(${ptr.d - 50}px) rotate(${ptr.d * 4}deg)`;
  ptrEl.classList.toggle('ready', ptr.d >= 64);
}, { passive: true });
['touchend', 'touchcancel'].forEach((ev) => main.addEventListener(ev, () => {
  if (!ptr) return;
  const ready = ptrEl.classList.contains('ready');
  ptr = null;
  ptrEl.classList.remove('ready');
  ptrEl.style.transition = 'transform .25s, opacity .25s';
  if (!ready) { ptrEl.style.opacity = '0'; ptrEl.style.transform = 'translateY(-50px)'; return; }
  ptrEl.style.transform = 'translateY(14px)';
  ptrEl.firstElementChild.classList.add('spinning');
  Promise.resolve(sync({ manual: true })).finally(() => {
    ptrEl.firstElementChild.classList.remove('spinning');
    ptrEl.style.opacity = '0';
    ptrEl.style.transform = 'translateY(-50px)';
  });
}, { passive: true }));

// Long-press an item: select it (문서 tab) or show its menu (elsewhere).
let pressTimer = null;
let pressStart = null;
function onLongPress(item) {
  suppressClick = true;
  setTimeout(() => { suppressClick = false; }, 700);
  if (navigator.vibrate) navigator.vibrate(12);
  const id = item.dataset.id || item.dataset.fid;
  if (currentRoute.tab === 'docs') {
    if (selecting) toggleSelected(id); else setSelecting(true, id);
  } else if (item.dataset.id) itemMenu(id);
}
main.addEventListener('touchstart', (e) => {
  const item = e.target.closest('.item');
  if (!item || e.touches.length > 1) return;
  const t = e.touches[0];
  pressStart = { x: t.clientX, y: t.clientY };
  clearTimeout(pressTimer);
  pressTimer = setTimeout(() => { pressTimer = null; onLongPress(item); }, 480);
}, { passive: true });
main.addEventListener('touchmove', (e) => {
  if (!pressTimer || !pressStart) return;
  const t = e.touches[0];
  if (Math.hypot(t.clientX - pressStart.x, t.clientY - pressStart.y) > 10) { clearTimeout(pressTimer); pressTimer = null; }
}, { passive: true });
['touchend', 'touchcancel'].forEach((ev) => main.addEventListener(ev, () => { clearTimeout(pressTimer); pressTimer = null; }, { passive: true }));
main.addEventListener('contextmenu', (e) => {
  const item = e.target.closest('.item');
  if (!item) return;
  e.preventDefault();
  if (!suppressClick) onLongPress(item); // desktop right-click (touch long-press already handled)
});

$('#filepick').addEventListener('change', (e) => {
  const files = [...e.target.files];
  e.target.value = '';
  if (files.length) importFiles(files);
});

// Main scroll: collapse the large title into the bar like iOS.
main.addEventListener('scroll', () => {
  document.body.classList.toggle('scrolled', main.scrollTop > 30);
}, { passive: true });

window.addEventListener('hashchange', onRoute);
window.addEventListener('online', () => { renderStatus(); sync(); });
window.addEventListener('offline', renderStatus);
let netTimer = null;
function onNetworkChange() {
  clearTimeout(netTimer);
  netTimer = setTimeout(() => {
    renderStatus();
    if (navigator.onLine && (!settings.syncWifiOnly || onWifi()) && (status.waitWifi || !snapshot().syncedAt || Date.now() - snapshot().syncedAt > 60_000)) sync();
  }, 1500);
}
window.__gnvNetChange = onNetworkChange; // called by the Android app
if (navigator.connection && navigator.connection.addEventListener) navigator.connection.addEventListener('change', onNetworkChange);
document.addEventListener('visibilitychange', () => {
  if (document.visibilityState !== 'visible') { viewer.saveState(); return; }
  const lib = snapshot();
  if (Date.now() - (lib.syncedAt || 0) > 60_000) sync();
});
setInterval(() => {
  if (document.visibilityState === 'visible' && driveUsable()) sync();
  else renderStatus();
}, Math.max(1, settings.syncMinutes) * 60_000);

const darkQuery = window.matchMedia('(prefers-color-scheme: dark)');
function applyTheme() {
  const t = settings.theme;
  if (t === 'light' || t === 'dark') document.documentElement.dataset.theme = t;
  else delete document.documentElement.dataset.theme;
  if (NATIVE) NATIVE.setTheme(t === 'dark' || (t === 'system' && darkQuery.matches));
}
darkQuery.addEventListener('change', applyTheme);

// ====================================================================== Android app hooks
/** Android back button: close the top-most sheet/dialog first. Returns true when handled. */
window.__gnvBack = () => {
  if (selecting && !viewer.isOpen) { setSelecting(false); return true; }
  const ovs = $$('#overlay .ov');
  if (ovs.length) {
    const top = ovs[ovs.length - 1];
    const btn = top.querySelector('.asheet-cancel, [data-mp=close], [data-r=cancel], [data-r=ok]');
    if (btn) btn.click(); else top.remove();
    return true;
  }
  return viewer.isOpen && viewer.handleBack();
};

/** PDFs opened or shared into the app from other apps (Files, Drive, KakaoTalk…). */
// One import at a time: a second share arriving mid-import is picked up by a follow-up pass.
let sharesBusy = false;
let sharesAgain = false;
window.__gnvShares = async () => {
  if (!NATIVE) return;
  if (sharesBusy) { sharesAgain = true; return; }
  sharesBusy = true;
  try {
    do {
      sharesAgain = false;
      await importShares();
    } while (sharesAgain);
  } finally {
    sharesBusy = false;
  }
};

async function importShares() {
  let shares = [];
  try { shares = JSON.parse(NATIVE.takeShares()); } catch { return; }
  const files = [];
  for (const sh of shares) {
    try {
      const res = await fetch(sh.url);
      if (!res.ok) throw new Error(res.status);
      const blob = await res.blob();
      files.push(new File([blob], sh.name, { type: 'application/pdf', lastModified: Date.now() }));
    } catch (e) {
      toast(`‘${sh.name}’ 파일을 열지 못했습니다`);
    }
    NATIVE.doneShare(sh.index);
  }
  if (files.length) await importFiles(files);
}

// ====================================================================== boot
function boot() {
  applyTheme();
  hydrateIcons(document);
  const auth = drive.consumeAuthResponse();
  if (auth) {
    if (auth.ok) {
      markReauth(false);
      sessionStorage.removeItem('gnv.silentAt');
      if (!auth.silent) toast('Google 드라이브에 연결했습니다');
      drive.fetchAccount().catch(() => {});
    } else if (auth.silent) {
      markReauth(true);
    } else {
      const msg = {
        access_denied: '권한 요청이 거부되었습니다',
        scope_denied: 'Google 드라이브 읽기 권한을 허용해야 노트를 가져올 수 있습니다',
        state_mismatch: '로그인 응답이 올바르지 않습니다. 다시 시도해 주세요',
      }[auth.error] || '연결 실패: ' + auth.error;
      toast(msg);
    }
  } else if (!NATIVE && settings.clientId && drive.isConnected() && !drive.hasValidToken() && navigator.onLine) {
    // Web: renew the expired token with a quick redirect before showing anything.
    // (The Android app renews tokens in place, so it never needs to stop here.)
    if (trySilentAuth()) return;
  }
  if (!location.hash || location.hash === '#') history.replaceState(null, '', '#/docs');
  onRoute();
  if (driveUsable()) sync();
  else prefetchCoversOnly();
  if (NATIVE) window.__gnvShares();
  else if ('serviceWorker' in navigator && location.protocol === 'https:') {
    navigator.serviceWorker.register('sw.js').catch((e) => console.warn('SW', e));
  }
  if (navigator.storage && navigator.storage.persist) navigator.storage.persist().catch(() => {});
}

function prefetchCoversOnly() {
  for (const f of Object.values(allFiles())) if (f.source !== 'drive' || cache.isFresh(f)) queueCover(f);
}

boot();
