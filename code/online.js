// 서버와 주고받기: 익명 로그인, 요청 보내기(act)와 다시 보내기, 서버 시각, 순위와 대회. 서버 쪽은 supabase/setup.sql
// 재화와 진행은 서버가 정함. 여기서는 '무엇을 하겠다'만 보내고, 답으로 온 기록을 onState로 넘김. 저장 데이터를 통째로 올리는 길은 없음
import { RANKING } from '../online-config.js';

// AUTH: 로그인 표, ID: v3 이전의 비밀 번호 (예전 기록의 주인이라는 증거), OP: 답을 못 받은 요청 하나, RANK: 아직 순위에 못 올린 포획 번호
const AUTH_KEY = 'azure_horizon_auth', ID_KEY = 'azure_horizon_rank_id', OP_KEY = 'azure_horizon_op', RANK_KEY = 'azure_horizon_rank_wait', VER = 'v3.0';
const NO_KEEP = ['battle_start', 'cup_start']; // 답을 못 받았으면 다시 보내지 않는 요청 (다음 전투를 시작할 때 서버가 정리)
const ASK_AGAIN = /^(forge|inherit|craft|repair|pearl_unlock|sell|point|point_reset|debt_pay|pearl_take|bistro_up|farm_open|egg_open|story_jump|\w+_buy)$/; // 다른 기기에서 기록이 바뀌었으면 저절로 다시 하지 않고 한 번 더 누르게 할 것
const sleep = (ms) => new Promise(r => setTimeout(r, ms));

export function createOnline({ onState = () => {} } = {}) {
  const url = (RANKING.url || '').trim().replace(/\/+$/, ''), key = (RANKING.key || '').trim();
  const enabled = /^https?:\/\//.test(url) && !!key && !key.startsWith('sb_secret_');
  if (key.startsWith('sb_secret_')) console.error('online-config.js에 비밀 키가 들어 있습니다. 바로 지우고 Supabase에서 그 키를 폐기하세요.');

  const store = { get(k) { try { return localStorage.getItem(k); } catch (e) { return null; } }, set(k, v) { try { localStorage.setItem(k, v); } catch (e) {} }, del(k) { try { localStorage.removeItem(k); } catch (e) {} }, json(k) { try { return JSON.parse(localStorage.getItem(k)); } catch (e) { return null; } } };
  function uuid() {
    if (crypto.randomUUID) return crypto.randomUUID();
    const b = crypto.getRandomValues(new Uint8Array(16)); b[6] = b[6] & 15 | 64; b[8] = b[8] & 63 | 128;
    return [...b].map((x, i) => ([4, 6, 8, 10].includes(i) ? '-' : '') + x.toString(16).padStart(2, '0')).join('');
  }
  async function post(path, body, login, ms = 8000) {
    const ac = new AbortController(), timer = setTimeout(() => ac.abort(), ms), text = JSON.stringify(body);
    try {
      const r = await fetch(url + path, { method: 'POST', headers: { apikey: key, 'Content-Type': 'application/json', ...(login ? { Authorization: `Bearer ${login}` } : {}) }, body: text, signal: ac.signal, keepalive: text.length < 60000 });
      return { ok: r.ok, status: r.status, data: await r.json().catch(() => null) };
    } finally { clearTimeout(timer); }
  }
  const httpError = (r, auth) => Object.assign(new Error('http'), { status: r.status, auth: !!auth });

  // ---------- 로그인 ----------
  // 처음이면 저절로 익명 로그인. 표는 한 시간쯤 쓰고 새로 받으며, 여러 탭이 한꺼번에 새로 받지 않게 잠금
  const ticket = () => { const s = store.json(AUTH_KEY); return s?.a && s.r ? s : null; }, fine = (s, bad) => s && s.a !== bad && s.e - Date.now() > 60000;
  const lock = (fn) => globalThis.navigator?.locks?.request ? navigator.locks.request('azure-horizon-auth', fn) : fn();
  async function login(bad) { // bad: 서버가 방금 거절한 표
    const s = ticket(); if (fine(s, bad)) return s.a;
    return lock(async () => {
      const s = ticket(); if (fine(s, bad)) return s.a; let r = null;
      if (s) { r = await post('/auth/v1/token?grant_type=refresh_token', { refresh_token: s.r }); if (!r.ok && ![400, 401, 403].includes(r.status)) throw httpError(r, true); } // 서버가 잠깐 아픈 것이면 표를 버리지 않음
      if (!r?.ok) r = await post('/auth/v1/signup', { data: {} });
      if (!r.ok || !r.data?.access_token) throw httpError(r, true);
      store.set(AUTH_KEY, JSON.stringify({ a: r.data.access_token, r: r.data.refresh_token, e: Date.now() + (r.data.expires_in || 3600) * 1000 })); return r.data.access_token;
    });
  }
  // 관리자 페이지에서 연 창에만 남아 있는 로그인 정보. 진짜 관리자인지는 서버의 admin_home이 판단함
  const adminKey = () => { try { return JSON.parse(sessionStorage.getItem('azure_admin'))?.a || ''; } catch (e) { return ''; } };
  async function rpc(name, args, as) {
    if (!enabled) throw new Error('off');
    for (let bad = ''; ;) {
      const t = as ?? await login(bad), t0 = performance.now(), r = await post(`/rest/v1/rpc/${name}`, args, t);
      if (r.ok) { if (r.data?.now > 1e12) tell(r.data.now, t0); return r.data; }
      if (as !== undefined || bad || ![401, 403].includes(r.status)) throw httpError(r); bad = t;
    }
  }

  // ---------- 서버 시각 ----------
  // 기기의 시계를 바꿔도 흔들리지 않게 '서버 시각 + 그 뒤로 흐른 시간'으로 셈
  let clk = null;
  function tell(now, t0) { const t = performance.now(), rtt = t - t0; if (!clk || rtt <= clk.rtt + 40 || t - clk.at > 30000) clk = { off: now + rtt / 2 - t, rtt, at: t }; }

  // ---------- 요청 ----------
  // 한 번에 하나씩 차례로. 요청마다 번호(op)가 있어 같은 것이 두 번 처리되지 않음. 답을 못 받으면 적어 두었다가 다시 연결되면 결과를 확인
  let tail = Promise.resolve(); const line = (fn) => { const p = tail.then(fn); tail = p.catch(() => {}); return p; };
  let nick = '';
  async function greet(name = '', fresh = false) {
    const old = store.get(ID_KEY), r = await rpc('player_hello', { p_nick: name, p_ver: VER, p_rev: api.rev, p_old: /^[0-9a-f-]{36}$/.test(old || '') ? old : null, p_new: fresh });
    if (!r.error) { api.rev = r.rev; onState(r.state, true); } return r;
  }
  async function send(job, old) {
    const keep = !NO_KEEP.includes(job.action), put = () => { if (keep) store.set(OP_KEY, JSON.stringify(job)); }, done = (r) => { if (keep) store.del(OP_KEY); return r; }, t0 = performance.now(); put();
    for (let n = 0, lost = 0, slow = 0, fix = 0; ; n++) {
      let r;
      try { r = await rpc('act', { p_op: job.op, p_rev: job.rev, p_action: job.action, p_args: job.args }); }
      catch (e) {
        if (e.status >= 400 && e.status < 500 && ![408, 425, 429].includes(e.status)) { if (!e.auth) done(); throw e; } // 서버가 받아들이지 않은 요청
        if (++lost > 3 || performance.now() - t0 > 14000) throw e; await sleep(350 * 3 ** (lost - 1)); continue; // 처리되었는지 모르므로 같은 번호로 다시
      }
      if (r.rev) api.rev = r.rev; if (r.state) onState(r.state, true); else if (r.patch) onState(r.patch, false);
      if (r.ok) return done(r);
      if (n < 9) {
        if (r.error === 'REVISION_CONFLICT') { if (old) return done({ error: 'DROPPED' }); if (ASK_AGAIN.test(job.action)) return done({ error: 'CHANGED' }); job.rev = r.rev; put(); continue; }
        if (r.error === 'TOO_FAST' && r.more !== 'sea' && ++slow < 6) { await sleep(900); continue; }
        if (r.error === 'BATTLE_ACTIVE' && r.more && !old && ++fix < 3) { await send({ op: uuid(), rev: api.rev, action: 'battle_finish', args: { id: r.more, outcome: 'abandoned' } }); job.rev = api.rev; put(); continue; } // 창을 닫아 끝내지 못한 전투
        if (['HELLO_FIRST', 'AUTH_REQUIRED'].includes(r.error) && ++fix < 2) { const h = await greet(nick); if (h.error) return done(h); job.rev = api.rev; put(); continue; }
      }
      return done(r);
    }
  }

  const cache = new Map(), CACHE_MS = 60000;
  async function cached(k, load) {
    const c = cache.get(k); if (c && Date.now() - c.at < CACHE_MS) return c.v;
    const v = await load(); cache.set(k, { v, at: Date.now() }); return v;
  }
  const waiting = () => (store.json(RANK_KEY) || []).filter(x => typeof x === 'string'), rankLater = (id, on) => { const L = waiting().filter(x => x !== id); if (on) L.push(id); L.length ? store.set(RANK_KEY, JSON.stringify(L.slice(-50))) : store.del(RANK_KEY); };
  const api = {
    enabled, rev: 0,
    get synced() { return !!clk; }, now: () => clk ? Math.round(clk.off + performance.now()) : Date.now(),
    clock: () => { const t0 = performance.now(); return enabled ? rpc('game_now', {}, '').then(now => { if (now > 1e12) tell(now, t0); }) : Promise.resolve(); },
    clockAge: () => clk ? performance.now() - clk.at : Infinity,
    // 접속: 이름은 처음이거나 바꿀 때만 보냄. fresh: 지워진 기록 대신 새로 시작
    hello: (name, fresh) => line(() => { nick = name || nick; return greet(name, fresh); }),
    // 결과: { ok, r 결과 } 또는 { error, more }. 연결이 안 되면 예외
    act: (action, args = {}) => line(() => send({ op: uuid(), rev: api.rev, action, args })),
    pending: () => store.json(OP_KEY)?.op ? store.json(OP_KEY) : null,
    // 답을 못 받은 요청의 결과 확인. 처리되었으면 그때의 결과를, 아니면 그사이 기록이 바뀌지 않았을 때만 처리
    recover: () => line(async () => { const job = api.pending(); return job ? { action: job.action, args: job.args, ...await send(job, true) } : null; }),
    put: (set) => line(() => rpc('save_put', { p_set: set })),
    // 순위: 서버가 인정한 포획의 번호만 올림. 결과: { now 이번 크기의 순위, total 기록한 유저 수, me { place, cm }, top [{ place, nick, cm, me }] }
    async submit(id) { cache.clear(); rankLater(id, true); const r = await rpc('rank_submit', { p_catch: id }); rankLater(id, false); return r; },
    async flush() { for (const id of waiting()) { try { await rpc('rank_submit', { p_catch: id }); rankLater(id, false); } catch (e) { break; } } },
    top: (fish) => cached('top_' + fish, () => rpc('rank_top', { p_fish: fish })), champions: () => cached('champ', () => rpc('rank_champions', {})), forget: () => cache.clear(),
    cupInfo: () => rpc('cup_info', {}),
    // 선장의 의견함 (code/feedback.js). 앞서 보낸 행동이 끝난 뒤에 보내 기록이 맞게 남음
    surveySend: (answers) => line(() => rpc('survey_send', { p_answers: answers })),
    reportSend: (id, kind, body) => line(() => rpc('report_send', { p_id: id, p_kind: kind, p_body: body })),
    surveyAsked: () => line(() => rpc('survey_asked', {})),
    adminKey, admin: () => rpc('admin_home', {}, adminKey()).then(r => !!r && !r.error, () => false),
    // 이어하기 비밀번호. key는 비밀번호 원문이 아니라 선장 번호와 섞어 만든 값 (index.html의 passKey)
    passSet: (key) => rpc('pass_set', { p_key: key }),
    saveLogin: (no, key, ok) => line(async () => { const r = await rpc('save_login', { p_no: no, p_key: key, p_ok: !!ok }); if (r.ok) { store.del(ID_KEY); store.del(OP_KEY); store.del(RANK_KEY); api.rev = 0; cache.clear(); } return r; }),
    // 이 기기에서 나가기
    async leave() { const s = ticket(); [AUTH_KEY, ID_KEY, OP_KEY, RANK_KEY, 'azure_horizon_rank_queue'].forEach(store.del); if (s) await post('/auth/v1/logout?scope=local', {}, s.a, 3000).catch(() => {}); }
  };
  return api;
}
