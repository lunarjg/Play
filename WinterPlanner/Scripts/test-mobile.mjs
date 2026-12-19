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
