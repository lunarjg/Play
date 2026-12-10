import { DatabaseSync } from 'node:sqlite';
import { createHash, randomBytes, scrypt, timingSafeEqual } from 'node:crypto';
import { promisify } from 'node:util';

const derive = promisify(scrypt);
const DAY = 86400000;
export const SESSION_DAYS = 30;
const dummySalt = randomBytes(16);
const dummyKey = randomBytes(32);
const hash = value => createHash('sha256').update(value).digest('hex');

export class HttpError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

export function username(value) {
  if (typeof value !== 'string' || !/^[a-zA-Z0-9_]{3,32}$/.test(value)) {
    throw new HttpError(400, '아이디는 영문, 숫자, 밑줄 3~32자로 입력하세요.');
  }
  return value.toLowerCase();
}

export function openStore(filename, registrationMode = 'public') {
  const db = new DatabaseSync(filename);
  db.exec(`
    PRAGMA journal_mode=WAL;
    PRAGMA busy_timeout=5000;
    PRAGMA foreign_keys=ON;
    CREATE TABLE IF NOT EXISTS users (
      id INTEGER PRIMARY KEY, username TEXT UNIQUE NOT NULL, salt BLOB NOT NULL, password_hash BLOB NOT NULL
    ) STRICT;
    CREATE TABLE IF NOT EXISTS signup_invites (
      digest TEXT PRIMARY KEY, expires INTEGER NOT NULL
    ) STRICT;
    CREATE TABLE IF NOT EXISTS sessions (
      digest TEXT PRIMARY KEY, user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE, expires INTEGER NOT NULL
    ) STRICT;
    CREATE INDEX IF NOT EXISTS sessions_expiry ON sessions(expires);
    CREATE TABLE IF NOT EXISTS profiles (
      user_id INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
      nick TEXT NOT NULL, title TEXT NOT NULL, level INTEGER NOT NULL, total_xp INTEGER NOT NULL
    ) STRICT;
    CREATE TABLE IF NOT EXISTS ties (
      a INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE, b INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      sender INTEGER NOT NULL REFERENCES users(id), accepted INTEGER NOT NULL DEFAULT 0 CHECK (accepted IN (0,1)),
      PRIMARY KEY(a,b), CHECK (a<b AND sender IN(a,b))
    ) STRICT;
    CREATE INDEX IF NOT EXISTS ties_by_b ON ties(b);
    CREATE TABLE IF NOT EXISTS limits (
      key TEXT PRIMARY KEY, expires INTEGER NOT NULL, used INTEGER NOT NULL
    ) STRICT;
    CREATE INDEX IF NOT EXISTS limits_expiry ON limits(expires);
  `);
  const sql = new Map();
  function stmt(statement) {
    if (!sql.has(statement)) sql.set(statement, db.prepare(statement));
    return sql.get(statement);
  }
  function tidy() {
    const now = Date.now();
    stmt('DELETE FROM signup_invites WHERE expires<=?').run(now);
    stmt('DELETE FROM limits WHERE expires<=?').run(now);
    stmt('DELETE FROM sessions WHERE expires<=?').run(now);
  }
  tidy();
  const maintenance = setInterval(tidy, 15 * 60000);
  maintenance.unref();

  function limit(key, max, period) {
    const now = Date.now();
    const used = stmt(`INSERT INTO limits VALUES (?, ?, 1) ON CONFLICT(key) DO UPDATE SET
      used=CASE WHEN expires<=? THEN 1 ELSE used+1 END,
      expires=CASE WHEN expires<=? THEN excluded.expires ELSE expires END
      RETURNING used`).get(hash(key), now + period, now, now).used;
    if (used > max) throw new HttpError(429, '요청이 많아요. 잠시 후 다시 시도하세요.');
  }
  let checking = 0;
  async function passwordKey(value, salt) {
    if (checking >= 4) throw new HttpError(503, '로그인이 혼잡해요. 잠시 후 다시 시도하세요.');
    checking++;
    try {
      return await derive(value, salt, 32, { N: 32768, r: 8, p: 3, maxmem: 64 * 1024 * 1024 });
    } finally { checking--; }
  }
  function transaction(fn) {
    db.exec('BEGIN IMMEDIATE');
    try { const result = fn(); db.exec('COMMIT'); return result; }
    catch (error) { db.exec('ROLLBACK'); throw error; }
  }
  function issueSession(userId) {
    const token = randomBytes(32).toString('hex');
    stmt('INSERT INTO sessions VALUES (?, ?, ?)').run(hash(token), userId, Date.now() + SESSION_DAYS * DAY);
    return token;
  }
  function getUser(token) {
    if (!token || !/^[0-9a-f]{64}$/.test(token)) return null;
    return stmt(`SELECT users.id, users.username FROM sessions JOIN users ON users.id=sessions.user_id
      WHERE sessions.digest=? AND expires>?`).get(hash(token), Date.now()) || null;
  }
  function logout(token) {
    if (token) stmt('DELETE FROM sessions WHERE digest=?').run(hash(token));
  }
  function issueInvite() {
    const token = randomBytes(32).toString('hex');
    stmt('INSERT INTO signup_invites(digest,expires) VALUES (?,?)').run(hash(token), Date.now() + 7 * DAY);
    return token;
  }
  async function authenticate(action, name, password, ip, previous, invite) {
    limit('auth-ip:' + ip, 60, 15 * 60000);
    name = username(name);
    if (typeof password !== 'string' || [...password].length < 10 || [...password].length > 128) {
      throw new HttpError(400, '비밀번호는 10~128자로 입력하세요.');
    }
    if (action === 'signup') {
      limit('signup-ip:' + ip, 10, 60 * 60000);
      const invalid = () => new HttpError(403, '사용할 수 없는 초대 링크예요. 운영자에게 새 링크를 요청해 주세요.');
      let digest;
      if (registrationMode !== 'public' || invite !== undefined) {
        if (typeof invite !== 'string' || !/^[0-9a-f]{64}$/.test(invite)) throw invalid();
        digest = hash(invite);
        if (!stmt('SELECT 1 FROM signup_invites WHERE digest=? AND expires>?').get(digest, Date.now())) throw invalid();
      }
      const salt = randomBytes(16), key = await passwordKey(password, salt);
      return transaction(() => {
        if (digest) {
          const consumed = stmt('DELETE FROM signup_invites WHERE digest=? AND expires>?').run(digest, Date.now());
          if (!consumed.changes) throw invalid();
        }
        const row = stmt('INSERT INTO users(username,salt,password_hash) VALUES(?,?,?) ON CONFLICT(username) DO NOTHING RETURNING id')
          .get(name, salt, key);
        if (!row) throw new HttpError(409, '이미 사용 중인 아이디예요.');
        logout(previous);
        return issueSession(row.id);
      });
    }
    limit('login-name:' + name, 40, 15 * 60000);
    const row = stmt('SELECT id,salt,password_hash FROM users WHERE username=?').get(name);
    const supplied = await passwordKey(password, row?.salt || dummySalt);
    if (!timingSafeEqual(supplied, row?.password_hash || dummyKey) || !row) {
      throw new HttpError(401, '아이디 또는 비밀번호를 확인하세요.');
    }
    return transaction(() => { logout(previous); return issueSession(row.id); });
  }
  function profile(id) {
    return stmt('SELECT nick,title,level,total_xp AS totalXP FROM profiles WHERE user_id=?').get(id) || null;
  }
  function session(user) {
    return { user: user ? { username: user.username } : null, profile: user ? profile(user.id) : null };
  }
  function saveProfile(id, data) {
    const { nick, title, level, totalXP } = data;
    const valid = (s,min,max) => typeof s === 'string' && [...s.trim()].length >= min &&
      [...s].length <= max && !/[\u0000-\u001f\u007f]/u.test(s);
    if (!valid(nick,1,20) || !valid(title,0,80) || !Number.isInteger(level) || level<1 || level>1000000 ||
        !Number.isInteger(totalXP) || totalXP<0 || totalXP>1e9) {
      throw new HttpError(400, '공유할 프로필 값을 확인하세요.');
    }
    stmt(`INSERT INTO profiles VALUES (?,?,?,?,?) ON CONFLICT(user_id) DO UPDATE SET
      nick=excluded.nick,title=excluded.title,level=excluded.level,total_xp=excluded.total_xp`)
      .run(id,nick.trim(),title.trim(),level,totalXP);
  }
  function unshare(id) { stmt('DELETE FROM profiles WHERE user_id=?').run(id); }
  function friends(id) {
    const out = { friends: [], incoming: [], outgoing: [] };
    for (const row of stmt(`SELECT u.username, t.accepted, t.sender, p.nick,p.title,p.level,p.total_xp AS totalXP
      FROM ties t JOIN users u ON u.id=CASE WHEN t.a=? THEN t.b ELSE t.a END
      LEFT JOIN profiles p ON t.accepted=1 AND p.user_id=u.id
      WHERE t.a=? OR t.b=? ORDER BY u.username`).all(id,id,id)) {
      const {username,nick,title,level,totalXP} = row;
      if (row.accepted) out.friends.push({ username, profile: nick===null ? null : {nick,title,level,totalXP} });
      else out[row.sender===id?'outgoing':'incoming'].push({username});
    }
    return out;
  }
  function changeTie(id, targetName, action) {
    const name = username(targetName);
    if (action === 'request') limit('friend-request:' + id, 40, 60 * 60000);
    return transaction(() => {
      const other = stmt('SELECT id FROM users WHERE username=?').get(name);
      if (!other) throw new HttpError(404, '해당 아이디를 찾을 수 없어요.');
      if (id === other.id) throw new HttpError(400, '다른 사용자의 아이디를 입력하세요.');
      const a = Math.min(id,other.id), b = Math.max(id,other.id);
      const tie = stmt('SELECT accepted,sender FROM ties WHERE a=? AND b=?').get(a,b);
      switch (action) {
        case 'request':
          if (tie?.accepted || (tie && tie.sender!==id)) throw new HttpError(409, '친구 목록과 받은 요청을 확인하세요.');
          if (!tie) stmt('INSERT INTO ties(a,b,sender) VALUES(?,?,?)').run(a,b,id);
          break;
        case 'accept':
        case 'reject':
          if (!tie || tie.accepted || tie.sender===id) throw new HttpError(409, '받은 요청이 없어요.');
          if (action==='accept') stmt('UPDATE ties SET accepted=1 WHERE a=? AND b=?').run(a,b);
          else stmt('DELETE FROM ties WHERE a=? AND b=?').run(a,b);
          break;
        case 'cancel':
          if (!tie || tie.accepted || tie.sender!==id) throw new HttpError(409, '보낸 요청이 없어요.');
          stmt('DELETE FROM ties WHERE a=? AND b=?').run(a,b);
          break;
        case 'remove':
          if (!tie?.accepted) throw new HttpError(409, '친구 상태를 확인하세요.');
          stmt('DELETE FROM ties WHERE a=? AND b=?').run(a,b);
          break;
        default: throw new Error('Unknown friendship action');
      }
      return friends(id);
    });
  }
  return { issueInvite, authenticate, getUser, logout, session, saveProfile, unshare, friends, changeTie,
    close() { clearInterval(maintenance); db.close(); } };
}
