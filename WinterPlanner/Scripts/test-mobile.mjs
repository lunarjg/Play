import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import {webcrypto} from 'node:crypto';

const root=new URL('../',import.meta.url);
const client=fs.readFileSync(new URL('Mobile/Index.html',root),'utf8');
const server=fs.readFileSync(new URL('Mobile/Code.gs',root),'utf8');
const script=client.match(/<script>([\s\S]*?)<\/script>/)[1];
new vm.Script(script);
const ids=new Set([...client.matchAll(/\bid="([\w-]+)"/g)].map(m=>m[1]));
for(const m of script.matchAll(/\$\('([\w-]+)'\)/g))assert(ids.has(m[1]),'Missing interface control '+m[1]);
const s=JSON.parse(fs.readFileSync(process.argv[2],'utf8'));
const block=client.match(/<script type="application\/json" id="catalogData">([\s\S]*?)<\/script>/)[1];
const resource=JSON.parse(fs.readFileSync(new URL('Resources/catalog.json',root),'utf8'));
const ctx=vm.createContext({console,google:undefined,document:{getElementById:id=>id==='catalogData'?{textContent:block}:null},structuredClone,crypto:webcrypto,s,resource});
vm.runInContext(server,ctx);
vm.runInContext(script.slice(0,script.indexOf("for(const b of document.querySelectorAll('nav button'))b.onclick")),ctx);
// Include the stopwatch accumulator without registering UI listeners.
vm.runInContext(script.slice(script.indexOf('function collect('),script.indexOf("$('start').onclick=")),ctx);
const ev=expr=>vm.runInContext(expr,ctx);
const check=(test,label)=>{assert(test,label);console.log('PASS  '+label)};
check(ev("validSnapshot(s)"),'Swift mobile projection accepted by JavaScript');
ev("receive(state,s);enqueue(state,{action:'add',title:'연구 계획',category:'Research'});const newID=state.ops[0].id;enqueue(state,{action:'complete',item:newID,before:'Unscheduled'})");
check(ev("projected().items.find(x=>x.id===newID).status==='Completed'"),'Offline add and completion appear immediately');
ev("const batch=combine_(s,{kind:'empty'},s.pair,state.ops)");
check(ev("combine_(s,batch,s.pair,state.ops).operations.length===2"),'Google queue retry deduplicates the two changes');
check(ev("combine_(s,batch,s.pair,[{...state.ops[0],title:state.ops[0].title}]).operations.length===2"),'Repeated operation retains identity');
assert.throws(()=>ev("combine_(s,batch,'another',state.ops)"));console.log('PASS  Foreign Google pairing rejected');
assert.throws(()=>ev("combine_(s,batch,s.pair,[{...state.ops[0],title:'different'}])"));console.log('PASS  Queued identifier collision rejected');
ev("const next=structuredClone(s);next.receipts[newID]='';next.receipts[state.ops[1].id]='Changed on Mac';receive(state,next)");
check(ev("state.ops.length===0 && state.issues.length===1 && combine_(next,batch,s.pair,[]).operations.length===0"),'Acknowledgment clears accepted edits and surfaces conflicts');
ev("const c={since:new Date(2027,0,15,23,59).getTime(),elapsed:0,parts:[]};collect(c,new Date(2027,0,16,0,2).getTime())");
check(ev("c.parts.length===2 && c.elapsed===180 && c.parts[0].seconds===60 && c.parts[1].seconds===120"),'Focus time splits at midnight');
ev("collect(c,new Date(2027,0,16,1,2).getTime())");
check(ev("c.elapsed===180"),'Paused time excluded from focus total');
assert.throws(()=>ev("receive(state,{...s,revision:1});receive(state,{...s,revision:0})"));console.log('PASS  Stale manual snapshot rejected');
check(ev("combine_(s,batch,s.pair,[{action:'goal',id:uuid()},{action:'chapter',id:uuid()}]).operations.length===4"),'Goal and chapter changes join the pending queue');
check(ev("validSnapshot(s)&&!('xp' in s)&&!('level' in s)&&validSnapshot({...s,xp:10,level:1})"),'Current and legacy snapshots work without score requirements');
check(ev("catalog().books.every(b=>b.stages.every(stage=>stage.length===2))&&s.projects.every(p=>!('chapterXP' in p))"),'Chapter data omits scores');
// Textbook catalog embedded in the page.
check(ev("catalog().books.length===resource.books.length && catalog().categories.length===resource.categories.length && catalog().books.every((b,i)=>b.id===resource.books[i].id && b.stages.length===resource.books[i].stages.length)"),'Embedded catalog matches the Mac app resource');
ev("const sample=resource.books.find(b=>b.stages.length>1);const first=sample.stages.slice().sort((x,y)=>x.n-y.n)[0];const field=resource.categories.find(k=>k.key===sample.categories[0])");
check(ev("searchBooks(sample.title.toUpperCase(),'')[0].book.id===sample.id && searchBooks(sample.author.toLowerCase(),'').some(h=>h.book.id===sample.id) && searchBooks(first.title,'').some(h=>h.book.id===sample.id && h.chapters.includes(1))"),'Search by title, author and chapter title ignores case');
check(ev("searchBooks(field.ko,'').some(h=>h.book.id===sample.id) && searchBooks(field.ko.slice(0,2),'').length>0 && searchBooks('',field.key).every(h=>h.book.categories.includes(field.key)) && searchBooks('',field.key).some(h=>h.book.id===sample.id)"),'Korean field names and the field filter find books');
check(ev("const ranked=searchBooks('','');ranked.findIndex(h=>!h.book.stages.length)===-1||ranked.slice(ranked.findIndex(h=>!h.book.stages.length)).every(h=>!h.book.stages.length)"),'Books without chapters are listed last');
ev("const linkOp=Object.assign({id:uuid()},linkOperation(catalog().books.find(b=>b.id===sample.id),'',2,sample.stages.length,true))");
check(ev("linkOp.stages===sample.stages.length && linkOp.from===2 && linkOp.finished===true && linkOp.project===null && combine_(s,{kind:'empty'},s.pair,[linkOp]).operations.length===1"),'Textbook link joins the Google queue');
assert.throws(()=>ev("linkOperation(catalog().books.find(b=>b.id===sample.id),'',3,2,true)"));assert.throws(()=>ev("linkOperation({stages:[]},'',1,1,false)"));console.log('PASS  Invalid textbook ranges and books without chapters rejected');
check(ev("const linked=s.projects.find(p=>p.book);const plain=s.projects.find(p=>Array.isArray(p.done)&&!p.book);const li=chapterInfo(linked),pi=chapterInfo(plain);li.titled&&li.name(1)===(linked.chapterLabels[0]+'. '+linked.chapterTitles[0])&&!pi.titled&&pi.name(3)==='Chapter 3'"),'Linked chapters show catalog titles; others show chapter numbers');
check(ev("validSnapshot({...s,projects:s.projects.map(({book,chapterTitles,chapterXP,chapterLabels,...rest})=>rest)})"),'Snapshots from Mac 1.1 without textbook fields still load');
const setup=JSON.parse(fs.readFileSync(new URL('Mobile/appsscript.json',root),'utf8'));
check(setup.webapp.access==='MYSELF'&&setup.oauthScopes.length===1&&setup.oauthScopes[0].endsWith('/drive.file'),'Deployment defaults to owner-only per-file Drive access');
if(process.argv[3]){
 const sampleTitle=JSON.stringify(resource.books.find(b=>b.stages.length>1).title).slice(1,-1).replaceAll("'","\\'");
 const smoke=`(async()=>{
  const stamp=(msg)=>{document.title=msg;document.getElementById('notice').textContent=msg};
  try {
    for(let i=0;i<300&&!db;i++)await new Promise(r=>setTimeout(r,50));
    if(!db)throw Error('IndexedDB unavailable');
    await change(local=>receive(local,${JSON.stringify(s).replaceAll('<','\\u003c')}));
    $('title').value='모바일 검증';$('add').requestSubmit();
    await new Promise(r=>setTimeout(r,200));await saveChain;
    if(!$('plans').textContent.includes('모바일 검증'))throw Error('Phone add not visible');
    const last=$('plans').lastElementChild;last.querySelector('button').click();
    await new Promise(r=>setTimeout(r,200));await saveChain;
    if(!last||!$('plans').lastElementChild.textContent.includes('Completed'))throw Error('completion not visible');
    tab('focus');$('minutes').value='25';$('manual').requestSubmit();
    await new Promise(r=>setTimeout(r,200)); await saveChain;
    const loaded=await load();if(!loaded.ops.some(o=>o.action==='focus'&&o.seconds===1500))throw Error('focus not persisted');
    tab('goals');
    const linkedRow=[...$('projects').querySelectorAll('select')].find(x=>x.options.length&&x.options[0].textContent.includes('. '));
    if(!linkedRow||!$('projects').textContent.includes('Complete chapter'))throw Error('linked chapter titles not visible');
    $('bookQuery').value='${sampleTitle}';$('bookQuery').dispatchEvent(new Event('input'));
    const hit=$('bookResults').querySelector('button.result');if(!hit)throw Error('search shows no textbook');hit.click();
    if($('linkBook').hidden||!$('linkFrom').options.length)throw Error('link form not shown');
    $('linkFrom').value='2';$('linkFrom').dispatchEvent(new Event('change'));$('linkBook').requestSubmit();
    await new Promise(r=>setTimeout(r,200)); await saveChain;
    const after=await load();if(!after.ops.some(o=>o.action==='link'&&o.from===2))throw Error('link not persisted');
    if(!$('projects').textContent.includes('awaiting Mac'))throw Error('pending link not shown');
    tab('sync');stamp('PASS — browser add, complete, focus, textbook search and link, IndexedDB reload');
  } catch(e){stamp('FAIL — '+e.message)}
 })()`;
 // Isolate the test database from all actual mobile data.
 const test=client.replace("'winter-planner-mobile-v1'","'winter-planner-verify-"+Date.now()+"'").replace('</body>','<script>'+smoke+'</script></body>');
 fs.writeFileSync(process.argv[3],test);
}

// Model a visible Apps Script page with delayed callbacks and no persistent storage.
const nodes={},requests=[];
const bridge={
  withSuccessHandler(ok){return {withFailureHandler(no){return {exchange(pair,ops,revision){requests.push({ok,no,pair,ops,revision})}}}}}
};
const browser=vm.createContext({google:{script:{run:bridge}},document:{hidden:false,
  getElementById:id=>nodes[id]??={}},navigator:{onLine:true},structuredClone,crypto:webcrypto,
  setTimeout,clearTimeout,s});
const mobile=code=>vm.runInContext(code,browser);
mobile(script.slice(0,script.indexOf("function tab(")));
mobile('function render(){};receive(state,s)');
await mobile('exchange()');
assert.equal(requests.length,0);
const nextTurn=()=>new Promise(ok=>setImmediate(ok));
const manual=mobile('exchange(true)');await nextTurn();
assert.equal(requests.length,1);
requests.shift().ok({snapshot:s});await manual;
console.log('PASS  Drive requires opt-in and manual sync works independently');
await mobile("change(x=>{x.automatic=true;enqueue(x,{action:'add',title:'First'})})");
browser.navigator.onLine=false;
await mobile('exchange()');assert.equal(requests.length,0);
assert.equal(mobile('state.ops.length'),1);
browser.navigator.onLine=true;
const send=mobile('exchange()');await nextTurn();
assert.equal(requests.length,1);
const first=requests.shift();
await mobile("change(x=>enqueue(x,{action:'add',title:'Second'}))");
await mobile('exchange()');assert.equal(requests.length,0);
first.ok({snapshot:s});await nextTurn();
assert.equal(requests.length,1);const second=requests.shift();
assert.equal(second.ops.length,2);
second.no(Error('Timeout'));await send;
assert.equal(mobile('state.ops.length'),2);
console.log('PASS  Offline edits, in-flight edits and transport failure survive coalesced requests');
const retry=mobile('exchange()');await nextTurn();
const last=requests.shift();
assert.equal(last.ops[0].id,first.ops[0].id);
const ack=structuredClone(s);ack.receipts[last.ops[0].id]='';ack.receipts[last.ops[1].id]='Check on Mac';
last.ok({snapshot:ack});await retry;
assert.equal(mobile('state.ops.length'),0);
assert.equal(mobile('state.rejected[0].op.title'),'Second');
assert.throws(()=>mobile('receive(state,s)'),/history/);
browser.document.hidden=true;await mobile('exchange()');assert.equal(requests.length,0);
console.log('PASS  Retry keeps IDs, preserves rejected payloads, rejects receipt rollback and respects visibility');

ev(`const restored=structuredClone(initial), recovered=portableSession(state);
importMobile(restored,recovered);importMobile(restored,recovered)`);
check(ev("restored.rejected.length===1 && !restored.ops.length && restored.rejected[0].reason==='Changed on Mac'"),'Rejected payloads survive repeated portable session imports');
ev(`const legacy={kind:'mobile-session',format:1,snapshot:s,ops:batch.operations,clock:null};
const older=structuredClone(initial);importMobile(older,legacy);
const recent={...recovered,snapshot:{...recovered.snapshot,revision:8}};
importMobile(older,recent); importMobile(older,legacy)`);
check(ev("older.snapshot.revision===8 && !older.ops.length && older.rejected.length===1"),'Legacy session upgrade and stale retry preserve the newer receipt history');
ev("const conflict=structuredClone(initial);importMobile(conflict,legacy)");
assert.throws(()=>ev("importMobile(conflict,{...legacy,ops:[{...legacy.ops[0],title:'other'}]})"),/Conflicting operation/);
assert.throws(()=>ev("importMobile(conflict,{...legacy,snapshot:{...s,pair:uuid()}})"),/another planner/);
check(ev("conflict.ops.length===2 && conflict.ops[0].title===legacy.ops[0].title"),'Conflicting imports leave pending edits intact');
assert.throws(()=>ev("importMobile(conflict,{...legacy,ops:[{id:uuid(),action:'focus',seconds:'x'}]})"),/Invalid mobile session/);
assert.throws(()=>ev("importMobile(conflict,{...legacy,ops:[{id:uuid(),action:'add',category:'Invalid'}]})"),/Invalid mobile session/);
console.log('PASS  Malformed edits cannot poison the shared queue');
ev("checkSize('mobile-session',13*1024*1024)");
assert.throws(()=>ev("checkSize('mobile-snapshot',13*1024*1024)"),/12 MB/);
assert.throws(()=>ev("checkSize('mobile-session',33*1024*1024)"),/32 MB/);
console.log('PASS  Portable backup size allows extra edits and enforces the import ceiling');
ev(`const paused={...legacy,clock:{id:uuid(),since:null,elapsed:10,parts:[{time:1700000000,seconds:10}]}};
const replay=structuredClone(initial);importMobile(replay,paused);replay.clock=null;
enqueue(replay,{id:paused.clock.id,action:'focus',seconds:10,time:1700000000});importMobile(replay,paused)`);
check(ev("!replay.clock"),'Finished timer is not revived by importing a stale session');
ev("receive(replay,{...s,receipts:{...s.receipts,[paused.clock.id]:''}});importMobile(replay,paused)");
check(ev("!replay.clock"),'Mac acknowledgment prevents duplicate timer recovery');
ev(`const parallel=structuredClone(initial);importMobile(parallel,paused);
parallel.clock.parts.push({time:1700000100,seconds:15});
receive(parallel,{...s,receipts:{...s.receipts,[paused.clock.id]:''}})`);
assert.throws(()=>ev('checkTimer(parallel)'),/ended elsewhere/);
check(ev('parallel.clock.parts.length===2 && parallel.ops.length===legacy.ops.length'),'A remote finish blocks duplicate timer segments and preserves local details');
ev(`const cancelled=structuredClone(initial);importMobile(cancelled,legacy);
cancelled.discarded=[paused.clock.id];
const migrated=structuredClone(initial);importMobile(migrated,portableSession(cancelled));importMobile(migrated,paused)`);
check(ev('!migrated.clock'),'Discard history survives portable backup and blocks stale timer revival');
ev(`const fromBook=bookContext(s,linked.id), fromPlain=bookContext(s,plain.id);
const textEdit={id:uuid(),action:'chapter',...fromBook,chapter:2,marked:true};
const switched={...linked,book:{...linked.book,id:'replacement'}};
const timed=structuredClone(initial);receive(timed,s);
timed.clock={id:uuid(),since:null,elapsed:30,...fromBook,parts:[{seconds:10,time:1700000000},{seconds:20,time:1700000200}]};
const backupClock=structuredClone(initial);importMobile(backupClock,portableSession(timed));
receive(backupClock,{...s,projects:[switched]});finishTimer(backupClock)`);
check(ev("fromPlain.book==='' && chapterMatches(textEdit,linked) && !chapterMatches(textEdit,switched) && chapterMatches({...textEdit,book:undefined},switched)"),'Chapter overlays follow the original book and accept legacy edits');
check(ev("backupClock.ops.length===2 && backupClock.ops.every(op=>op.book===linked.book.id) && combine_(s,{kind:'empty'},s.pair,backupClock.ops).operations[0].book===linked.book.id"),'Every timer segment keeps its start-time textbook through backup, relink and Drive');
ev("const oldTimer=structuredClone(initial);receive(oldTimer,s);oldTimer.clock={...paused.clock,project:linked.id};finishTimer(oldTimer)");
check(ev("!Object.hasOwn(oldTimer.ops[0],'book')"),'Legacy timers without textbook metadata remain usable');

// File-backed Android clients must not send edits unsupported by older Mac snapshots.
ev(`const modern={...s,mobileVersion:15,items:[],agenda:[],goals:[],projects:[],dailySeconds:{},asOf:'2027-01-05',trash:[]};
const previous={...modern,mobileVersion:undefined};
const series={id:uuid(),action:'schedule',title:'Study',category:'Self Study',
 payload:JSON.stringify({first:'2027-01-05',last:'2027-01-05',zone:'UTC',frequency:'Weekly',allDay:true})};
const modernState=structuredClone(initial);
receive(modernState,modern);
enqueue(modernState,series);`);
assert.throws(()=>ev('receive(modernState,previous)'),/2\.9\.0/);
assert.throws(()=>ev("combine_(previous,{kind:'empty'},previous.pair,modernState.ops)"),/2\.9\.0/);
assert.throws(()=>ev("combine_(modern,{kind:'empty',operations:[series]},modern.pair,[])"),/placeholder/);
check(ev("validOp(series)&&modernState.ops.length===1&&combine_(modern,{kind:'empty'},modern.pair,modernState.ops).operations.length===1"),'Downgrades and malformed placeholders cannot clear pending calendar edits');
ev("const invalidRows=[{...series,payload:'{'},{...series,item:uuid()},{...series,action:'edit',item:uuid(),payload:'{}'},{id:uuid(),action:'restore',item:uuid(),payload:JSON.stringify({stamp:''})}]");
check(ev('invalidRows.every(o=>!validOp(o))'),'Invalid edit payloads rejected at portable import');
check(ev("validOp({...series,action:'edit',item:uuid(),payload:JSON.stringify({stamp:'base',metadataOnly:true})})"),'Metadata-only edits preserve precise times without re-serializing the schedule');
check(ev(`!validSnapshot({...modern,items:[{id:uuid(),title:'missing stamp'}]}) &&
 !validSnapshot({...modern,agenda:[{item:uuid(),first:'2027-01-01',last:'2027-01-01',time:1e100}]}) &&
 !validSnapshot({...modern,projects:[{id:uuid(),title:'bad',done:[],baseline:-1e20,chapters:1e20}]}) &&
 !validSnapshot({...modern,trash:[{}]})`),'Malformed Mac metadata cannot poison the local calendar');
browser.document.hidden=false;
await mobile('change(x=>{x.automatic=false})');
const explicit=mobile('exchange(true)');await nextTurn();
await mobile('exchange(true)');
requests.shift().ok({snapshot:ack});await nextTurn();
assert.equal(requests.length,1);
requests.shift().ok({snapshot:ack});await explicit;
console.log('PASS  Manual retries remain manual when automatic sync is off');
