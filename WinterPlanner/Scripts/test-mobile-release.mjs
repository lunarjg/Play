import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
const [file,fixture]=process.argv.slice(2);
const read=name=>execFileSync('unzip',['-p',file,name],{encoding:'utf8'});
const documents=new Map(),properties=new Map();
const source=JSON.parse(readFileSync(fixture,'utf8'));
const lock={acquired:false,waitLock(){assert(!this.acquired);this.acquired=true},releaseLock(){this.acquired=false}};
const env={PropertiesService:{getUserProperties:()=>({getProperty:k=>properties.get(k),setProperty:(k,v)=>properties.set(k,v)})},
LockService:{getScriptLock:()=>lock},Utilities:{newBlob:s=>s},Drive:{Files:{
 create:(meta,value)=>{const id=String(documents.size+1);documents.set(id,{meta,value});return {id}},
 get:(id,options)=>options.alt?documents.get(id).value:{size:documents.get(id).value.length,trashed:false},
 update:(meta,id,value)=>documents.get(id).value=value
}},HtmlService:{createHtmlOutput:html=>({html,setTitle(){return this},addMetaTag(){return this}})}};
vm.createContext(env);vm.runInContext(read('Google/Code.gs'),env);
assert.equal(env.doGet().html,read('WinterPlanner.html'));console.log('PASS  Embedded Google web app matches standalone HTML');
assert(env.exchange('',[]).waiting && documents.size===3 && !lock.acquired);console.log('PASS  Simulated first connection creates the two documents and folder');
documents.get(properties.get('macDoc')).value=JSON.stringify(source);
const op={id:'53EDB1C7-FC6C-43BF-94A2-DC620F27CAA5',action:'focus',seconds:1500,time:1800000000};
const reply=env.exchange(source.pair,[op]);assert.equal(reply.snapshot.pair,source.pair);
env.exchange(source.pair,[op]);
assert.equal(JSON.parse(documents.get(properties.get('phoneDoc')).value).operations.length,1);
source.receipts[op.id]='';documents.get(properties.get('macDoc')).value=JSON.stringify(source);
env.exchange(source.pair,[]);assert.equal(JSON.parse(documents.get(properties.get('phoneDoc')).value).operations.length,0);
console.log('PASS  Simulated Drive exchange preserves edits until Mac confirmation');
const before=documents.get(properties.get('phoneDoc')).value;
assert.throws(()=>env.exchange(source.pair,[op],(source.revision??0)+1),/behind/);
assert.throws(()=>env.exchange('',[op],0),/Connect/);
assert.equal(documents.get(properties.get('phoneDoc')).value,before);
assert(!lock.acquired);
console.log('PASS  Stale Drive revisions and unpaired uploads leave queue intact and release lock');
const other={...op,id:'53EDB1C7-FC6C-43BF-94A2-DC620F27CAA6'};
env.exchange(source.pair,[other]);
const queued=documents.get(properties.get('phoneDoc')).value;
assert.throws(()=>env.exchange(source.pair,[{...op,seconds:'bad'}]),/Invalid mobile operation/);
documents.get(properties.get('macDoc')).value=JSON.stringify({...source,receipts:{[other.id]:false}});
assert.throws(()=>env.exchange(source.pair,[]),/snapshot/);
assert.equal(documents.get(properties.get('phoneDoc')).value,queued);
assert(!lock.acquired);
console.log('PASS  Invalid wire fields and corrupt receipts cannot poison or clear Drive edits');
