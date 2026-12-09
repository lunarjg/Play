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
// Textbook catalog embedded in the page.
check(ev("catalog().books.length===resource.books.length && catalog().categories.length===resource.categories.length && catalog().books.every((b,i)=>b.id===resource.books[i].id && b.stages.length===resource.books[i].stages.length)"),'Embedded catalog matches the Mac app resource');
ev("const sample=resource.books.find(b=>b.stages.length>1);const first=sample.stages.slice().sort((x,y)=>x.n-y.n)[0];const field=resource.categories.find(k=>k.key===sample.categories[0])");
check(ev("searchBooks(sample.title.toUpperCase(),'')[0].book.id===sample.id && searchBooks(sample.author.toLowerCase(),'').some(h=>h.book.id===sample.id) && searchBooks(first.title,'').some(h=>h.book.id===sample.id && h.chapters.includes(1))"),'Search by title, author and chapter title ignores case');
check(ev("searchBooks(field.ko,'').some(h=>h.book.id===sample.id) && searchBooks(field.ko.slice(0,2),'').length>0 && searchBooks('',field.key).every(h=>h.book.categories.includes(field.key)) && searchBooks('',field.key).some(h=>h.book.id===sample.id)"),'Korean field names and the field filter find books');
check(ev("const ranked=searchBooks('','');ranked.findIndex(h=>!h.book.stages.length)===-1||ranked.slice(ranked.findIndex(h=>!h.book.stages.length)).every(h=>!h.book.stages.length)"),'Unscored books are listed after scored ones');
ev("const linkOp=Object.assign({id:uuid()},linkOperation(catalog().books.find(b=>b.id===sample.id),'',2,sample.stages.length,true))");
check(ev("linkOp.stages===sample.stages.length && linkOp.from===2 && linkOp.finished===true && linkOp.project===null && combine_(s,{kind:'empty'},s.pair,[linkOp]).operations.length===1"),'Textbook link joins the Google queue');
assert.throws(()=>ev("linkOperation(catalog().books.find(b=>b.id===sample.id),'',3,2,true)"));assert.throws(()=>ev("linkOperation({stages:[]},'',1,1,false)"));console.log('PASS  Invalid textbook ranges and unscored books rejected');
check(ev("const linked=s.projects.find(p=>p.book);const plain=s.projects.find(p=>Array.isArray(p.done)&&!p.book);const li=chapterInfo(linked),pi=chapterInfo(plain);li.titled&&li.name(1)===(linked.chapterLabels[0]+'. '+linked.chapterTitles[0])&&li.xp(1)===linked.chapterXP[0]&&!pi.titled&&pi.xp(1)===25&&pi.name(3)==='Chapter 3'"),'Linked chapters show catalog titles and XP; others 25 XP');
check(ev("validSnapshot({...s,projects:s.projects.map(({book,chapterTitles,chapterXP,chapterLabels,...rest})=>rest)})"),'Snapshots from Mac 1.1 without textbook fields still load');
// Atlas: the phone computes the same map as Swift (AtlasSummary) from the snapshot and catalog.
if(process.env.PLANNER_ATLAS_FIXTURE){
  ctx.swift=JSON.parse(fs.readFileSync(process.env.PLANNER_ATLAS_FIXTURE,'utf8'));
  ev("var js=atlasSummary(s,catalog())");
  const close=(a,b)=>Math.abs(a-b)<1e-6,plain=v=>JSON.parse(JSON.stringify(v??null));
  const sw=ctx.swift,js=ctx.js;
  assert(close(sw.width,js.width)&&close(sw.height,js.height)&&sw.xp===js.xp&&sw.unplacedXP===js.unplacedXP,'map size and XP');
  assert.deepEqual(plain(js.roads.filter(r=>r.ahead).map(r=>r.from+'>'+r.to)),sw.ahead);
  for(const r of sw.regions){const j=js.regions.find(x=>x.key===r.key);
    for(const k of ['members','settled','suggestions'])assert.deepEqual(plain(j[k]),r[k],r.key+' '+k);
    for(const k of ['inProgress','cleared','unexplored','scored','xp','suggestedByRoad'])assert.equal(j[k],r[k],r.key+' '+k);
    assert(Math.abs(j.progress-r.progress)<1e-4&&(j.era?.key||'')===r.era&&[j.frame.x,j.frame.y,j.frame.w,j.frame.h].every((v,i)=>close(v,r.frame[i])),r.key+' frame/era/progress')}
  for(const [id,b] of Object.entries(sw.books)){const j=js.books.get(id);
    assert(j,id);if(j.x!==undefined||b[0]!==0)assert(close(j.x??0,b[0])&&close(j.y??0,b[1]),id+' position');
    assert.deepEqual(plain([j.status,j.tier,j.done,j.next?.name??'',j.next?.xp??-1]),b.slice(2),id+' status')}
  console.log('PASS  Phone atlas matches Swift: '+sw.regions.length+' regions, '+Object.keys(sw.books).length+' books, layout and suggestions');
  ev("var game=atlasProgress(js,catalog())");
  const game=sw.game;
  assert.deepEqual(plain(ev("js.regions.map(r=>{const f=game.fields.get(r.key);return [r.key,f.state,Math.round(f.requirement.remaining*10000)/10000,f.requirement.text]})")),game.fields);
  assert.deepEqual(plain(ev("game.quests.map(q=>[q.id,q.done,q.requirement.text])")),game.quests);
  assert.deepEqual(plain(ev("game.challenges.map(x=>[x.field,x.reason,x.starter||''])")),game.challenges);
  assert.deepEqual(plain(ev("game.achieved.map(x=>[x.id,x.text])")),game.achieved);
  console.log('PASS  Phone unlocks, quests and next challenges match Swift ('+game.fields.filter(f=>f[1]==='locked').length+' locked fields, '+game.quests.filter(q=>q[1]).length+' quests done)');
  ev("var locked=new Set(js.regions.filter(r=>game.state(r.key)==='locked').map(r=>r.key)),day=atlasPixels(js,false,atlasRoutes(js),locked),night=atlasPixels(js,true,atlasRoutes(js),locked)");
  assert(ev('day.w')===sw.pixels.width&&ev('day.h')===sw.pixels.height,'pixel map size');
  assert.equal(ev('pxChecksum(day.px)'),sw.pixels.day,'day pixel map');
  assert.equal(ev('pxChecksum(night.px)'),sw.pixels.night,'night pixel map');
  console.log('PASS  Phone pixel map is dot-for-dot the Swift map by day and night ('+sw.pixels.width+'×'+sw.pixels.height+' dots, roads routed the same)');
}
ev(`var toy={version:2,eras:[{key:'ancient',en:'Ancient Greece',ko:'고대 그리스',years:'BC',style:'메안더'}],
 categories:[{key:'elem-nt',en:'Elementary Number Theory',ko:'초등 정수론',era:'ancient',origin:'유클리드'},{key:'alg-nt',en:'Algebraic Number Theory',ko:'대수적 정수론',era:'nowhere'},{key:'odd',en:'Odd Field',ko:'기타'}],
 books:[{id:'e1',title:'Euclid',author:'E',edition:'',categories:['elem-nt'],stages:[['1','Primes',20],['2','Congruences',30]]},
  {id:'e2',title:'Heavy Numbers',author:'H',edition:'',categories:['elem-nt','alg-nt'],stages:[['1','Ideals',400],['2','Class groups',500]]},
  {id:'e3',title:'Light Numbers',author:'L',edition:'',categories:['elem-nt'],stages:[['1','Parity',10]]},
  {id:'ruin',title:'Ruin',author:'R',edition:'',categories:['odd'],stages:[]}],
 roads:[['e1','e2','prereq','먼저'],['e1','ghost','next',''],['e2','e2','next',''],['e1','e3','teleport','']]};
var toyEmpty=atlasSummary(null,toy);
var toySnap={projects:[{id:'P1',kind:'Study',title:'Euclid',chapters:2,baseline:0,target:2,done:[1,2],book:{id:'e1',title:'Euclid',author:'E',categories:['elem-nt']},chapterXP:[20,30],chapterTitles:['Primes','Congruences'],chapterLabels:['1','2']},
 {id:'P2',kind:'Study',title:'Heavy',chapters:2,baseline:0,target:2,done:[1],book:{id:'e2',title:'Heavy Numbers',author:'H',categories:['elem-nt','alg-nt']},chapterXP:[400,500],chapterTitles:['Ideals','Class groups'],chapterLabels:['1','2']}]};
var toyMap=atlasSummary(toySnap,toy);`);
check(ev("usableRoads(toy).length===1 && toyEmpty.regions.find(r=>r.key==='elem-nt').suggestions.join()==='e3,e1,e2' && !toyEmpty.regions[0].suggestedByRoad && toyEmpty.regions.find(r=>r.key==='odd').area==='other'"),'Phone atlas ignores bad roads and falls back to light unblocked books');
check(ev("toyMap.regions.find(r=>r.key==='elem-nt').xp===50+400 && toyMap.regions.find(r=>r.key==='alg-nt').xp===0 && toyMap.regions.find(r=>r.key==='alg-nt').inProgress===1 && toyMap.books.get('e1').status==='cleared' && toyMap.books.get('e2').next.name==='2. Class groups'"),'Phone atlas: primary-field XP, counts in every field, next stage');
check(ev("toyEmpty.regions.find(r=>r.key==='elem-nt').era.en==='Ancient Greece' && toyEmpty.regions.find(r=>r.key==='alg-nt').era===null && toyEmpty.regions.find(r=>r.key==='odd').era===null && catalog().categories.every(k=>!k.era||eraOf(catalog(),k.key))"),'Every field era resolves or falls back to the default style');
check(ev("var toyAhead=atlasSummary({projects:[toySnap.projects[0]]},toy);toyAhead.roads.find(r=>r.ahead).to==='e2' && toyAhead.regions.find(r=>r.key==='elem-nt').suggestedByRoad && toyAhead.regions.find(r=>r.key==='elem-nt').suggestions.join()==='e2'"),'Road ahead from a cleared book becomes the suggestion');
ev(`var toyGame={...toy,unlocks:[{field:'elem-nt',requires:[]},{field:'elem-nt',requires:[[{regions:9}]]},{field:'alg-nt',requires:[[{field:'elem-nt',xp:500},{book:'e1'}],[{regions:1}]]},{field:'odd',requires:'bad'},{field:'ghost',requires:[]}],
 quests:[{id:'q1',name:'하나',requires:[[{any:400}]],title:'장인'},{id:'q2',name:'둘',requires:[[{wizard:1}]]},{id:'q3',name:'셋',requires:[[{xp:1000}]]},{id:'q1',name:'중복',requires:[]}]};
var gEmpty=atlasProgress(toyEmpty,toyGame),gPlay=atlasProgress(toyMap,toyGame);`);
check(ev("gEmpty.state('elem-nt')==='open' && gEmpty.state('alg-nt')==='locked' && gEmpty.fields.get('alg-nt').requirement.remaining===1 && gEmpty.quests.length===3 && gEmpty.quests.every(q=>!q.done)"),'Phone unlocks: open fields, locked fields, repeated rules and quests ignored');
check(ev("gPlay.state('alg-nt')==='unlocked' && gPlay.state('odd')==='locked' && gPlay.fields.get('odd').requirement.text==='알 수 없는 조건 (0/1)' && gPlay.quests.map(q=>q.done).join()==='true,false,false' && gPlay.quests[2].requirement.text==='총 1000 XP (450/1000)' && gPlay.titles.join()==='장인' && gPlay.challenges.map(x=>x.field+':'+x.reason).join()==='odd:closest' && gPlay.achieved.map(x=>x.id).join()==='field:alg-nt,quest:q1'"),'Phone unlocks: AND of OR groups, books, visited fields, unknown atoms unmet; quest progress and titles');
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
    const linkedRow=[...$('projects').querySelectorAll('select')].find(x=>x.options.length&&x.options[0].textContent.endsWith(' XP'));
    if(!linkedRow||!$('projects').textContent.includes('Complete chapter · +'))throw Error('linked chapter titles not visible');
    $('bookQuery').value='${sampleTitle}';$('bookQuery').dispatchEvent(new Event('input'));
    const hit=$('bookResults').querySelector('button.result');if(!hit)throw Error('search shows no textbook');hit.click();
    if($('linkBook').hidden||!$('linkFrom').options.length)throw Error('link form not shown');
    $('linkFrom').value='2';$('linkFrom').dispatchEvent(new Event('change'));$('linkBook').requestSubmit();
    await new Promise(r=>setTimeout(r,200)); await saveChain;
    const after=await load();if(!after.ops.some(o=>o.action==='link'&&o.from===2))throw Error('link not persisted');
    if(!$('projects').textContent.includes('awaiting Mac'))throw Error('pending link not shown');
    tab('atlas');renderAtlas();
    const map=atlasCache,canvas=$('atlasMap').querySelector('canvas');
    if(!canvas||canvas.width!==Math.floor(map.width/4)||!$('atlasMap').querySelector('.px-area'))throw Error('pixel map missing');
    const g=canvas.getContext('2d'),dot=(x,y)=>[...g.getImageData(x,y,1,1).data.slice(0,3)].map(v=>v.toString(16).padStart(2,'0')).join('');
    if(dot(0,0)!==(atlasNight()?'172a40':'3e7ca6'))throw Error('canvas not painted');
    const going=map.order.filter(id=>map.books.get(id).status==='in-progress').length;
    if($('atlasMap').querySelectorAll('.px-marker').length!==going)throw Error('in-progress markers missing');
    const tile=$('regions').querySelector('.region-tile');tile.click();
    if($('atlasDetail').hidden||!$('atlasDetail').textContent.includes('books'))throw Error('region detail not shown');
    if(atlasZoom<0.5||!$('atlasMap').querySelector('.px-plaque')||!$('atlasMap').querySelector('.px-book'))throw Error('field zoom does not fit the region');
    const r0=map.regions.find(r=>r.key===atlasSel.region),b0=map.books.get(r0.settled[0]),rect=$('atlasMap').querySelector('.px-stage').getBoundingClientRect();
    $('atlasMap').querySelector('.px-stage').dispatchEvent(new MouseEvent('click',{clientX:rect.left+b0.x*atlasZoom,clientY:rect.top+b0.y*atlasZoom,bubbles:true}));
    if(atlasSel.book!==b0.id||!$('atlasDetail').textContent.includes(b0.title))throw Error('tapping a settlement does not open its book');
    atlasSel={region:r0.key,book:null};renderAtlas();
    const start=$('atlasDetail').querySelector('button.primary');
    if(start){start.click();if($('linkBook').hidden||$('goals').hidden)throw Error('Start does not open linking')}
    tab('sync');stamp('PASS — browser add, complete, focus, textbook search and link, atlas map and region, IndexedDB reload');
  } catch(e){stamp('FAIL — '+e.message)}
 })()`;
 // Isolate the test database from all actual mobile data.
 const test=client.replace("'winter-planner-mobile-v1'","'winter-planner-verify-"+Date.now()+"'").replace('</body>','<script>'+smoke+'</script></body>');
 fs.writeFileSync(process.argv[3],test);
}
