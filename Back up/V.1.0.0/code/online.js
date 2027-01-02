// 온라인 랭킹: 잡은 물고기의 크기를 서버에 올리고 전체 순위를 받아 옴. 서버 쪽은 supabase/setup.sql
import { RANKING } from '../online-config.js';

const ID_KEY = 'azure_horizon_rank_id', QUEUE_KEY = 'azure_horizon_rank_queue', GAP = 5000;

export function createOnline({ getNick }) {
  const url = (RANKING.url || '').trim().replace(/\/+$/, ''), key = (RANKING.key || '').trim();
  const enabled = /^https?:\/\//.test(url) && !!key && !key.startsWith('sb_secret_');
  if (key.startsWith('sb_secret_')) console.error('online-config.js에 비밀 키가 들어 있습니다. 바로 지우고 Supabase에서 그 키를 폐기하세요.');

  // 이 브라우저의 유저 번호. 세이브를 초기화해도 유지됨. 다른 유저에게는 보이지 않음
  const store = { get(k) { try { return localStorage.getItem(k); } catch (e) { return null; } }, set(k, v) { try { localStorage.setItem(k, v); } catch (e) {} } };
  function uuid() {
    if (crypto.randomUUID) return crypto.randomUUID();
    const b = crypto.getRandomValues(new Uint8Array(16)); b[6] = b[6] & 15 | 64; b[8] = b[8] & 63 | 128;
    return [...b].map((x, i) => ([4, 6, 8, 10].includes(i) ? '-' : '') + x.toString(16).padStart(2, '0')).join('');
  }
  let uid = store.get(ID_KEY); if (!/^[0-9a-f-]{36}$/.test(uid || '')) { uid = uuid(); store.set(ID_KEY, uid); }

  async function rpc(name, args) {
    if (!enabled) throw new Error('off');
    const ac = new AbortController(), timer = setTimeout(() => ac.abort(), 8000);
    try {
      const body = JSON.stringify(args);
      const r = await fetch(`${url}/rest/v1/rpc/${name}`, { method: 'POST', headers: { apikey: key, 'Content-Type': 'application/json' }, body, signal: ac.signal, keepalive: body.length < 60000 });
      if (!r.ok) throw Object.assign(new Error('http'), { status: r.status });
      return await r.json();
    } finally { clearTimeout(timer); }
  }

  // 연결이 끊겨 못 올린 기록은 어종마다 가장 큰 것만 모아 뒀다가 다시 올림
  let queue = []; try { queue = JSON.parse(store.get(QUEUE_KEY) || '[]').filter(q => q && q.fish && q.cm > 0); } catch (e) {}
  const saveQueue = () => store.set(QUEUE_KEY, JSON.stringify(queue.slice(-77)));
  function later(rec) { const old = queue.find(q => q.fish === rec.fish); if (!old) queue.push(rec); else if (old.cm < rec.cm) Object.assign(old, rec); saveQueue(); }
  let last = 0, flushing = false;
  const send = async rec => { last = Date.now(); return rpc('rank_submit', { p_uid: uid, p_nick: getNick(), p_fish: rec.fish, p_cm: rec.cm, p_rough: rec.rough || 0 }); };
  async function flush() {
    if (!enabled || flushing || !queue.length) return;
    flushing = true;
    while (queue.length) {
      const wait = last + GAP - Date.now(); if (wait > 0) { await new Promise(r => setTimeout(r, wait)); continue; }
      const rec = queue[0];
      try { const r = await send(rec); if (r.error === 'slow') continue; queue.shift(); saveQueue(); }
      catch (e) { if (e.status === 400 || e.status === 404) { queue.shift(); saveQueue(); } break; }
    }
    flushing = false;
  }

  const cache = new Map(), CACHE_MS = 60000;
  async function cached(k, load) {
    const c = cache.get(k); if (c && Date.now() - c.at < CACHE_MS) return c.v;
    const v = await load(); cache.set(k, { v, at: Date.now() }); return v;
  }
  // 서버 시계와 이 기기 시계의 차이(밀리초). 양식장이 자란 시간을 잴 때 씀 (setup.sql의 game_now)
  const api = {
    enabled, skew: 0, synced: false,
    async clock() { if (!enabled) return; const t0 = Date.now(), r = await rpc('game_now', {}); if (r > 1e12) { api.skew = Math.round(r - (t0 + Date.now()) / 2); api.synced = true; } },
    // 결과: { now 이번 크기의 순위, total 기록한 유저 수, me { place, cm }, top [{ place, nick, cm, me }] }
    async submit(rec) {
      if (!enabled) return null;
      cache.delete('top_' + rec.fish); cache.delete('champ');
      const wait = last + 4200 - Date.now(); if (wait > 0) await new Promise(r => setTimeout(r, wait));
      try { const r = await send(rec); if (r.error) { if (r.error === 'slow') later(rec); return r; } setTimeout(flush, GAP); return r; }
      catch (e) { later(rec); throw e; }
    },
    // 순위표에 함께 보일 칭호
    setTitle: id => enabled ? rpc('title_set', { p_uid: uid, p_title: id || '' }).then(r => { cache.clear(); return r; }) : Promise.resolve(),
    top: fish => cached('top_' + fish, () => rpc('rank_top', { p_uid: uid, p_fish: fish })),
    // 주간 낚시 대회
    cupInfo: () => rpc('cup_info', { p_uid: uid }),
    cupStart: title => rpc('cup_start', { p_uid: uid, p_nick: getNick(), p_title: title || '' }),
    cupFinish: (id, win) => rpc('cup_finish', { p_uid: uid, p_id: id, p_win: !!win }),
    // 쿠폰: ok는 테스터 쿠폰의 주의 사항에 동의했는지
    coupon: (code, ok) => rpc('coupon_redeem', { p_uid: uid, p_code: code, p_ok: !!ok }),
    // 우체통: 유저를 등록하고 선장 번호와 우편을 받아 옴. take: 우편 번호 목록을 받음
    hello: info => rpc('player_hello', { p_uid: uid, p_nick: getNick(), p_info: info }),
    mailTake: ids => rpc('mail_take', { p_uid: uid, p_ids: ids }),
    // 서버 저장
    saveInfo: () => rpc('save_info', { p_uid: uid }),
    saveGet: () => rpc('save_get', { p_uid: uid }),
    savePut: (rev, save, force) => rpc('save_put', { p_uid: uid, p_rev: rev, p_save: save, p_force: !!force }),
    // 이어하기 비밀번호. key는 비밀번호 원문이 아니라 선장 번호와 섞어 만든 값 (index.html의 passKey)
    passSet: key => rpc('pass_set', { p_uid: uid, p_key: key }),
    saveLogin: (no, key) => rpc('save_login', { p_no: no, p_key: key }),
    useId(id) { uid = id; store.set(ID_KEY, id); cache.clear(); },
    champions: () => cached('champ', () => rpc('rank_champions', { p_uid: uid })),
    flush
  };
  return api;
}
