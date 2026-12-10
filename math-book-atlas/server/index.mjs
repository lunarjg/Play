import { createServer } from 'node:http';
import { createReadStream, existsSync, mkdirSync, realpathSync } from 'node:fs';
import { stat } from 'node:fs/promises';
import { pipeline } from 'node:stream/promises';
import { dirname, extname, join, resolve, sep } from 'node:path';
import { homedir } from 'node:os';
import { isIP } from 'node:net';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { HttpError, openStore, SESSION_DAYS } from './storage.mjs';

const SITE = realpathSync(fileURLToPath(new URL('../site/', import.meta.url)));
const TYPES = { '.html':'text/html; charset=utf-8', '.css':'text/css; charset=utf-8',
  '.js':'application/javascript; charset=utf-8', '.png':'image/png', '.woff2':'font/woff2', '.txt':'text/plain; charset=utf-8' };
const STATIC = /^\/(?:index\.html|style\.css|accounts\.css|catalog\.js|(?:js|questions)\/[\w-]+\.js|covers\/[\w-]+\.png|fonts\/(?:[\w-]+\.woff2|LICENSE\.txt))$/;
const ACTIONS = new Map([
  ['POST /api/friends/requests','request'],['DELETE /api/friends/requests','cancel'],
  ['POST /api/friends/accept','accept'],['POST /api/friends/reject','reject'],['DELETE /api/friends','remove'],
]);

async function body(req, keys, optional = []) {
  if (keys.length && req.headers['content-type']?.split(';')[0].trim().toLowerCase() !== 'application/json') {
    throw new HttpError(415, 'JSON 형식으로 보내 주세요.');
  }
  if (Number(req.headers['content-length']) > 4096) throw new HttpError(413, '요청 내용이 너무 커요.');
  let size=0;
  const chunks=[];
  for await (const chunk of req.iterator({destroyOnReturn:false})) {
    size += chunk.length;
    if (size>4096) { req.resume(); throw new HttpError(413, '요청 내용이 너무 커요.'); }
    chunks.push(chunk);
  }
  let data;
  try { data=size ? JSON.parse(Buffer.concat(chunks).toString('utf8')) : {}; }
  catch { throw new HttpError(400, '잘못된 JSON 요청이에요.'); }
  if (!data || Array.isArray(data) || typeof data!=='object' ||
      Object.keys(data).some(k => !keys.includes(k) && !optional.includes(k)) || !keys.every(k => Object.hasOwn(data,k))) {
    throw new HttpError(400, '허용된 항목만 보내 주세요.');
  }
  return data;
}

async function staticPage(req,res,path) {
  if (path === '/') path='/index.html';
  if (!STATIC.test(path) || !['GET','HEAD'].includes(req.method)) throw new HttpError(404, '페이지를 찾을 수 없어요.');
  const filename = join(SITE,path.slice(1));
  let info;
  try {
    if (!realpathSync(filename).startsWith(SITE+sep)) throw Error('Outside site');
    info=await stat(filename);
  } catch { throw new HttpError(404,'페이지를 찾을 수 없어요.'); }
  if (!info.isFile()) throw new HttpError(404,'페이지를 찾을 수 없어요.');
  res.writeHead(200, {'Content-Type': TYPES[extname(filename)], 'Content-Length': info.size,
    'Cache-Control': 'no-cache' });
  if (req.method==='HEAD') return res.end();
  await pipeline(createReadStream(filename),res);
}

function json(res,status,data) {
  res.writeHead(status,{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store'});
  res.end(JSON.stringify(data));
}

export function createAtlasServer({ database, origin, trustedProxy='', registrationMode='invite' }) {
  if (!['invite','public'].includes(registrationMode)) throw Error('ATLAS_REGISTRATION must be invite or public.');
  const canonical = new URL(origin);
  if (!['https:','http:'].includes(canonical.protocol) || canonical.origin!==origin) {
    throw Error('PUBLIC_ORIGIN must be a canonical origin without a path or trailing slash.');
  }
  const secure = canonical.protocol==='https:';
  if (!secure && !['localhost','127.0.0.1','[::1]'].includes(canonical.hostname)) {
    throw Error('A public origin must use HTTPS.');
  }
  if (trustedProxy && !isIP(trustedProxy)) throw Error('TRUST_PROXY_ADDRESS must be one IP address.');
  if (database!==':memory:') {
    database=resolve(database);
    const insideSite = p => p===SITE || p.startsWith(SITE+sep);
    if (insideSite(database)) throw Error('ATLAS_DB must be outside the website.');
    mkdirSync(dirname(database),{recursive:true,mode:0o700});
    if (insideSite(realpathSync(dirname(database))) || (existsSync(database) && insideSite(realpathSync(database)))) {
      throw Error('ATLAS_DB must be outside the website.');
    }
  }
  const store = openStore(database, registrationMode);
  const cookieName = secure ? '__Host-atlas_session' : 'atlas_session';
  function cookie(token) {
    return cookieName+'='+token+'; Path=/; HttpOnly; SameSite=Lax; Max-Age='+
      (token ? SESSION_DAYS*86400 : 0)+(secure ? '; Secure' : '');
  }

  const server = createServer({maxHeaderSize:16384,headersTimeout:15000,requestTimeout:30000}, async (req,res) => {
    res.setHeader('X-Content-Type-Options','nosniff');
    res.setHeader('Referrer-Policy','same-origin');
    res.setHeader('X-Frame-Options','DENY');
    if (secure) res.setHeader('Strict-Transport-Security','max-age=31536000');
    try {
      if (req.headers.host!==canonical.host) throw new HttpError(400,'사이트 주소를 확인하세요.');
      const path=new URL(req.url,origin).pathname;
      if (!path.startsWith('/api/')) return await staticPage(req,res,path);
      const route=req.method+' '+path;
      if (route==='GET /api/health') return json(res,200,{ok:true});
      if (req.method!=='GET' && req.headers.origin!==origin) {
        throw new HttpError(403,'이 사이트에서 다시 시도하세요.');
      }
      const token = (req.headers.cookie||'').split(';').map(s=>s.trim()).find(s=>s.startsWith(cookieName+'='))?.slice(cookieName.length+1);
      const user=store.getUser(token);
      if (route==='GET /api/session') return json(res,200,{...store.session(user), registrationMode});
      if (route==='POST /api/signup' || route==='POST /api/login') {
        const signup = route === 'POST /api/signup';
        const keys = ['username','password'];
        if (signup && registrationMode === 'invite') keys.push('invite');
        const data = await body(req, keys, signup && registrationMode === 'public' ? ['invite'] : []);
        let ip=req.socket.remoteAddress||'';
        const forwarded=req.headers['x-real-ip'];
        if (trustedProxy && ip===trustedProxy && typeof forwarded==='string' && isIP(forwarded)) ip=forwarded;
        const fresh=await store.authenticate(path.slice(5),data.username,data.password,ip,token,data.invite);
        res.setHeader('Set-Cookie',cookie(fresh));
        return json(res,route==='POST /api/signup'?201:200,store.session(store.getUser(fresh)));
      }
      if (route==='POST /api/logout') {
        await body(req,[]);
        store.logout(token);
        res.setHeader('Set-Cookie',cookie(''));
        return json(res,200,store.session(null));
      }
      if (!user) throw new HttpError(401,'로그인해 주세요.');
      if (route==='GET /api/friends') return json(res,200,store.friends(user.id));
      if (ACTIONS.has(route)) {
        const data=await body(req,['username']);
        return json(res,200,store.changeTie(user.id,data.username,ACTIONS.get(route)));
      }
      if (route==='PUT /api/profile' || route==='DELETE /api/profile') {
        if (req.method==='PUT') store.saveProfile(user.id,await body(req,['nick','title','level','totalXP']));
        else { await body(req,[]); store.unshare(user.id); }
        return json(res,200,store.session(user));
      }
      throw new HttpError(404,'요청 경로를 찾을 수 없어요.');
    } catch(error) {
      if (res.destroyed) return;
      if (res.headersSent) return res.destroy();
      if (!(error instanceof HttpError)) console.error('Request failed',error.code || error.name);
      json(res,error.status||500,{error:error.status ? error.message : '요청 처리에 실패했어요.'});
    }
  });
  // Operator command and test fixtures use this in-process method. No HTTP route issues invites.
  server.issueInvite = () => origin + '/#invite=' + store.issueInvite();
  server.once('close',()=>store.close());
  return server;
}

if (process.argv[1] && import.meta.url===pathToFileURL(resolve(process.argv[1])).href) {
  process.umask(0o077);
  const port=Number(process.env.PORT||3000);
  const host=process.env.HOST||'127.0.0.1';
  const origin=process.env.PUBLIC_ORIGIN||('http://localhost:'+port);
  const prod=process.env.NODE_ENV==='production';
  if (prod && (!process.env.ATLAS_DB || process.env.ATLAS_DB===':memory:' || !origin.startsWith('https://'))) {
    throw Error('Production needs a persistent ATLAS_DB and HTTPS PUBLIC_ORIGIN.');
  }
  if (process.argv[2] === 'invite' && process.env.ATLAS_DB === ':memory:') {
    throw Error('Issuing an invite requires a persistent ATLAS_DB.');
  }
  const server=createAtlasServer({database:process.env.ATLAS_DB||join(homedir(),'.local/share/math-atlas/accounts.sqlite'),
    origin,registrationMode:process.env.ATLAS_REGISTRATION,trustedProxy:process.env.TRUST_PROXY_ADDRESS});
  if (process.argv[2] === 'invite') {
    try { console.log(server.issueInvite()); } finally { server.close(); }
  } else if (process.argv.length > 2) {
    server.close();
    throw Error('Usage: node server/index.mjs [invite]');
  } else {
    server.listen(port,host,()=>console.log('Math Atlas listening at '+host+':'+port+' for '+origin));
    for (const signal of ['SIGTERM','SIGINT']) process.once(signal,()=>server.close());
  }
}
