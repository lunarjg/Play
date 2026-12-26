// Deploy with access MYSELF. Credentials stay inside the Google runtime.
function doGet() {
  return HtmlService.createHtmlOutputFromFile('Index').setTitle('Winter Planner')
    .addMetaTag('viewport','width=device-width, initial-scale=1');
}
function blob_(obj) {
  return Utilities.newBlob(JSON.stringify(obj), 'application/json');
}
function documents_() {
  const p = PropertiesService.getUserProperties();
  let folder = p.getProperty('plannerFolder');
  if (!folder) {
    folder = Drive.Files.create({name:'Winter Planner Sync',mimeType:'application/vnd.google-apps.folder'},null,{fields:'id'}).id;
    p.setProperty('plannerFolder',folder);
  }
  function file(key,name) {
    let id = p.getProperty(key);
    if (!id) {
      id = Drive.Files.create({name:name,mimeType:'application/json',parents:[folder]},blob_({format:1,kind:'empty'}),{fields:'id'}).id;
      p.setProperty(key,id);
    }
    return id;
  }
  return {mac:file('macDoc','WinterPlanner-Mac.json'),phone:file('phoneDoc','WinterPlanner-Android.json')};
}
function read_(id) {
  const meta = Drive.Files.get(id,{fields:'size,trashed'});
  if (meta.trashed || Number(meta.size) > 12*1024*1024) throw Error('Sync file is unavailable or exceeds 12 MB.');
  const data = Drive.Files.get(id,{alt:'media'});
  if (typeof data === 'string') return JSON.parse(data);
  if (data && typeof data.getDataAsString === 'function') return JSON.parse(data.getDataAsString('UTF-8'));
  if (data && typeof data.kind === 'string') return data;
  throw Error('Drive returned an unreadable document. Retry after desktop sync.');
}
// Check the wire types before storing a batch. A single invalid Codable field
// prevents the Mac from decoding every operation in the shared queue.
function validOperation_(op) {
  const uuid = value => typeof value === 'string' && /^[A-F0-9]{8}(-[A-F0-9]{4}){3}-[A-F0-9]{12}$/.test(value);
  return op && uuid(op.id) && ['add','complete','reopen','focus','goal','chapter','link','schedule','edit','trash','restore','project','target'].includes(op.action)
    && ['item','project'].every(k=>op[k]==null||uuid(op[k]))
    && ['seconds','time','hours'].every(k=>op[k]==null||Number.isFinite(op[k]))
    && ['chapter','stages','from','through'].every(k=>op[k]==null||Number.isSafeInteger(op[k]))
    && ['marked','finished'].every(k=>op[k]==null||typeof op[k]==='boolean')
    && ['title','zone','day','book','payload'].every(k=>op[k]==null||typeof op[k]==='string')
    && (op.category==null||['Coursework','Study Group','Self Study','Research','Academic Event','Deadline','Travel','Personal','Rest'].includes(op.category))
    && (op.before==null||['Confirmed','Tentative','Unscheduled','Completed','Cancelled'].includes(op.before));
}
function combine_(snapshot, queue, pair, incoming) {
  if (snapshot.kind !== 'mobile-snapshot' || !/^[A-F0-9]{8}(-[A-F0-9]{4}){3}-[A-F0-9]{12}$/.test(snapshot.pair) || snapshot.format !== 1 || !snapshot.receipts ||
      typeof snapshot.receipts !== 'object' || Array.isArray(snapshot.receipts) ||
      !Object.values(snapshot.receipts).every(value=>typeof value==='string') ||
      (pair && pair !== snapshot.pair)) throw Error('This snapshot belongs to another planner or version.');
  if (!Array.isArray(incoming) || incoming.length > 1000 || JSON.stringify(incoming).length > 1500000)
    throw Error('Too many mobile changes in one request.');
  if (queue.kind === 'empty' && (queue.format!=null&&queue.format!==1 || Object.keys(queue).some(k=>k!=='kind'&&k!=='format')))
    throw Error('Invalid change placeholder. No changes were written.');
  if (queue.kind === 'empty') queue = {kind:'phone-edits',format:1,pair:snapshot.pair,operations:[]};
  if (queue.kind !== 'phone-edits' || queue.format !== 1 || queue.pair !== snapshot.pair || !Array.isArray(queue.operations))
    throw Error('Changes file is invalid. No changes were written.');
  const ops = new Map();
  for (const op of queue.operations.concat(incoming)) {
    if (!validOperation_(op)) throw Error('Invalid mobile operation.');
    if (!Object.prototype.hasOwnProperty.call(snapshot.receipts,op.id)) {
      if (!(snapshot.mobileVersion>=15) && ['schedule','edit','trash','restore','project','target'].includes(op.action))
        throw Error('Update the Mac to 2.9.0 and sync before sending these changes.');
      if (ops.has(op.id) && JSON.stringify(ops.get(op.id), Object.keys(ops.get(op.id)).sort()) !== JSON.stringify(op, Object.keys(op).sort()))
        throw Error('Conflicting operation identifier.');
      ops.set(op.id,op);
    }
  }
  if (ops.size > 1000) throw Error('Open the Mac app to process queued edits.');
  return {kind:'phone-edits', format:1, pair:snapshot.pair, operations:[...ops.values()]};
}
function exchange(pair, incoming, revision) {
  const lock = LockService.getScriptLock();
  lock.waitLock(15000);
  try {
    const files = documents_();
    const snapshot = read_(files.mac);
    if (snapshot.kind === 'empty') return {waiting:true};
    const current = snapshot.revision === undefined ? 0 : snapshot.revision;
    if (!Number.isSafeInteger(current) || current < 0 || current < (revision || 0))
      throw Error('Drive snapshot is behind this device. Wait for Mac sync.');
    if (!pair && (!Array.isArray(incoming) || incoming.length))
      throw Error('Connect a Mac snapshot before sending changes.');
    const old = read_(files.phone);
    const next = combine_(snapshot,old,pair,incoming);
    if (JSON.stringify(old) !== JSON.stringify(next))
      Drive.Files.update({},files.phone,blob_(next),{fields:'id'});
    return {snapshot:snapshot};
  } finally { lock.releaseLock(); }
}
