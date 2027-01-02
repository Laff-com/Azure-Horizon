// 레벨 보상 · 퀘스트 · 스토리 · 보스 장비의 내용과 숫자. 게임 규칙은 index.html에 있고, 여기는 글과 수치만 모아 둠

// 전체 진행 속도. 1이면 하루 25분 낚시로 약 30일(12~13시간)에 골드 장비(10단계)를, 약 23일에 이야기 1부를 마침. 모든 내용을 빨리 확인하고 싶으면 둘 다 올리면 됨 (예: 3으로 하면 약 10일)
// gold: 어획물·양식·퀘스트의 골드 배율, xp: 경험치 배율
// sell: 어획물·요리·양식 물고기의 판매가 배율 (선장의 골드 능력을 없애면서 모두에게 넣은 10%)
export const RATE = { gold: 1, xp: 1, sell: 1.1 };
// 다음 레벨까지 필요한 경험치 [레벨, 양]. 사이의 레벨은 부드럽게 이어짐 (해역이 열리는 레벨: 3, 5, 8, 12, 16, 20)
export const XP_NEED = [[1, 200], [2, 570], [3, 1100], [5, 4300], [8, 9900], [12, 19000], [16, 34000], [20, 66000], [25, 88000], [30, 110000], [40, 220000], [50, 400000]];
// 상점 장비를 살 수 있는 레벨 (1단계부터). gear: 낚싯대·릴·낚싯줄, boats: 배. 하루 25분을 할 때 보통 사게 되는 레벨보다 조금 낮게 잡아, 단계를 건너뛰어 사는 것만 막음
// 보스 장비와 악세서리에는 제한이 없고, 이미 산 장비는 레벨이 모자라도 그대로 쓸 수 있음
export const BUY_LV = { gear: [1, 1, 2, 4, 6, 9, 12, 15, 18, 22], boats: [1, 1, 3, 5, 8, 11, 14, 17] };
// 테스터 모드: 설정 창에서 테스터가 직접 켜고 끔. 켜면 골드, 경험치, 진주, 보스 재료, 양식장 성장이 모두 rate배 (하루에 낚시로 얻는 진주의 한도도 함께)
// 모두 같은 배율이라 서로의 비율은 원래와 같고 빨리 진행되기만 함. 이야기, 레벨업, 첫 보스처럼 한 번만 받는 보상과 대회 보상에는 적용하지 않음 (빨리 진행하는 만큼 저절로 빨리 받으므로)
// 켜면 퀘스트 창에서 이야기를 건너뛰거나 원하는 단계로 옮길 수도 있음 (보상은 받지 않음)
// 정식 출시 때 open을 false로 바꾸면 켜 둔 사람에게도 더는 적용되지 않음. supabase/setup.sql의 목록(game_cat)에 있는 "test"와 항상 같은 값으로 둘 것 (서버에 연결된 동안에는 둘 다 열려 있어야 적용되고, 배율은 서버의 값을 따름)
export const TEST = { open: true, rate: 8 };
// 예전 베타 테스터의 경험치 쿠폰. 끝났으므로 꺼 둠 (이미 받은 사람에게도 적용되지 않음)
export const BETA_XP = false;

// ---------- 레벨 보상 ----------
// 매 레벨: 갈 수 있는 가장 먼 해역의 평균 물고기 fish마리 값의 골드 + 선장 포인트 1개. every레벨마다(pearlTop까지) 진주
export const LEVEL = { fish: 8, every: 5, pearl: 10, pearlTop: 30 };
// 최대 레벨. 나중에 올리면 포인트와 경험치도 그만큼 이어짐
export const MAX_LEVEL = 50;
// 선장 포인트: 레벨마다 1개(1레벨부터). 항목마다 max단계, step은 한 단계의 상승량(%)
export const POINTS = {
  crit: { name: '치명타 확률', step: 1, max: 10, unit: '%p', desc: '치명타가 더 자주 터집니다' },
  critDmg: { name: '치명타 데미지', step: 3, max: 10, unit: '%p', desc: '치명타 한 번의 피해가 커집니다' },
  hand: { name: '손재주', step: 2, max: 10, unit: '%', desc: '강화 성공 확률이 그 비율만큼 올라갑니다' },
  luck: { name: '행운', step: 3, max: 10, unit: '%', desc: '크기 등급이 높은 대어가 더 잘 뭅니다' },
  trade: { name: '판매 가격', step: 1, max: 10, unit: '%', desc: '판매와 요리로 버는 골드가 늘어납니다' }
};

// ---------- 스토리 퀘스트의 목표 글 (이야기 자체는 story.js) ----------
export const GOAL_TEXT = {
  letter: () => '바다에 떠 있는 유리병 편지 건지기', total: n => `물고기 ${n}마리 낚기`, own: () => '상점에서 장비를 새로 구매하기', boss: (n, name) => `${name} 잡기`, kind: (n, name) => `${name}에서 ${n}종 발견하기`,
  forge: n => `장비 하나를 +${n}까지 강화하기`, rest: n => `식당을 ${n}단계로 확장하기`, rough: () => "'거친' 난이도에서 보스 잡기", rankS: n => `S등급 이상을 기록한 어종 ${n}종`, dex: n => `도감 ${n}종 채우기`
};

// ---------- 일일 · 주간 퀘스트 ----------
// ev: 세는 행동, n: 목표, top: 한 번에 달성한 최고값으로 봄, lv: 나오기 시작하는 레벨
export const RESET_HOUR = 5; // 새벽 5시에 바뀜
export const DAILY = [
  { id: 'd1', ev: 'catch', n: 10, t: '물고기 10마리 낚기' }, { id: 'd2', ev: 'combo', n: 30, top: 1, t: '한 번에 30콤보 달성하기' }, { id: 'd3', ev: 'rankA', n: 3, t: 'A등급 이상 3마리 낚기' },
  { id: 'd4', ev: 'counter', n: 5, t: '대쉬에 5번 반격하기' }, { id: 'd5', ev: 'perfect', n: 3, t: 'PERFECT 챔질 3번 하기' }, { id: 'd6', ev: 'spot', n: 5, t: '낚시 포인트에서 5마리 낚기' },
  { id: 'd7', ev: 'rare', n: 4, t: '희귀 등급 이상 4마리 낚기', lv: 3 }, { id: 'd8', ev: 'sushi', n: 1, t: '초밥 1개 만들기', lv: 2 }, { id: 'd9', ev: 'forge', n: 3, t: '장비 3번 강화하기', lv: 4 }, { id: 'd10', ev: 'guard', n: 3, t: '잠수를 3번 막아 내기', lv: 5 },
  { id: 'd11', ev: 'feed', n: 3, t: '가두리에 먹이 3번 주기', lv: 5 }
];
export const DAILY_REWARD = { fish: 6, bait: ['rare', 3], bait2: ['epic', 2], lv2: 12, pearl: 3 }; // fish: 하나당 골드(평균 물고기 몇 마리 값), 셋 다 하면 미끼와 진주
// 주간은 줄마다 하나씩 뽑음. p: 진주
export const WEEKLY = [
  [{ id: 'w1', ev: 'catch', n: 60, p: 5, t: '물고기 60마리 낚기' }, { id: 'w2', ev: 'sell', n: 50, p: 5, t: '어획물 50마리 판매하기' }],
  [{ id: 'w3', ev: 'rankS', n: 6, p: 5, t: 'S등급 이상 6마리 낚기' }, { id: 'w4', ev: 'hero', n: 10, p: 5, t: '영웅 등급 이상 10마리 낚기' }, { id: 'w5', ev: 'counter', n: 40, p: 5, t: '대쉬에 40번 반격하기' }],
  [{ id: 'w6', ev: 'boss', n: 3, p: 10, t: '보스 3마리 잡기' }, { id: 'w7', ev: 'roughBoss', n: 2, p: 10, rough: 1, t: "'거친' 이상에서 보스 2마리 잡기" }, { id: 'w8', ev: 'sig', n: 4, p: 10, t: '보스 기술 4번 막아 내기' }]
];
export const WEEKLY_REWARD = { fish: 25, bait: ['unique', 2], shard: 1, pearl: 10 }; // 셋 다 하면 유니크 미끼, 계열 조각, 진주 (한 주에 진주 30개)

// ---------- 낚시로 얻는 진주 ----------
// 하루(새벽 5시부터)에 받는 진주의 한도. day: 낚시(보스 포함), farm: 양식장, all: 무료로 얻는 진주 전부. 퀘스트·레벨·우편·첫 보스처럼 정해진 보상이 all을 넘으면 사라지지 않고 보관했다가 나중에 받음 (낚시와 양식장은 넘는 만큼 나오지 않음)
// p: 얻을 확률, n: [개수, 비중], sea: 해역 순서대로 확률 배율, rough: [잔잔, 거친, 폭풍]에서의 확률 배율, many: 한 번에 얻는 개수 배율. 갈 수 있는 해역 가운데 높은 쪽 top곳을 뺀 낮은 해역은 확률에 low를 곱함. 모두 곱해도 1을 넘지 않음
export const PEARL_CATCH = { day: 32, farm: 4, all: 40, grade: { '영웅': { p: 0.35, n: [[1, 0.8], [2, 0.2]] }, '전설': { p: 0.85, n: [[1, 0.25], [2, 0.55], [3, 0.2]] }, '보스': { p: 0.90, n: [[2, 0.3], [3, 0.5], [4, 0.2]] } }, sea: [0.35, 0.45, 0.55, 0.65, 0.8, 0.9, 1], rough: [1, 1.5, 2], many: [1, 1, 2], top: 3, low: 0.25 };

// ---------- 보스 장비 ----------
// 계열. two·three: 2부위·3부위 세트 효과 (aspd 공격속도, dmg 피해, crit 치명타 데미지, calm 노란 구간부터의 텐션 상승, aim 조준 범위, over 폭주에 필요한 콤보)
export const SETS = {
  storm: { name: '폭풍', color: '#6fb2ff', boss: 'tempest', style: '안정', two: { calm: 0.88 }, three: { calm: 0.75, aim: 1.2 }, text2: '노란 구간부터 텐션이 12% 천천히 오름', text3: '노란 구간부터 텐션이 25% 천천히 오르고 조준 범위 +20%' },
  abyss: { name: '심연', color: '#c46bff', boss: 'volcano', style: '한 방', two: { crit: 0.3 }, three: { crit: 0.3, aspd: 0.65, dmg: 1 / 0.65 }, text2: '치명타 데미지 +0.3배', text3: '공격속도가 35% 느려지는 대신 한 방이 그만큼 강해짐 (약 1.54배)' },
  light: { name: '등대', color: '#ffd98a', boss: 'aurora', style: '속도', two: { aspd: 1.1, dmg: 1.04 / 1.1 }, three: { aspd: 1.2, dmg: 1.05 / 1.2, over: 40 }, text2: '공격속도 +10%, 초당 피해 +4%', text3: '공격속도 +20%, 초당 피해 +5%, 폭주가 효과 콤보 40마다 발동' }
};
// 능력치는 계열마다 [공격력, 공격속도, 감는 힘, 텐션, 줄 길이]. 등대 > 심연 > 폭풍
const STAT = { storm: [370, 18, 580, 75, 750], abyss: [420, 17.7, 620, 70, 780], light: [410, 19.5, 680, 73, 850] };
const boss = (cat, names) => Object.keys(STAT).map((set, i) => { const [power, aspd, pull, tension, maxDist] = STAT[set];
  return { id: `${cat}_${11 + i}`, name: names[i], price: 0, set, color: SETS[set].color, img: `./img/${cat}/${cat}_${11 + i}.png`, ...{ rod: { power }, reel: { aspd, pull }, line: { tension, maxDist } }[cat] }; });
export const BOSS_GEAR = {
  rods: boss('rod', ['폭풍고래 로드', '심연이빨 로드', '등불비늘 로드']),
  reels: boss('reel', ['폭풍고래 릴', '심연이빨 릴', '등불비늘 릴']),
  lines: boss('line', ['폭풍고래 힘줄', '심연이빨 강선', '등불비늘 명주줄'])
};
// 제작과 승급. 비늘은 앞에서부터 maps곳의 해역마다 scale개, 계열 조각 shard개 (세 부위를 모두 등대까지 만들면 비늘 75개, 조각 108개). from: 같은 부위의 이 계열 장비를 승급해서 만듦
// 승급하면 강화와 실패 횟수가 UPGRADE_LOSS단계 낮아져(0이면 그대로) 새 장비로 옮겨 가고, 이전 장비는 +0으로 남음
export const CRAFT = {
  storm: { maps: 5, scale: 1, shard: 8, gold: 3000000, pearl: 40 },
  abyss: { maps: 6, scale: 1, shard: 12, gold: 5000000, pearl: 40, from: 'storm' },
  light: { maps: 7, scale: 2, shard: 16, gold: 8000000, pearl: 50, from: 'abyss' }
};
export const UPGRADE_LOSS = 0;

// ---------- 진주 강화 (보스 장비와 악세서리) ----------
// 최대 +9, 손상과 파괴 없음. odds: 성공 확률(%), tries: 그 단계에 도전하는 가장 많은 횟수 (마지막 도전은 반드시 성공. 실패 횟수는 성공해야 비워짐)
// cost: 1회에 드는 진주, gold: 1회에 드는 골드 (목표 단계를 곱함. 악세서리는 아이템의 급도 곱함), top: +9에서의 능력치 배율
export const PEARL_FORGE = { max: 9, odds: [100, 100, 90, 85, 75, 65, 55, 45, 35], tries: [1, 1, 2, 2, 3, 3, 4, 4, 4], boss: { cost: [6, 8, 10, 12, 16, 20, 25, 32, 40], gold: 50000, top: 2 }, acc: { cost: [1, 1, 2, 2, 3, 3, 4, 5, 6], gold: 2000, top: 1.7 } };
// 예전에 파손된 장비의 복구비(골드. 진주는 쓰지 않음). shop: 상점 장비 값의 %, min: 가장 적은 값, boss: 보스 장비, acc: 악세서리 (급을 곱함)
export const REPAIR = { shop: 30, min: 100, boss: 150000, acc: 10000 };
// 수호 부적: 쓰기로 고른 강화 한 번의 성공 확률을 add만큼 올림 (성공과 실패에 상관없이 하나 사라짐. 이미 100%면 쓰지 않음). gold: 값, week: 한 주에 살 수 있는 개수 (구슬 상점과 함께 셈)
export const AMULET = { gold: 100000, week: 3, add: 0.1 };
// 보스 전리품: [잔잔, 거친, 폭풍]. big: S등급 이상일 때 더 주는 개수
export const DROP = { scale: [0, 1, 3], shard: [0, 3, 5], big: { S: 1, SS: 1, SSS: 2 } };
export const PITY = 15; // 거친 이상 깊은 구역에서 이만큼 연속으로 보스가 안 나오면 다음은 보스
export const SCALE = { lake: ['황금 비늘', '#f2c14a'], river: ['에메랄드 비늘', '#3fc28a'], coral: ['산호 비늘', '#ff8f7a'], cobalt: ['코발트 비늘', '#5b8dff'], tempest: ['폭풍 비늘', '#9fb6c8'], volcano: ['용암 비늘', '#ff7a3c'], aurora: ['오로라 비늘', '#8ff0e0'] };

// ---------- 보스 고유 기술 ----------
// 체력이 at 비율 아래로 내려갈 때마다 한 번씩 씀 (장비력이 필요한 양의 easy배를 넘으면 atEasy)
// 막아 내면 stun초 기절하고 최대 체력의 reward만큼 피해. 못 막으면 기술마다 정한 fail: heal 보스가 회복하는 체력 비율, line 줄 내구도(%)
// intro: 기술을 알리는 동안 시간이 멈추는 길이(초) [첫 번째, 두 번째부터, 다음 단계], rough: [잔잔, 거친, 폭풍]에서의 제한 시간 배율
export const BOSS_RULE = { at: [0.70, 0.35], atEasy: [0.5], easy: 2.5, stun: 2.5, reward: 0.05, intro: [1.5, 0.9, 0.7], rough: [1, 0.93, 0.86] };
// kind: shield 조준을 맞추고 감기, rapid 누른 채 좌우로 흔들기, burrow 좁은 노란 구간 유지, leap 뛰는 순간 우클릭(Shift·E), chase 달리는 보스를 맞춰 우클릭(Shift·E), shake 상하좌우 화살표대로 휘두르기
// time: 제한 시간(초), need: 유지할 시간(초)이나 횟수, dmg: 그동안 받는 피해 배율, steps: 여러 기술을 차례로 [kind, need, time]. 어느 단계든 놓치면 거기서 끝
export const BOSS_SKILL = {
  lake: { name: '황금 비늘', kind: 'shield', time: 6, need: 3, dmg: 0.2, col: '#ffd95e', fail: { heal: 0.10 } },
  river: { name: '급류 돌진', kind: 'rapid', time: 6.5, need: 9, dmg: 0.6, col: '#4fe0a0', fail: { heal: 0.15 } },
  coral: { name: '바위굴', kind: 'burrow', time: 8, need: 2.5, dmg: 0.4, col: '#ffb08a', fail: { heal: 0.15 } },
  cobalt: { name: '삼단 도약', kind: 'leap', time: 11, need: 3, dmg: 0.6, col: '#5b8dff', fail: { heal: 0.15 } },
  tempest: { name: '번개 유영', kind: 'chase', time: 12, need: 5, dmg: 0.5, col: '#8fe0ff', fail: { line: 30 } },
  volcano: { name: '줄 물어뜯기', kind: 'shake', time: 6.5, need: 5, dmg: 0.6, col: '#ff5a44', fail: { line: 30 } },
  aurora: { name: '성역의 시험', steps: [['chase', 3, 8.5], ['leap', 3, 11], ['shake', 3, 4.8]], dmg: 0.5, col: '#b9f0ff', fail: { line: 30 } }
};
// chase: 달리는 빠르기·쉬는 시간(맞힐수록 빨라짐)·빗나갔을 때 줄 손상, leap: 뛰기까지의 시간(매번 다름)·판정 [일찍, 늦게]·뛰어 있는 시간·놓쳤을 때 줄 손상
// shield: 비늘을 깨는 동안 감을 때 오르는 텐션의 배율 (6초 안에 3초를 감을 수 있게), rapid: 저절로 오르는 텐션(초당)과 한 번 흔들 때 내려가는 양, burrow: 텐션이 출렁이는 세기·빠르기·노란 구간의 시작, shake: 초당 줄 손상
export const SIG_FEEL = { shield: { rise: 0.2 }, chase: { speed: [2.4, 3.0, 3.6], rest: [0.75, 0.55, 0.42], miss: 3 }, leap: { gap: [1.05, 1.45, 0.80], hit: [0.17, 0.26], air: 0.7, rest: 0.25, miss: 4 }, rapid: { rise: 20, drop: 11 }, shake: { line: 1.8 }, burrow: { sway: 27, speed: 3.9, gold: 74 } };

// ---------- 물고기 떼와 오늘의 해역 ----------
// stock: 한 포인트에서 이만큼 잡으면 떼가 옮겨 감 [최소, 최대], fresh: 새로 옮겨 온 떼에서 큰 개체가 잘 나오는 마릿수, luck: 그 보너스
export const SCHOOL = { stock: [5, 7], fresh: 3, luck: 0.4 };
// 매일 새벽 5시에 갈 수 있는 해역 가운데 높은 쪽 top곳에서 하나를 뽑음. gold: 시세 배율, boss: 보스가 나올 비중, bossRough: 거친·폭풍에서의 비중
export const TODAY = { top: 4, gold: 1.3, boss: 2, bossRough: 1.4 };

// ---------- 양식장 ----------
// 레벨 lv(산호초 해역이 열리는 때)부터. slots: 처음 칸 수, cost: 칸마다 여는 값(골드), meal: 먹이 한 번으로 자라는 시간, boost: 레어 미끼를 먹였을 때의 속도, sell: 자연산 대비 값
// hours: 가장 작은 개체가 가장 크게 자랄 때까지 먹이를 먹어야 하는 시간 (하루 두 번 먹이면 16시간씩 자람)
// bead·pearl: SSS까지 키워 놓아주면 받는 물결 구슬과 진주. sea: 그 물고기가 사는 해역에 따라 구슬에 곱하는 배율 (해역 순서대로)
export const FARM = {
  lv: 5, slots: 3, cost: [0, 0, 0, 45000, 130000, 350000, 800000, 1600000], meal: 8, boost: 1.5, sell: 0.8,
  hours: { '일반': 32, '고급': 32, '희귀': 64, '영웅': 112, '전설': 160 },
  bead: { '일반': 1, '고급': 1, '희귀': 3, '영웅': 6, '전설': 10 }, sea: [1, 1, 1.2, 1.2, 1.4, 1.4, 1.6], pearl: { '영웅': 1, '전설': 2 },
  // 구슬 상점. id는 한 주에 산 횟수를 적는 이름이므로 바꾸지 말 것. week: 한 주에 살 수 있는 횟수
  shop: [{ id: 'egg', egg: 1, bead: 30 }, { id: 'amulet', amulet: 1, bead: 15, week: 3 }, { id: 'rare', bait: 'rare', n: 5, bead: 3 }, { id: 'unique', bait: 'unique', n: 1, bead: 8 }, { id: 'boss', bait: 'boss', n: 1, bead: 20, week: 1 }]
};
export const beadOf = (grade, sea) => Math.round((FARM.bead[grade] || 0) * (FARM.sea[sea] || 1));

// ---------- 펫 ----------
// 구슬로 산 신비의 알에서 나옴. star: 가장 높은 별, sure: 가장 드문 펫이 이만큼 안 나오면 다음 알에서 반드시 나옴(그 알까지 세어서), back: 별이 다 찬 펫이 또 나왔을 때 돌려받는 구슬
// 싸움에서는 물속에서 달려들어 한 번 더 때림. first: 첫 공격까지(초), every: 그다음 공격까지(초)
export const PET = { star: 5, sure: 20, back: 10, first: 4, every: 10 };
// rate: 나올 확률(%). 아래는 별 1~5개일 때의 값. dmg: 지난번 공격 뒤로 준 피해의 몇 %를 더하는지, line: 공격할 때 낚싯줄 내구도를 얼마나 되돌리는지(%), luck: 빙결·침묵·기절 확률에 곱하는 배율, hold: 그 지속 시간에 곱하는 배율
// fish: 3D 모델이 들어오기 전까지 바다에서 쓰는 그림, pic: 얼굴 그림 (img/pet)
export const PETS = [
  { id: 'shark', name: '꼬마 상어', rate: 60, hit: '물어뜯기', dmg: [4, 5, 6, 7, 8], fish: '6_11', col: '#ffb46a' },
  { id: 'whale', name: '꼬마 고래', rate: 30, hit: '물기둥', dmg: [3, 3.5, 4, 4.5, 5], line: [2, 2.5, 3, 3.5, 4], fish: '5_11', col: '#8fd6ff' },
  { id: 'dragon', name: '꼬마 해룡', rate: 10, hit: '오로라 숨결', dmg: [3, 3.5, 4, 4.5, 5], luck: [1.3, 1.325, 1.35, 1.375, 1.4], hold: [1.10, 1.125, 1.15, 1.175, 1.20], fish: '7_11', col: '#a6f5dc' }
];
// 알 하나를 엶. miss: 가장 드문 펫이 안 나온 알의 수, roll: 0~1의 무작위 수
export function hatch(miss, roll) { const rare = PETS.at(-1); if (miss >= PET.sure - 1) return rare; let k = roll * 100; return PETS.find(p => (k -= p.rate) < 0) || rare; }

// ---------- 칭호 ----------
// 능력치는 없고 이름 위에 붙는 자랑거리. 명패 그림은 img/plate/plate_이름.webp, 명패마다의 글자색과 자리는 ui.css의 .p-이름
// 일반 칭호: 항목마다 다섯 등급. 기록이 쌓이면 다음 등급으로 바뀜. n: 등급마다 필요한 양 (대장간은 [강화 단계, 강화에 쓴 골드]를 모두 채워야 함)
export const TIERS = [['bronze', '브론즈'], ['silver', '실버'], ['gold', '골드'], ['emerald', '에메랄드'], ['aurora', '다이아']];
export const TITLE_LINES = [
  { id: 'catch', name: '낚시', how: '낚은 물고기', unit: '마리', n: [100, 500, 1500, 3000, 6000], t: ['초보 낚시꾼', '능숙한 낚시꾼', '베테랑 낚시꾼', '낚시 명인', '전설의 낚시꾼'] },
  { id: 'big', name: '대물', how: 'SSS 크기로 낚은 물고기', unit: '마리', n: [1, 10, 40, 120, 250], t: ['월척 도전자', '월척 낚시꾼', '대물 사냥꾼', '대물의 지배자', '거인을 낚은 자'] },
  { id: 'dex', name: '도감', how: '발견한 어종', unit: '종', n: [11, 33, 55, 70, 77], t: ['바다 새내기', '바다 관찰자', '바다 탐험가', '바다 박사', '바다의 백과사전'] },
  { id: 'boss', name: '보스', how: '낚은 보스', unit: '마리', n: [1, 10, 50, 150, 400], t: ['겁 없는 도전자', '보스 추적자', '보스 사냥꾼', '일곱 바다의 사냥꾼', '바다의 지배자'] },
  { id: 'smith', name: '대장간', how: '강화 단계와 강화에 쓴 골드', unit: 'G', n: [[3, 10000], [5, 100000], [10, 1000000], [13, 10000000], [16, 50000000]], t: ['견습 대장장이', '숙련 대장장이', '이름난 대장장이', '대장간의 명장', '신의 손'] },
  { id: 'cook', name: '식당', how: '완성한 요리', unit: '접시', n: [10, 100, 300, 700, 1500], t: ['견습 요리사', '항구 요리사', '바다의 셰프', '수석 셰프', '황실 요리사'] },
  { id: 'grow', name: '양식장', how: 'SSS까지 키운 물고기', unit: '마리', n: [1, 10, 30, 100, 200], t: ['새끼 물고기 돌보미', '양식장 일꾼', '양식장 주인', '양식의 명인', '바다를 키우는 자'] }
];
// 스페셜(대회·이벤트 보상)과 테스터 칭호는 서버가 우편으로 지급 (supabase/setup.sql). 새 칭호는 끝에 추가하고 명패 그림을 같은 이름으로 넣으면 됨
// id는 저장 데이터와 순위표, 서버의 지급 조건에 쓰이므로 바꾸지 말 것 (영어 소문자와 숫자 12자까지)
export const TITLES = [
  ...TITLE_LINES.flatMap(l => l.t.map((t, i) => ({ id: l.id + (i + 1), t, kind: 'base', line: l.id, tier: i, plate: TIERS[i][0] }))),
  { id: 'king', t: '이번 주의 낚시왕', kind: 'special', plate: 'crown', how: '주간 낚시 대회 1~3위. 다음 대회가 끝날 때까지 달 수 있습니다' },
  { id: 'alpha', t: '첫 물결의 동료', kind: 'tester', plate: 'alpha', how: '알파 테스트 참여' },
  { id: 'dawn', t: '새벽 부두의 선장', kind: 'tester', plate: 'dawn', how: '테스트가 시작된 뒤 가장 먼저 접속한 20명' },
  { id: 'route', t: '첫 뱃길을 연 자', kind: 'tester', plate: 'route', how: '일곱 해역을 가장 먼저 모두 연 5명' },
  { id: 'hold', t: '황금 어창의 주인', kind: 'tester', plate: 'hold', how: '테스트가 끝날 때 판매로 번 골드 1~3위' },
  { id: 'tireless', t: '쉬지 않는 낚싯대', kind: 'tester', plate: 'tireless', how: '테스트가 끝날 때 낚은 물고기 수 1~3위' },
  { id: 'lantern', t: '매일 켜진 등불', kind: 'tester', plate: 'lantern', how: '테스트 기간에 7일 접속' },
  { id: 'net', t: '그물을 고치는 자', kind: 'tester', plate: 'net', how: '오류를 찾아 알려 준 분께 드립니다' },
  { id: 'chart', t: '바다를 함께 그린 자', kind: 'tester', plate: 'chart', how: '의견이 게임에 반영된 분께 드립니다' }
];

// ---------- 주간 낚시 대회 ----------
// 모두 같은 장비로 하루 tries번 도전해 가장 큰 한 마리를 겨룸. 대상 어종, 물고기 크기, 순위는 서버가 정함 (supabase/setup.sql)
// lv: 참가할 수 있는 레벨, hp: 대회 물고기의 체력 배율, gear: 해역마다 빌려주는 장비 [단계, 강화], prize: [누구에게, 진주, 칭호] (바꿀 때는 supabase/setup.sql의 cup_prize도 함께)
export const CUP = {
  lv: 5, tries: 5, hp: 1.6, gear: { lake: [2, 0], river: [3, 4], coral: [5, 0], cobalt: [6, 4], tempest: [7, 6], volcano: [9, 0], aurora: [10, 0] },
  prize: [['1~3위', 20, 'king'], ['상위 10%', 15], ['상위 50%', 10], ['10번 이상 참여', 5]]
};
