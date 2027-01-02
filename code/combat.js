// 전투 계산 가운데 화면과 상관없는 것: 콤보로 켜지는 효과, 상태 이상, 서버에 보내는 집계
// 게임(index.html)과 시험이 같은 코드를 씀. 서버의 확인은 supabase/setup.sql의 g_judge

// ---------- 콤보로 켜지는 효과 ----------
// 공격속도가 빨라도 효과가 그만큼 자주 켜지지 않게, 초당 H_REF번까지만 콤보 1로 침. 그보다 빠르면 한 번 때릴 때 H_REF/공격속도씩 참
// 대신 번개와 확정 치명타의 피해는 그만큼(공격속도/H_REF배) 커지므로 초당 피해에서 차지하는 몫은 그대로
export const H_REF = 12, credit = (H) => Math.min(1, H_REF / H), heavy = (H) => Math.max(1, H / H_REF);
export const DOUBLE = 0.15;                                            // 연타: 기본 공격마다 이 확률로 치명타 없는 한 번을 더함 (콤보와 다른 효과를 켜지 않음)
export const BOLT = { every: 10, dmg: 5, gap: 0.75 };                  // 보스 낚싯대 +8 번개: every콤보마다 공격력의 dmg배, 적어도 gap초 간격
export const OVER = { combo: 50, time: 4, rest: 6, aspd: 1.5, pull: 1.3 }; // 릴 +15 폭주: combo콤보마다 time초 동안 공격속도·감는 힘 증가, 끝난 뒤 rest초 동안은 다시 켜지지 않음

// crit·bolt·over: 다음 발동까지 찬 콤보, ready: 다음 공격이 확정 치명타, gap: 번개 간격, od·odRest: 폭주와 그 뒤의 휴식, rest: 상태 이상이 다시 걸리기까지
export const newProc = () => ({ crit: 0, bolt: 0, over: 0, ready: false, gap: 0, od: 0, odRest: 0, rest: 0 });
export function procTick(p, dt) {
  p.gap = Math.max(0, p.gap - dt); p.rest = Math.max(0, p.rest - dt);
  if (p.od > 0) { p.od -= dt; if (p.od <= 0) { p.odRest = OVER.rest + p.od; p.od = 0; } } else p.odRest = Math.max(0, p.odRest - dt);
}
// 콤보가 끊기면 쌓던 것도 처음부터 (켜져 있는 폭주와 쉬는 시간은 그대로)
export function procReset(p) { p.crit = p.bolt = p.over = 0; p.ready = false; }
const full = (p, k, n) => { if (p[k] < n - 1e-9) return false; p[k] = Math.max(0, p[k] - n); return true; }; // 넘친 만큼은 남겨 둠
// 콤보로 치는 공격 한 번. step: 확정 치명타까지의 콤보, bolt: 번개가 있는지, over: 폭주까지의 콤보 (없으면 0). 이번에 켜진 것을 돌려줌
// 번개가 쉬는 동안이나 폭주가 켜져 있거나 쉬는 동안에 찬 콤보는 그냥 지나감 (미뤄 두지 않음)
export function procHit(p, H, { step, bolt, over }) {
  const q = credit(H), on = { bolt: false, over: false };
  p.crit += q; if (full(p, 'crit', step)) p.ready = true;
  if (bolt) { p.bolt += q; if (full(p, 'bolt', BOLT.every) && p.gap <= 0) { p.gap = BOLT.gap; on.bolt = true; } }
  if (over) { p.over += q; if (full(p, 'over', over) && p.od <= 0 && p.odRest <= 0) { p.od = OVER.time; on.over = true; } }
  return on;
}
// 모아 둔 확정 치명타를 씀
export function takeCrit(p) { const on = p.ready; p.ready = false; return on; }

// ---------- 상태 이상 ----------
// 셋이 함께 추첨하고 함께 쉼: 걸려 있는 동안과 끝난 뒤 STATUS_REST초 동안은 아무것도 새로 걸리지 않음
export const STATUS = { freeze: { name: '빙결', time: 2.5, slow: 0.4, col: '#7fdcff' }, silence: { name: '침묵', time: 4, col: '#d3a2ff' }, stun: { name: '기절', time: 2, col: '#ffe066' } };
export const STATUS_REST = 3.5, BOSS_RESIST = 0.6, BOSS_HOLD = 1.2; // 보스에게 걸리는 시간 배율, 펫이 늘려 주어도 보스에게는 여기까지
const KINDS = Object.keys(STATUS), chanceOf = (fx, k) => fx[k] || 0;
// 초당 확률을 먼저 정하고(최대 18%, 해룡이 있으면 25.2%) 공격 횟수로 나눔. 초당 12번보다 느린 릴은 그만큼 덜 걸림
export const statusSec = (fx, luck = 1) => { const none = KINDS.reduce((a, k) => a * (1 - chanceOf(fx, k)), 1); return none >= 1 ? 0 : Math.min(0.252, Math.min(0.18, 1 - none ** H_REF) * luck); };
export const statusHit = (fx, luck, H) => 1 - (1 - statusSec(fx, luck)) ** (1 / Math.max(H_REF, H));
export const statusTime = (kind, boss, hold = 1) => STATUS[kind].time * (boss ? BOSS_RESIST * Math.min(BOSS_HOLD, hold) : hold);
// 조준이 맞은 기본 공격 한 번. 걸렸으면 종류, 아니면 ''. fx: { freeze, silence, stun } 강화로 열린 확률
export function rollStatus(p, fx, { luck = 1, H, boss, hold = 1 }, rnd = Math.random) {
  if (p.rest > 0 || rnd() >= statusHit(fx, luck, H)) return '';
  let r = rnd() * KINDS.reduce((a, k) => a + chanceOf(fx, k), 0), kind = '';
  for (const k of KINDS) if (chanceOf(fx, k)) { kind = k; if ((r -= chanceOf(fx, k)) < 0) break; }
  if (kind) p.rest = statusTime(kind, boss, hold) + STATUS_REST; return kind;
}
// 보스 기술을 막아 생긴 기절(sec초)과 그 뒤에도 똑같이 쉼
export const statusBlock = (p, sec) => { p.rest = Math.max(p.rest, sec + STATUS_REST); };

// ---------- 싸움의 기록 ----------
// by: 어디서 나온 피해인지. 회복은 따로 빼지 않음. ex: 일일 퀘스트에만 쓰는 횟수
const SOURCES = ['basic', 'repeat', 'bolt', 'forced_extra', 'auto', 'pet', 'sig', 'hook', 'dash_counter', 'dive_counter'];
export const newLog = () => ({ t: 0, dmg: 0, n: 0, crit: 0, combo: 0, top: 0, bolt: 0, over: 0, pet: 0, status: 0, sigOk: 0, sigFail: 0, guard: 0, by: Object.fromEntries(SOURCES.map(k => [k, 0])) });
// 서버가 확인하는 13가지. hp: 남은 체력, line: 줄 내구도
export function summaryOf(log, hp, line) {
  const r3 = (v) => Math.round(v * 1000) / 1000, by = Object.fromEntries(SOURCES.map(k => [k, r3(log.by[k])]));
  return { elapsed_ms: Math.ceil(log.t * 1000), total_damage: r3(SOURCES.reduce((a, k) => a + by[k], 0)), damage_by_source: by, basic_hits: log.n, crit_hits: log.crit, bolt_count: log.bolt, over_count: log.over, pet_hits: log.pet, status_count: log.status, sig_success_count: log.sigOk, sig_fail_count: log.sigFail,
    final_hp: r3(hp), final_line: r3(Math.max(0, Math.min(100, line))) };
}
