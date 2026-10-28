// Persistence: small JSON state in localStorage, PDF blobs and covers in IndexedDB.

const LS = 'gnv.';

function readJSON(key, fallback) {
  try {
    const v = localStorage.getItem(LS + key);
    return v ? JSON.parse(v) : fallback;
  } catch {
    return fallback;
  }
}
function writeJSON(key, value) {
  try {
    if (value === undefined || value === null) localStorage.removeItem(LS + key);
    else localStorage.setItem(LS + key, JSON.stringify(value));
  } catch (e) {
    console.warn('localStorage write failed', e);
  }
}

const DEFAULT_SETTINGS = {
  clientId: '',
  rootId: '',
  rootName: '',
  autoDownload: true,
  wifiOnly: true,
  theme: 'system', // system | light | dark
  sort: 'date', // date | name
  view: 'grid', // grid | list
  syncMinutes: 5,
  syncWifiOnly: false,
  readMode: 'scroll', // viewer: scroll | single (one page at a time)
  fitHeightLandscape: false, // viewer: whole page on screen when the phone is sideways
  pageDark: 'off', // viewer: off | on | auto (dark pages when the app theme is dark)
  spread: 'auto', // viewer: auto | on | off — two pages side by side on wide screens
  ocr: false, // Android app: recognize handwriting on the phone so it can be searched
  bgSync: true, // Android app: check Drive for updated notes in the background
  bgNotify: true,
  lang: 'auto', // auto | ko | en | ja | zh | es
};

export const settings = Object.assign({}, DEFAULT_SETTINGS, readJSON('settings', {}));
export function saveSettings(patch = {}) {
  Object.assign(settings, patch);
  writeJSON('settings', settings);
}

/**
 * Library snapshot from Drive:
 * { rootId, folders: {id:{id,name,parent}}, files: {id:{id,name,parent,modifiedTime,size,thumb}}, syncedAt }
 */
export const library = {
  get() { return readJSON('library', null); },
  set(v) { writeJSON('library', v); },
};

/** Files imported from the phone itself. {id:{id,name,modifiedTime,size}} */
export const localFiles = {
  get() { return readJSON('local', {}); },
  set(v) { writeJSON('local', v); },
};

/** Per-document reading state: {id:{lastPage, lastOpened, seenModified, bookmarks:[], fav}} */
const docStates = readJSON('docs', {});
export function docState(id) {
  return docStates[id] || {};
}
export function updateDocState(id, patch) {
  docStates[id] = Object.assign({}, docStates[id], patch);
  writeJSON('docs', docStates);
  return docStates[id];
}
export function allDocStates() {
  return docStates;
}

export const kv = {
  get: (k, f) => readJSON(k, f),
  set: (k, v) => writeJSON(k, v),
};

// ---------------------------------------------------------------- IndexedDB
let dbPromise;
function openDB() {
  if (!dbPromise) {
    dbPromise = new Promise((resolve, reject) => {
      const req = indexedDB.open('goodnotes-viewer', 2);
      req.onupgradeneeded = () => {
        const db = req.result;
        for (const s of ['pdfs', 'covers', 'texts', 'ocr']) {
          if (!db.objectStoreNames.contains(s)) db.createObjectStore(s);
        }
      };
      req.onsuccess = () => resolve(req.result);
      req.onerror = () => reject(req.error);
    });
  }
  return dbPromise;
}

async function run(store, mode, fn) {
  const db = await openDB();
  return new Promise((resolve, reject) => {
    const t = db.transaction(store, mode);
    const req = fn(t.objectStore(store));
    t.oncomplete = () => resolve(req ? req.result : undefined);
    t.onerror = () => reject(t.error);
    t.onabort = () => reject(t.error);
  });
}

export const idb = {
  get: (store, key) => run(store, 'readonly', (s) => s.get(key)),
  put: (store, key, value) => run(store, 'readwrite', (s) => s.put(value, key)),
  del: (store, key) => run(store, 'readwrite', (s) => s.delete(key)),
  keys: (store) => run(store, 'readonly', (s) => s.getAllKeys()),
  clear: (store) => run(store, 'readwrite', (s) => s.clear()),
};

// Index of what is cached, kept in memory so the library can render synchronously.
// {id: {modifiedTime, size}}
let cacheIndex = readJSON('cacheIndex', {});
export const cache = {
  info(id) { return cacheIndex[id]; },
  isFresh(file) {
    const c = cacheIndex[file.id];
    return !!c && c.modifiedTime === file.modifiedTime;
  },
  async getPdf(id) {
    const rec = await idb.get('pdfs', id);
    return rec ? rec.blob : null;
  },
  async putPdf(id, blob, modifiedTime) {
    await idb.put('pdfs', id, { blob, modifiedTime });
    cacheIndex[id] = { modifiedTime, size: blob.size };
    writeJSON('cacheIndex', cacheIndex);
  },
  async remove(id) {
    await Promise.all([idb.del('pdfs', id), idb.del('covers', id), idb.del('texts', id), idb.del('ocr', id)]);
    delete cacheIndex[id];
    writeJSON('cacheIndex', cacheIndex);
  },
  async clearAll() {
    await Promise.all([idb.clear('pdfs'), idb.clear('covers'), idb.clear('texts'), idb.clear('ocr')]);
    cacheIndex = {};
    writeJSON('cacheIndex', cacheIndex);
  },
  totalBytes() {
    return Object.values(cacheIndex).reduce((a, c) => a + (c.size || 0), 0);
  },
  ids() { return Object.keys(cacheIndex); },
};
