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
const ctx=vm.createContext({console,google:undefined,document:{getElementById:()=>null},structuredClone,crypto:webcrypto,s});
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
const setup=JSON.parse(fs.readFileSync(new URL('Mobile/appsscript.json',root),'utf8'));
check(setup.webapp.access==='MYSELF'&&setup.oauthScopes.length===1&&setup.oauthScopes[0].endsWith('/drive.file'),'Deployment defaults to owner-only per-file Drive access');
if(process.argv[3]){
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
    tab('sync');stamp('PASS — browser add, complete, focus, IndexedDB reload');
  } catch(e){stamp('FAIL — '+e.message)}
 })()`;
 // Isolate the test database from all actual mobile data.
 const test=client.replace("'winter-planner-mobile-v1'","'winter-planner-verify-"+Date.now()+"'").replace('</body>','<script>'+smoke+'</script></body>');
 fs.writeFileSync(process.argv[3],test);
}
