// 선장의 의견함: 간편 설문, 버그 제보, 아이디어 제안, 상세 설문(Google Forms). 저장과 검사는 supabase/setup.sql (survey_send, report_send, survey_asked)
// 관리자 페이지도 아래 문항 이름표를 같이 씀

export const FEEDBACK = {
  form: 'https://docs.google.com/forms/d/e/1FAIpQLSdohwchfXrqi-97DakwtgKzm_ejtE9xQpZQbjc7PL1gcMxBUA/viewform?usp=publish-editor', // 비워 두면 '준비 중'
  keep: '알파 테스트 종료 후 3개월', // 개인정보 보관기간 안내
  nudge: 600 // 안내 팝업을 띄우는 누적 플레이 시간(초)
};

const NA = ['na', '아직 안 해 봤어요'];
export const SURVEY = [
  { id: 'q1', t: '게임이 전반적으로 재미있었나요?', star: ['매우 재미없음', '매우 재미있음'] },
  { id: 'q2', t: '낚시 조작은 이해하기 쉬웠나요?', star: ['매우 어려움', '매우 쉬움'], na: true },
  { id: 'q3', t: '낚시 전투의 난이도는 어땠나요?', opts: [[1, '매우 쉬움'], [2, '쉬움'], [3, '적당함'], [4, '어려움'], [5, '매우 어려움']], na: true },
  { id: 'q4', t: '가장 개선이 필요한 부분은 무엇인가요?', many: 2, opts: [['gfx', '그래픽'], ['ui', 'UI 및 가독성'], ['control', '조작감'], ['battle', '전투 방식'], ['story', '스토리'], ['growth', '성장 및 강화'], ['balance', '난이도 및 밸런스'], ['sound', '사운드'], ['perf', '최적화'], ['content', '콘텐츠 부족'], ['none', '특별히 없음'], ['etc', '기타']] },
  { id: 'q5', t: '앞으로도 플레이하고 싶으신가요?', star: ['전혀 없음', '매우 높음'] },
  { id: 'q6', t: '자유롭게 의견을 남겨주세요.', text: 1000 }
];
export const IDEA_AREAS = [['battle', '전투'], ['fish', '물고기·보스'], ['sea', '해역'], ['gear', '장비·강화'], ['captain', '선장·펫'], ['farm', '양식장'], ['story', '스토리'], ['ui', 'UI·편의 기능'], ['etc', '기타']];

const REPORTS = {
  bug: { title: '버그 제보', title_id: 'net', note: "확인된 오류를 제보해 주신 선장님께 '그물을 고치는 자' 칭호를 드립니다.", key: 'where', items: '적은 내용, 선장 번호' },
  idea: { title: '아이디어 제안', title_id: 'chart', note: "제안한 아이디어가 게임에 반영되면 '바다를 함께 그린 자' 칭호를 드립니다.", key: 'area', items: '적은 내용, 선장 번호' }
};
const PLAYED = 'azure_horizon_played';

// ctx: net, online, no() 선장 번호, owned(id), plate(id), toast(글, 색), ask(팝업), idle() 부두에서 아무것도 안 하는 중인지, atDock(), connect(), flush()
export function createFeedback(ctx) {
  const { net, online } = ctx, $ = (id) => document.getElementById(id);
  const modal = $('fb-modal'), box = $('fb-box'), body = $('fb-body');
  let view = '', answers = {}, drafts = { bug: {}, idea: {} }, sent = {}, busy = false;
  const done = () => !!net.fb?.done, esc = (t) => String(t ?? '').replace(/[&<>"']/g, c => `&#${c.charCodeAt(0)};`);
  const badge = () => $('fb-n').classList.toggle('hidden', !net.fb || net.fb.done || !!net.dev);
  const keepNote = (items) => `<p class="fbnote">수집 목적: 게임 개선 · 항목: ${items} · 보관기간: ${FEEDBACK.keep}</p>`;
  const plate = (id) => `<div class="fbplate">${ctx.plate(id)}</div>`;
  const voiceTag = () => ctx.owned('voice') ? '<span class="fbok">획득 완료</span>' : '';
  const detailBtn = (label) => FEEDBACK.form ? `<button class="btn gold" data-go="detail">${label}</button>` : '<button class="btn" disabled>준비 중</button>';

  // ---------- 화면 ----------
  const VIEWS = {
    menu: () => ['선장의 의견함', `<div class="fbmenu">
      <button class="card" data-go="survey"><b>플레이 후기</b><p>30~60초 간편 설문</p>${done() ? '<span class="fbok">참여 완료</span>' : ''}</button>
      <button class="card" data-go="bug"><b>버그 제보</b><p>오류를 알려 주세요</p>${plate('net')}</button>
      <button class="card" data-go="idea"><b>아이디어 제안</b><p>바라는 점을 들려주세요</p>${plate('chart')}</button>
      <button class="card" data-go="detail" ${FEEDBACK.form ? '' : 'disabled'}><b>상세 설문</b><p>${!FEEDBACK.form ? '준비 중' : ctx.owned('voice') ? '자세한 항해 후기' : "참여하면 '바다의 목소리' 칭호"}</p>${plate('voice')}${voiceTag()}</button>
    </div>`],
    survey: () => done() ? VIEWS.thanks() : ['선장의 의견함', `<p class="fbintro">선장님의 소중한 의견을 들려주세요. 더 나은 바다를 만드는 데 큰 도움이 됩니다.</p>
      <div class="fbq">${[['q1', 'q2', 'q3'], ['q4', 'q5', 'q6']].map(col => `<div>${col.map(question).join('')}</div>`).join('')}</div>
      <div class="fbfoot">${keepNote('답변, 선장 번호, 진행 기록(레벨·장비력·플레이 시간 등)')}<p id="fb-msg" role="status"></p><button class="btn gold" data-send="survey">의견 보내기</button></div>`],
    thanks: () => ['선장의 의견함', `<div class="fbmid"><p>소중한 의견 감사합니다! 선장님의 목소리가 더 나은 바다를 만듭니다.${ctx.owned('voice') ? '' : '<br>상세 설문에 참여하고 특별 칭호를 받아보세요.'}</p>
      ${plate('voice')}${voiceTag()}<div class="g2 ${ctx.owned('voice') ? 'one' : ''}"><button class="btn" data-close>확인</button>${ctx.owned('voice') ? '' : detailBtn('상세 설문 참여하기')}</div></div>`],
    detail: () => { const no = ctx.no(), own = ctx.owned('voice'); return ['상세 설문', `<div class="fbmid">${plate('voice')}${voiceTag()}
      <p>${own ? '이미 칭호를 받으셨습니다. 더 남기실 이야기가 있으면 설문에 적어 주세요.<br>선장 번호는 설문지 첫 번째 문항에 입력합니다.'
        : "상세 설문에 참여하시면 특별 칭호 '바다의 목소리'를 드립니다.<br>칭호 지급을 위해 아래 선장 번호를 복사하여 설문지 첫 번째 문항에 입력해 주세요.<br>설문 제출 확인 후 순차적으로 지급됩니다.<br><small>※ 선장 번호는 선택 입력이지만 미입력 시 칭호 지급이 어려울 수 있습니다.</small>"}</p>
      <div class="fbno">선장 번호 <b id="fb-cap">${no || '연결되면 생깁니다'}</b></div>
      <div class="g3"><button class="btn" data-copy ${no ? '' : 'disabled'}>선장 번호 복사</button>${FEEDBACK.form ? `<a class="btn gold" href="${esc(FEEDBACK.form)}" target="_blank" rel="noopener noreferrer">설문 참여하기</a>` : '<button class="btn" disabled>준비 중</button>'}<button class="btn" data-go="menu">취소</button></div></div>`]; },
    bug: () => report('bug'), idea: () => report('idea')
  };
  function question(id) {
    const q = SURVEY.find(x => x.id === id), n = SURVEY.indexOf(q) + 1;
    const opt = (v, t) => `<button type="button" class="btn opt" data-q="${id}" data-v="${v}">${t}</button>`;
    const head = `<b>Q${n}. ${q.t}${q.many ? ` <small>1~${q.many}개</small>` : q.text ? ' <small>선택</small>' : ''}</b>`;
    if (q.text) return `<div class="fbi" id="fbi-${id}">${head}<textarea id="fb-q6" maxlength="${q.text}" placeholder="가장 재미있었던 순간이나 불편했던 점, 추가되었으면 하는 콘텐츠를 자유롭게 적어주세요.">${esc(answers.q6)}</textarea><small class="fbcount">${(answers.q6 || '').length} / ${q.text}</small></div>`;
    const stars = q.star && `<span class="fblab">${q.star[0]}</span>${[1, 2, 3, 4, 5].map(v => `<button type="button" class="fbstar" data-q="${id}" data-v="${v}" aria-label="${v}점">★</button>`).join('')}<span class="fblab">${q.star[1]}</span>`;
    return `<div class="fbi" id="fbi-${id}">${head}<div class="fbrow">${stars || q.opts.map(([v, t]) => opt(v, t)).join('')}${q.na ? opt(...NA) : ''}</div></div>`;
  }
  function report(kind) {
    const R = REPORTS[kind], d = drafts[kind], field = (k, label, max, ph, small) => `<label><b>${label}</b>${small ? `<input data-f="${k}" maxlength="${max}" placeholder="${ph}" value="${esc(d[k])}">` : `<textarea data-f="${k}" maxlength="${max}" placeholder="${ph}">${esc(d[k])}</textarea>`}<small class="fbcount">${(d[k] || '').length} / ${max}</small></label>`;
    return [R.title, `<div class="fbhead"><p>${R.note}</p>${plate(R.title_id)}</div><div class="fbform">
      ${kind === 'bug' ? field('where', '발생 위치', 2000, '예: 부두 상점, 낚시 전투 중', true) + field('what', '오류 내용', 2000, '어떤 문제가 있었는지 적어 주세요') + field('how', '재현 방법 <small>선택</small>', 2000, '어떻게 하면 다시 생기는지 적어 주세요')
        : `<b>분야</b><div class="fbrow">${IDEA_AREAS.map(([v, t]) => `<button type="button" class="btn opt" data-area="${v}">${t}</button>`).join('')}</div>` + field('what', '제안 내용', 2000, '바라는 점이나 떠오른 생각을 적어 주세요')}
      </div><div class="fbfoot">${keepNote(R.items)}<p id="fb-msg" role="status"></p><button class="btn gold" data-send="${kind}">보내기</button></div>`];
  }
  function paint() {
    body.querySelectorAll('[data-q]').forEach(b => { const a = answers[b.dataset.q], v = b.dataset.v; b.classList.toggle(b.classList.contains('fbstar') ? 'on' : 'gold', Array.isArray(a) ? a.includes(v) : b.classList.contains('fbstar') ? a >= +v : String(a) === v); });
    body.querySelectorAll('[data-area]').forEach(b => b.classList.toggle('gold', drafts.idea.area === b.dataset.area));
    const s = body.querySelector('[data-send]'); if (s) s.disabled = busy;
  }
  function show(v) {
    view = v; const [title, html] = VIEWS[v]();
    $('fb-title').textContent = title; body.innerHTML = html; box.dataset.view = v === 'survey' && done() ? 'thanks' : v;
    $('btn-fb-back').classList.toggle('hidden', v === 'menu' || v === 'thanks'); box.scrollTop = 0; paint();
  }
  const open = (v = 'menu') => { modal.classList.remove('hidden'); show(v); };
  const close = () => modal.classList.add('hidden');
  const say = (t, ok) => { const m = $('fb-msg'); if (m) { m.textContent = t; m.className = ok ? 'ok' : 'no'; } };

  // ---------- 보내기 ----------
  const FAIL = { AUTH_REQUIRED: '로그인하지 못했습니다. 잠시 뒤 다시 보내 주세요', BAD_REQUEST: '보낼 수 없는 내용이 있습니다. 확인하고 다시 보내 주세요', TOO_FAST: '방금 보냈습니다. 30초 뒤에 다시 보내 주세요', LIMIT: '오늘은 더 보낼 수 없습니다. 내일 다시 보내 주세요', GONE: '삭제된 기록이라 보낼 수 없습니다' };
  async function deliver(fn) {
    if (busy) return null;
    if (net.dev) { say('개발자 모드에서는 보낼 수 없습니다'); return null; }
    busy = true; paint(); say('보내는 중...', true);
    try {
      if (net.mode !== 'live') await ctx.connect();
      if (net.mode !== 'live') { say('서버에 연결되지 않았습니다. 적은 내용은 그대로 두었으니 연결된 뒤 다시 보내 주세요'); return null; }
      await ctx.flush();
      let r = await fn(); if (r.error === 'HELLO_FIRST') { await ctx.connect(); r = await fn(); }
      return r;
    } catch (e) { say('전송하지 못했습니다. 적은 내용은 그대로입니다. 다시 눌러 주세요'); return null; }
    finally { busy = false; paint(); }
  }
  async function sendSurvey() {
    const miss = SURVEY.filter(q => !q.text && !(q.many ? answers[q.id]?.length : answers[q.id] !== undefined));
    body.querySelectorAll('.fbi').forEach(el => el.classList.toggle('miss', miss.some(q => el.id === `fbi-${q.id}`)));
    if (miss.length) { say(`${miss.map(q => 'Q' + (SURVEY.indexOf(q) + 1)).join(', ')} 문항에 답해 주세요`); body.querySelector('.miss').scrollIntoView({ block: 'nearest' }); return; }
    const a = { ...answers, q6: (answers.q6 || '').trim() };
    const r = await deliver(() => online.surveySend(a)); if (!r) return;
    if (r.error && r.error !== 'ALREADY') return say(FAIL[r.error] || '서버에서 처리하지 못했습니다. 잠시 뒤 다시 보내 주세요');
    if (net.fb) net.fb.done = true; answers = {}; badge(); if (!modal.classList.contains('hidden')) show('thanks');
  }
  async function sendReport(kind) {
    const R = REPORTS[kind], d = drafts[kind], data = { [R.key]: (d[R.key] || '').trim(), what: (d.what || '').trim(), ...(kind === 'bug' ? { how: (d.how || '').trim() } : {}) };
    if (!data[R.key] || !data.what) return say(kind === 'bug' ? '발생 위치와 오류 내용을 적어 주세요' : '분야를 고르고 제안 내용을 적어 주세요');
    // 같은 내용을 다시 보낼 때는 같은 번호 (답을 못 받았어도 서버에는 한 번만 남음)
    const text = JSON.stringify(data); if (sent[kind]?.text !== text) sent[kind] = { text, id: crypto.randomUUID ? crypto.randomUUID() : '10000000-1000-4000-8000-100000000000'.replace(/[018]/g, c => (c ^ Math.random() * 16 >> c / 4).toString(16)) };
    const r = await deliver(() => online.reportSend(sent[kind].id, kind, data)); if (!r) return;
    if (r.error) return say(FAIL[r.error] || '서버에서 처리하지 못했습니다. 잠시 뒤 다시 보내 주세요');
    drafts[kind] = {}; delete sent[kind]; if (view === kind) { show(kind); say('잘 받았습니다. 고맙습니다!', true); }
  }

  // ---------- 누르기와 적기 ----------
  function pick(q, v) {
    const Q = SURVEY.find(x => x.id === q);
    if (Q.many) {
      let a = answers[q] || [];
      if (a.includes(v)) a = a.filter(x => x !== v); else if (v === 'none') a = [v]; else { a = a.filter(x => x !== 'none'); if (a.length >= Q.many) return say(`${Q.many}개까지 고를 수 있습니다`); a = [...a, v]; }
      answers[q] = a;
    } else answers[q] = v === 'na' ? v : +v;
    $(`fbi-${q}`)?.classList.remove('miss'); say('', true); paint();
  }
  body.addEventListener('click', async (e) => {
    const t = e.target.closest('button, a'); if (!t || t.disabled) return; const d = t.dataset;
    if (d.go) return show(d.go);
    if ('close' in d) return close();
    if (d.q) return pick(d.q, d.v);
    if (d.area) { drafts.idea.area = d.area; return paint(); }
    if (d.send) return d.send === 'survey' ? sendSurvey() : sendReport(d.send);
    if ('copy' in d) {
      try { await navigator.clipboard.writeText(String(ctx.no())); ctx.toast('선장 번호가 복사되었습니다.'); }
      catch (_) { const el = $('fb-cap'); if (el) getSelection().selectAllChildren(el); ctx.toast('복사하지 못했습니다. 선택된 번호를 직접 복사해 주세요', 'crimson'); }
    }
  });
  body.addEventListener('input', (e) => {
    const t = e.target, k = t.dataset.f; if (t.id === 'fb-q6') answers.q6 = t.value; else if (k) drafts[view][k] = t.value; else return;
    t.parentElement.querySelector('.fbcount').textContent = `${t.value.length} / ${t.maxLength}`;
  });
  $('btn-fb').addEventListener('click', () => open());
  $('btn-fb-no').addEventListener('click', close);
  $('btn-fb-back').addEventListener('click', () => show('menu'));

  // ---------- 안내 팝업 ----------
  // 플레이 시간은 이 기기에서 따로 셈: 화면이 보이고 최근 2분 안에 누르거나 움직인 동안만. 서버의 접속 시간 집계와는 별개
  let played = 0, active = -1e9, back = false, calm = 0, owed = false;
  try { played = +localStorage.getItem(PLAYED) || 0; } catch (e) {}
  for (const ev of ['pointerdown', 'pointermove', 'keydown', 'touchstart', 'wheel']) window.addEventListener(ev, () => { active = performance.now(); }, { capture: true, passive: true });
  const invite = () => { owed = false; ctx.ask({ title: '선장의 의견함', text: '항해는 어떠셨나요? 30~60초면 충분합니다.<br>선장님의 의견이 더 나은 바다를 만듭니다.', ok: '의견 남기기', later: '나중에 참여하기', yes: () => open('survey') }); };
  setInterval(async () => {
    if (!document.hidden && performance.now() - active < 120000) { played++; if (played % 5 === 0 || played === FEEDBACK.nudge) try { localStorage.setItem(PLAYED, played); } catch (e) {} }
    badge();
    if (!ctx.atDock()) { back = false; calm = 0; return; }
    if (owed) { if (ctx.idle() && !done()) invite(); return; }
    if (!back || played < FEEDBACK.nudge || net.mode !== 'live' || !net.fb || net.fb.done || net.fb.asked) return;
    calm = ctx.idle() ? calm + 1 : 0; if (calm < 2) return; // 부두에 돌아온 뒤의 다른 창이 먼저 뜨도록 잠깐 기다림
    back = false; calm = 0;
    try { const r = await online.surveyAsked(); if (!r.ok) return; net.fb.asked = true; if (r.first) { if (ctx.idle()) invite(); else owed = true; } } catch (e) {}
  }, 1000);

  return { open, close, badge, dockBack() { back = true; } };
}
