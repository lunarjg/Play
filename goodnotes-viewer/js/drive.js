// Google Drive access with the browser-only OAuth 2.0 token flow (no server needed).
// The token lives ~1 hour; after that we renew it with a silent redirect (prompt=none),
// which returns immediately while the phone's browser is still signed in to Google.

import { settings, kv } from './store.js';
import { t } from './i18n.js';

const SCOPE = 'https://www.googleapis.com/auth/drive.readonly';
const API = 'https://www.googleapis.com/drive/v3';
const FOLDER = 'application/vnd.google-apps.folder';

export class AuthError extends Error {}

/** Set when running inside the Android app (see /android); sign-in then goes through Play services. */
export const native = typeof window !== 'undefined' && window.GNVNative ? window.GNVNative : null;

const nativeWaiters = new Map();
let nativeSeq = 0;
let silentInFlight = null;
window.__gnvAuthResult = (id, json) => {
  const done = nativeWaiters.get(id);
  nativeWaiters.delete(id);
  if (done) done(JSON.parse(json));
};

/**
 * Ask the Android app for a Drive token. interactive=false never shows UI.
 * Resolves to {ok, error, needsInteraction}.
 */
export function nativeAuthorize(interactive) {
  if (!native) return Promise.resolve({ ok: false, error: 'not_native' });
  if (!interactive && silentInFlight) return silentInFlight;
  const p = new Promise((resolve) => {
    const id = String(++nativeSeq);
    nativeWaiters.set(id, resolve);
    native.authorize(!!interactive, id);
  }).then((r) => {
    if (r.token) {
      // Play services doesn't report the lifetime; tokens last ≥ 1h, renew a bit early.
      kv.set('token', { accessToken: r.token, expiresAt: Date.now() + 45 * 60_000 });
      kv.set('connected', true);
      return { ok: true };
    }
    return { ok: false, error: r.error || 'failed', needsInteraction: !!r.needsInteraction };
  });
  if (!interactive) {
    silentInFlight = p;
    p.finally(() => { silentInFlight = null; });
  }
  return p;
}

export function redirectUri() {
  return location.origin + location.pathname.replace(/index\.html$/, '');
}

function token() {
  return kv.get('token', null);
}
export function hasValidToken() {
  const t = token();
  return !!t && t.expiresAt - Date.now() > 60_000;
}
export function isConnected() {
  return !!kv.get('connected', false);
}
export function account() {
  return kv.get('account', null);
}

export function startAuth({ silent = false, returnTo = location.hash } = {}) {
  if (!settings.clientId) throw new Error(t('errNoClientId'));
  // Unguessable state ties the redirect back to this tab (stops login CSRF / token injection).
  const state = Array.from(crypto.getRandomValues(new Uint8Array(16)), (b) => b.toString(16).padStart(2, '0')).join('');
  sessionStorage.setItem('gnv.oauth', JSON.stringify({ state, returnTo, silent }));
  const p = new URLSearchParams({
    client_id: settings.clientId,
    redirect_uri: redirectUri(),
    response_type: 'token',
    scope: SCOPE,
    include_granted_scopes: 'true',
    state,
  });
  const acc = account();
  if (acc && acc.email) p.set('login_hint', acc.email);
  if (silent) p.set('prompt', 'none');
  location.assign('https://accounts.google.com/o/oauth2/v2/auth?' + p);
}

/**
 * If the page was loaded as the OAuth redirect target, consume the response.
 * Returns null when there is nothing to handle, otherwise {ok, error, silent, returnTo}.
 */
export function consumeAuthResponse() {
  const h = location.hash.slice(1);
  if (!/(^|&)(access_token|error)=/.test(h)) return null;
  const p = new URLSearchParams(h);
  let saved = {};
  try { saved = JSON.parse(sessionStorage.getItem('gnv.oauth') || '{}'); } catch { /* ignore */ }
  sessionStorage.removeItem('gnv.oauth');
  const returnTo = saved.returnTo && !saved.returnTo.includes('access_token') ? saved.returnTo : '#/docs';
  history.replaceState(null, '', location.pathname + location.search + returnTo);

  if (!saved.state || p.get('state') !== saved.state) {
    return { ok: false, error: 'state_mismatch', silent: !!saved.silent, returnTo };
  }
  if (p.get('error')) return { ok: false, error: p.get('error'), silent: !!saved.silent, returnTo };
  const granted = (p.get('scope') || '').split(' ');
  if (!granted.includes(SCOPE)) {
    return { ok: false, error: 'scope_denied', silent: !!saved.silent, returnTo };
  }
  kv.set('token', {
    accessToken: p.get('access_token'),
    expiresAt: Date.now() + Number(p.get('expires_in') || 3600) * 1000,
  });
  kv.set('connected', true);
  return { ok: true, silent: !!saved.silent, returnTo };
}

export function disconnect() {
  const t = token();
  if (t) {
    // Revoke the grant at Google (the app disappears from the account's connected apps), then
    // drop the token. Best effort: offline or already expired is fine.
    fetch('https://oauth2.googleapis.com/revoke?token=' + encodeURIComponent(t.accessToken), {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    }).catch(() => {});
    if (native) native.clearToken(t.accessToken);
  }
  kv.set('token', null);
  kv.set('connected', false);
  kv.set('account', null);
}

async function request(url, { signal } = {}, retried = false) {
  if (!hasValidToken()) {
    // In the app a fresh token is one silent call away; on the web it needs a redirect.
    if (!native || !isConnected()) throw new AuthError('token_expired');
    const r = await nativeAuthorize(false);
    if (!r.ok) throw new AuthError(r.error);
  }
  const res = await fetch(url, {
    headers: { Authorization: 'Bearer ' + token().accessToken },
    signal,
  });
  if (res.status === 401) {
    const stale = token();
    kv.set('token', null);
    if (native && !retried) {
      if (stale) native.clearToken(stale.accessToken);
      const r = await nativeAuthorize(false);
      if (r.ok) return request(url, { signal }, true);
    }
    throw new AuthError('unauthorized');
  }
  if (!res.ok) {
    let msg = res.status + ' ' + res.statusText;
    try { msg = (await res.json()).error.message || msg; } catch { /* ignore */ }
    throw new Error(t('errDrive', { msg }));
  }
  return res;
}

async function api(path, params = {}) {
  const res = await request(API + path + '?' + new URLSearchParams(params));
  return res.json();
}

export async function fetchAccount() {
  const r = await api('/about', { fields: 'user(displayName,emailAddress)' });
  const acc = { name: r.user.displayName, email: r.user.emailAddress };
  kv.set('account', acc);
  return acc;
}

async function listAll(q, fields) {
  const out = [];
  let pageToken;
  do {
    const r = await api('/files', {
      q,
      fields: `nextPageToken,files(${fields})`,
      pageSize: '1000',
      spaces: 'drive',
      ...(pageToken ? { pageToken } : {}),
    });
    out.push(...r.files);
    pageToken = r.nextPageToken;
  } while (pageToken);
  return out;
}

const esc = (s) => s.replace(/\\/g, '\\\\').replace(/'/g, "\\'");

export async function listFolders(parentId) {
  const files = await listAll(
    `'${esc(parentId)}' in parents and mimeType='${FOLDER}' and trashed=false`,
    'id,name,modifiedTime',
  );
  return files.sort((a, b) => a.name.localeCompare(b.name, 'ko'));
}

/** Note apps whose backup/export folders we recognise by name. */
const NOTE_APPS = [
  { term: 'goodnotes', re: /good\s*notes/i, label: 'GoodNotes' },
  { term: 'notability', re: /notability/i, label: 'Notability' },
  { term: 'noteshelf', re: /noteshelf/i, label: 'Noteshelf' },
  { term: 'samsung', re: /samsung\s*notes/i, label: 'Samsung Notes' },
  { term: '삼성', re: /삼성\s*노트/, label: '삼성 노트' },
];

/** Folders whose name looks like a note app's backup folder: [{id, name, hint}]. */
export async function findNoteFolders() {
  const q = NOTE_APPS.map((a) => `name contains '${a.term}'`).join(' or ');
  const files = await listAll(`mimeType='${FOLDER}' and (${q}) and trashed=false`, 'id,name,parents,modifiedTime');
  const out = [];
  for (const f of files) {
    const app = NOTE_APPS.find((a) => a.re.test(f.name));
    if (app) out.push({ id: f.id, name: f.name, hint: t('hintAppFolder', { app: app.label }) });
  }
  return out;
}

/**
 * Folders that hold the most recently modified PDFs, counting PDFs in sub-folders too, so a
 * backup folder of any note app surfaces even if its name is unknown: [{id, name, hint}].
 */
export async function findPdfFolders(limit = 4) {
  const r = await api('/files', {
    q: "mimeType='application/pdf' and trashed=false",
    fields: 'files(parents)',
    pageSize: '500',
    orderBy: 'modifiedTime desc',
    spaces: 'drive',
  });
  const direct = new Map();
  for (const f of r.files) for (const p of f.parents || []) direct.set(p, (direct.get(p) || 0) + 1);
  const info = new Map(); // id -> {id, name, parents}
  const getInfo = async (id) => {
    if (!info.has(id)) info.set(id, api('/files/' + encodeURIComponent(id), { fields: 'id,name,parents' }).catch(() => null));
    return info.get(id);
  };
  const totals = new Map();
  const top = [...direct.entries()].sort((a, b) => b[1] - a[1]).slice(0, 8);
  await Promise.all(top.map(async ([id, n]) => {
    // Credit the folder and up to three ancestors (My Drive itself has no parents and is skipped).
    let cur = await getInfo(id);
    for (let depth = 0; cur && cur.parents && depth < 4; depth++) {
      totals.set(cur.id, (totals.get(cur.id) || 0) + n);
      cur = await getInfo(cur.parents[0]);
    }
  }));
  const ranked = [...totals.entries()].sort((a, b) => b[1] - a[1]).slice(0, limit);
  const out = [];
  for (const [id, n] of ranked) {
    const f = await getInfo(id);
    if (f) out.push({ id, name: f.name, hint: t('hintRecentPdfs', { n }) });
  }
  return out;
}

export async function getFolder(id) {
  return api('/files/' + encodeURIComponent(id), { fields: 'id,name' });
}

/**
 * Walk the backup folder breadth-first and return every sub-folder and PDF.
 */
export async function listTree(rootId, onProgress) {
  const folders = {};
  const files = {};
  let queue = [rootId];
  let scanned = 0;
  while (queue.length) {
    const next = [];
    // A few folders at a time keeps things fast without hitting rate limits.
    for (let i = 0; i < queue.length; i += 4) {
      const batch = queue.slice(i, i + 4);
      const results = await Promise.all(batch.map((id) => listAll(
        `'${esc(id)}' in parents and trashed=false and (mimeType='${FOLDER}' or mimeType='application/pdf')`,
        'id,name,mimeType,modifiedTime,size,thumbnailLink',
      ).then((items) => ({ id, items }))));
      for (const { id, items } of results) {
        for (const it of items) {
          if (it.mimeType === FOLDER) {
            folders[it.id] = { id: it.id, name: it.name, parent: id, modifiedTime: it.modifiedTime };
            next.push(it.id);
          } else {
            files[it.id] = {
              id: it.id,
              name: it.name.replace(/\.pdf$/i, ''),
              parent: id,
              modifiedTime: it.modifiedTime,
              size: Number(it.size || 0),
              thumb: it.thumbnailLink || '',
              source: 'drive',
            };
          }
        }
        scanned++;
        onProgress && onProgress(scanned);
      }
    }
    queue = next;
  }
  return { folders, files };
}

/** Download a file's bytes, reporting progress as a 0..1 fraction. */
export async function download(fileId, { size = 0, onProgress, signal } = {}) {
  const res = await request(`${API}/files/${encodeURIComponent(fileId)}?alt=media`, { signal });
  const total = Number(res.headers.get('content-length')) || size;
  if (!res.body || !total || !onProgress) return res.blob();
  const reader = res.body.getReader();
  const chunks = [];
  let got = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    chunks.push(value);
    got += value.length;
    onProgress(Math.min(1, got / total));
  }
  return new Blob(chunks, { type: 'application/pdf' });
}
