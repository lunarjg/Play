import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, rm } from 'node:fs/promises';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { DatabaseSync } from 'node:sqlite';
import { once } from 'node:events';
import { request } from 'node:http';
import { createAtlasServer } from './index.mjs';

const origin = 'https://atlas.example.test';
const canonicalHost = new URL(origin).host;
const password = '테스트 전용 합성 비밀번호 12';
const profile = { nick:'합성 탐험가', title:'수학 입문', level:3, totalXP:250 };

async function fixture(t, database=':memory:', registrationMode) {
  const server = createAtlasServer({ database, origin, registrationMode });
  server.listen(0, '127.0.0.1');
  await once(server,'listening');
  const stop = () => new Promise(resolve => server.close(resolve));
  t.after(async () => { if (server.listening) await stop(); });
  async function send(method,path,data,cookie='',headers={}) {
    const text=data===undefined?'':JSON.stringify(data);
    const result=await new Promise((resolve,reject) => {
      const req=request({host:'127.0.0.1',port:server.address().port,path,method,headers:{
        host:canonicalHost,origin,'Content-Type':'application/json','Content-Length':Buffer.byteLength(text),Cookie:cookie,...headers
      }}, res=>{
        const chunks=[];
        res.on('data',chunk=>chunks.push(chunk));
        res.on('end',()=>resolve({status:res.statusCode,headers:res.headers,raw:Buffer.concat(chunks).toString()}));
        res.on('error',reject);
      });
      req.on('error',reject); req.end(text);
    });
    return {...result, data:result.headers['content-type']?.startsWith('application/json') ? JSON.parse(result.raw) : null,
      cookie:result.headers['set-cookie']?.[0]?.split(';')[0]};
  }
  const invite = () => new URL(server.issueInvite()).hash.slice('#invite='.length);
  async function signup(username) {
    const result=await send('POST','/api/signup',{username,password,invite:invite()});
    assert.equal(result.status,201,result.raw);
    return result;
  }
  return {send,signup,stop,invite};
}

test('accounts persist across restart; session rotation, logout and credential storage',async t=>{
  const dir=await mkdtemp(join(tmpdir(),'atlas-server-'));
  t.after(()=>rm(dir,{recursive:true,force:true}));
  const database=join(dir,'users.sqlite');
  let f=await fixture(t,database);
  assert.deepEqual((await f.send('GET','/api/session')).data,{user:null,profile:null,registrationMode:'public'});
  const s=await f.signup('Atlas_123');
  assert.deepEqual(s.data,{user:{username:'atlas_123'},profile:null});
  const header=s.headers['set-cookie'][0];
  for(const attribute of ['__Host-atlas_session=','Secure','HttpOnly','SameSite=Lax','Path=/']) assert.ok(header.includes(attribute));
  assert.equal((await f.send('POST','/api/signup',{username:'ATLAS_123',password,invite:f.invite()})).status,409);
  assert.equal((await f.send('POST','/api/login',{username:'atlas_123',password:'incorrect password'})).status,401);
  await f.stop();
  const db=new DatabaseSync(database);
  const stored=db.prepare('SELECT * FROM users').get();
  assert.equal(stored.salt.length,16);
  assert.equal(stored.password_hash.length,32);
  assert.notEqual(Buffer.from(stored.password_hash).toString(),password);
  assert.notEqual(db.prepare('SELECT digest FROM sessions').get().digest,s.cookie.split('=')[1]);
  db.close();
  f=await fixture(t,database);
  assert.equal((await f.send('GET','/api/session',undefined,s.cookie)).data.user.username,'atlas_123');
  const login=await f.send('POST','/api/login',{username:'atlas_123',password},s.cookie);
  assert.equal(login.status,200);
  assert.notEqual(login.cookie,s.cookie);
  assert.equal((await f.send('GET','/api/session',undefined,s.cookie)).data.user,null);
  assert.equal((await f.send('POST','/api/logout',{},login.cookie)).status,200);
  assert.equal((await f.send('GET','/api/session',undefined,login.cookie)).data.user,null);
});

test('friend actions are scoped to sender/recipient and profile sharing needs consent',async t=>{
  const {send,signup}=await fixture(t);
  const {cookie:a}=await signup('aaa'), {cookie:b}=await signup('bbb'), {cookie:c}=await signup('ccc');
  const peers=async (cookie)=>(await send('GET','/api/friends',undefined,cookie)).data;
  const to=(verb,path,username,cookie)=>send(verb,'/api/friends'+path,{username},cookie);
  assert.equal((await send('GET','/api/friends')).status,401);
  assert.equal((await to('POST','/requests','aaa',a)).status,400);
  assert.equal((await to('POST','/requests','unknownname',a)).status,404);
  assert.equal((await to('POST','/requests','bbb',a)).status,200);
  assert.equal((await to('POST','/requests','bbb',a)).data.outgoing.length,1);
  assert.deepEqual((await peers(b)).incoming,[{username:'aaa'}]);
  assert.equal((await to('POST','/accept','bbb',a)).status,409);
  assert.equal((await to('POST','/accept','aaa',c)).status,409);
  assert.deepEqual(await peers(c),{friends:[],incoming:[],outgoing:[]});
  assert.equal((await to('POST','/accept','aaa',b)).status,200);
  assert.deepEqual((await peers(b)).friends,[{username:'aaa',profile:null}]);
  assert.equal((await send('PUT','/api/profile',{...profile,cleared:{private:true}},a)).status,400);
  assert.equal((await send('PUT','/api/profile',profile,a)).status,200);
  assert.deepEqual((await peers(b)).friends,[{username:'aaa',profile}]);
  assert.equal((await send('POST','/api/logout',{},c)).data.user,null);
  assert.equal((await send('DELETE','/api/profile',{},a)).status,200);
  assert.equal((await peers(b)).friends[0].profile,null);
  assert.equal((await to('DELETE','','bbb',a)).status,200);
  assert.deepEqual((await peers(b)).friends,[]);
  await to('POST','/requests','bbb',a);
  assert.equal((await to('POST','/reject','aaa',b)).status,200);
  assert.deepEqual((await peers(a)).outgoing,[]);
  await to('POST','/requests','bbb',a);
  assert.equal((await to('DELETE','/requests','bbb',a)).status,200);
  assert.deepEqual((await peers(b)).incoming,[]);
});

test('two simultaneous signups or friend requests create at most one row',async t=>{
  const {send,signup,invite}=await fixture(t);
  const signupBoth=await Promise.all([1,2].map(()=>send('POST','/api/signup',{username:'runner',password,invite:invite()})));
  assert.deepEqual(signupBoth.map(r=>r.status).sort(),[201,409]);
  const a=signupBoth.find(r=>r.status===201).cookie, b=(await signup('sender')).cookie;
  const requests=await Promise.all([
    send('POST','/api/friends/requests',{username:'runner'},b),
    send('POST','/api/friends/requests',{username:'sender'},a)
  ]);
  assert.deepEqual(requests.map(r=>r.status).sort(),[200,409]);
});

test('public site serves only release assets and enforces origin, format, size and auth quotas',async t=>{
  const {send,signup,invite}=await fixture(t);
  assert.equal((await send('GET','/api/health')).data.ok,true);
  assert.match((await send('GET','/')).raw,/Math Atlas/);
  assert.equal((await send('GET','/server/storage.mjs')).status,404);
  assert.equal((await send('GET','/tests/fixture-progress.json')).status,404);
  const data={username:'sample',password,invite:invite()};
  assert.equal((await send('POST','/api/signup',data,'',{origin:'https://other.example'})).status,403);
  assert.equal((await send('POST','/api/signup',data,'',{host:'elsewhere.example'})).status,400);
  assert.equal((await send('POST','/api/signup',data,'',{'content-type':'text/plain'})).status,415);
  assert.equal((await send('POST','/api/signup',{...data,password:'x'.repeat(5000)})).status,413);
  assert.equal((await send('POST','/api/signup',{...data,password:'too short'})).status,400);
  const account=await signup('sample');
  for(let n=0;n<9;n++) assert.equal((await send('POST','/api/signup',data)).status,409);
  assert.equal((await send('POST','/api/signup',{username:'second',password,invite:invite()})).status,429);
  assert.equal((await send('GET','/api/session',undefined,account.cookie)).data.user.username,'sample');
});

test('public origins use HTTPS and databases live outside site assets',()=>{
  assert.throws(()=>createAtlasServer({database:':memory:',origin:'http://atlas.example.test'}),/HTTPS/);
  assert.throws(()=>createAtlasServer({database:new URL('../site/private.sqlite',import.meta.url).pathname,origin}),/outside/);
});

test('signup needs a live one-use invite, including during concurrent claims', async t => {
  const {send,signup,invite} = await fixture(t,':memory:','invite');
  const register = (username, token) => send('POST','/api/signup',{username,password,invite:token});
  assert.equal((await register('uninvited', undefined)).status, 400);
  assert.equal((await register('uninvited', '0'.repeat(64))).status, 403);
  await signup('taken');
  const token = invite();
  assert.equal((await register('taken', token)).status, 409);
  const results = await Promise.all(['new_alice','new_bob'].map(name => register(name, token)));
  assert.deepEqual(results.map(r => r.status).sort(), [201,403]);
  assert.equal((await register('reuse', token)).status, 403);
});

test('invites persist as digests and expire before redemption', async t => {
  const dir = await mkdtemp(join(tmpdir(),'atlas-invite-'));
  t.after(() => rm(dir,{recursive:true,force:true}));
  const path = join(dir,'users.sqlite');
  let f = await fixture(t,path);
  const stale = f.invite();
  await f.stop();
  const db = new DatabaseSync(path);
  assert.notEqual(db.prepare('SELECT digest FROM signup_invites').get().digest, stale);
  db.exec('UPDATE signup_invites SET expires=0');
  db.close();
  f = await fixture(t,path);
  const valid = f.invite();
  await f.stop();
  f = await fixture(t,path);
  assert.equal((await f.send('POST','/api/signup',{username:'expired',password,invite:stale})).status,403);
  assert.equal((await f.send('POST','/api/signup',{username:'invited',password,invite:valid})).status,201);
});

test('operators can open and close registration on the same database', async t => {
  const dir = await mkdtemp(join(tmpdir(),'atlas-registration-'));
  t.after(() => rm(dir,{recursive:true,force:true}));
  const path = join(dir,'accounts.sqlite');
  let f = await fixture(t,path);
  const credentials = {username:'walk_in',password};
  assert.equal((await f.send('GET','/api/session')).data.registrationMode,'public');
  assert.equal((await f.send('POST','/api/signup',credentials)).status,201);
  assert.equal((await f.send('POST','/api/signup',credentials)).status,409);
  await f.stop();
  f = await fixture(t,path,'invite');
  assert.equal((await f.send('POST','/api/signup',{username:'late',password})).status,400);
  assert.equal((await f.send('POST','/api/login',credentials)).status,200);
  assert.throws(() => createAtlasServer({database:':memory:',origin,registrationMode:'typo'}), /ATLAS_REGISTRATION/);
});
