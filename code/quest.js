// 레벨 보상 · 퀘스트 · 스토리 · 보스 장비의 내용과 숫자. 게임 규칙은 index.html에 있고, 여기는 글과 수치만 모아 둠

// 전체 진행 속도. 1이면 하루 25분 낚시로 약 10주에 골드 장비(10단계)를 완성. 모든 내용을 빨리 확인하고 싶으면 둘 다 올리면 됨 (예: 5로 하면 약 2주)
// gold: 어획물·양식·퀘스트의 골드 배율, xp: 경험치 배율
// sell: 어획물·요리·양식 물고기의 판매가 배율 (선장의 골드 능력을 없애면서 모두에게 넣은 10%)
export const RATE = { gold: 1, xp: 1, sell: 1.1 };
// 다음 레벨까지 필요한 경험치 [레벨, 양]. 사이의 레벨은 부드럽게 이어짐 (해역이 열리는 레벨: 3, 5, 8, 12, 16, 20)
export const XP_NEED = [[1, 260], [2, 1100], [3, 1900], [5, 5500], [8, 17000], [12, 47000], [16, 120000], [20, 195000], [30, 240000], [40, 450000], [50, 800000]];
// 상점 장비를 살 수 있는 레벨 (1단계부터). gear: 낚싯대·릴·낚싯줄, boats: 배. 하루 25분을 할 때 보통 사게 되는 레벨보다 조금 낮게 잡아, 단계를 건너뛰어 사는 것만 막음
// 보스 장비와 악세서리에는 제한이 없고, 이미 산 장비는 레벨이 모자라도 그대로 쓸 수 있음
export const BUY_LV = { gear: [1, 1, 2, 4, 6, 9, 12, 15, 18, 22], boats: [1, 1, 3, 5, 8, 11, 14, 17] };
// 테스터 모드: 설정 창에서 테스터가 직접 켜고 끔. 켜면 골드, 경험치, 진주, 보스 재료, 양식장 성장이 모두 rate배 (하루에 낚시로 얻는 진주의 한도도 함께)
// 모두 같은 배율이라 서로의 비율은 원래와 같고 빨리 진행되기만 함. 이야기, 레벨업, 첫 보스처럼 한 번만 받는 보상과 대회 보상에는 적용하지 않음 (빨리 진행하는 만큼 저절로 빨리 받으므로)
// 정식 출시 때 open을 false로 바꾸면 설정에서 사라지고, 켜 둔 사람에게도 더는 적용되지 않음. rate를 바꾸면 supabase/setup.sql의 환영 편지에 적힌 '8배'도 함께 바꿀 것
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

// ---------- 스토리: 꺼지지 않는 등대 ----------
export const STORY_NAME = '꺼지지 않는 등대';
// 일지. map: 배경 그림의 해역. 새 해역을 추가하면 STORY와 PAGES 끝에 이어 붙이면 됨
export const PAGES = {
  open: { map: 'lake', t: '등대의 열쇠', scene: '부두에 닿은 첫날 밤, 등대에는 아무도 없었습니다. 탁자 위에는 식은 찻잔과 열쇠 하나, 그리고 앞장만 남은 일지가 놓여 있었습니다.',
    text: '나는 이 바다의 등대지기 윤슬.\n이 글을 읽는 사람이 나의 다음이다.\n\n할 일은 하나뿐이다. 불을 끄지 마라.\n\n나머지 장은 바다가 가져갔다. 가장 큰 물고기들이 물고 있을 것이다.' },
  lake: { map: 'lake', t: '일지 첫째 장', text: '맑음. 호수는 오늘도 거울 같다.\n\n황금 잉어가 또 부두 밑에 와서 나를 올려다본다. 먹이를 달라는 눈이 아니다. 내가 아직 여기 있는지 확인하는 눈이다.\n\n등유를 채우고 잤다.\n불을 끄지 마라.' },
  river: { map: 'river', t: '일지 둘째 장', text: '협곡에 비.\n\n폭포 뒤에서 피라루쿠를 보았다. 물살을 거슬러 한자리만 맴돈다. 무언가의 문 앞을 서성이는 것처럼.\n\n어부들은 신기한 물고기라며 웃는다. 나는 웃지 않았다.\n불을 끄지 마라.' },
  coral: { map: 'coral', t: '일지 셋째 장', text: '산호초에서 손님을 만났다. 바다에서 올라온 사람, 네레이드라고 했다.\n\n"당신은 저것들이 무엇을 지키는지 아나요?"\n\n대답하지 못하자 초록 보석을 하나 쥐여 주고 돌아갔다. 등불이 조금 작아진 것 같다.\n불을 끄지 마라.' },
  cobalt: { map: 'cobalt', t: '일지 넷째 장', text: '돛새치가 잡혔다는 소식이 왔다. 그날부터 먼바다가 거칠어졌다.\n\n우연이라고 적었다가 지웠다. 벌써 네 번째다. 한 마리가 사라질 때마다 파도가 한 뼘씩 높아진다.\n\n밤에 노랫소리를 들었다.\n불을 끄지 마라.' },
  tempest: { map: 'tempest', t: '일지 다섯째 장', text: '노래는 세이렌의 것이다. 배를 홀리는 노래라고들 한다. 하지만 가사를 알아듣고 나니 잠을 잘 수가 없다.\n\n"돌아가. 깨우지 마."\n\n고래가 심장으로 박자를 맞추고 있었다. 노래가 아니라 자장가였다. 나는 여태 무엇을 재우고 있었던 걸까.\n불을 끄지 마라.' },
  volcano: { map: 'volcano', t: '일지 여섯째 장', text: '이제 안다. 저들은 괴물이 아니라 파수꾼이다. 일곱 마리가 일곱 자물쇠였다.\n\n파수꾼은 죽지 않는다. 며칠이면 제자리로 돌아온다. 다만 돌아올 때마다 바다가 더 사나워진다.\n\n자물쇠를 연 것은 낚싯대를 든 사람들이었다. 내가 먼저 열었고, 이 장을 찾은 당신이 그다음이다. 미안하다.\n불을 끄지 마라.' },
  aurora: { map: 'aurora', t: '일지 일곱째 장', text: '리바이어던은 잠들어 있지 않았다. 불빛을 보고 있었다. 등대는 배를 부르는 불이 아니라, 그를 붙잡아 두는 불이었다.\n\n그가 고개를 돌려 먼바다를 보았다. 그제야 나도 보았다. 수평선 너머, 하나, 둘, 셋... 꺼져 있는 등대들을.\n\n등대는 하나가 아니었다.' },
  chart: { map: 'aurora', t: '남겨진 해도', scene: '마지막 장 뒤에 접힌 해도가 끼워져 있습니다. 우리가 아는 일곱 바다 바깥에, 불 꺼진 등대가 여럿 그려져 있습니다.',
    text: '나는 다음 등대로 간다.\n이곳의 불은 이제 당신이 지켜라.\n\n다음 불이 켜지면, 그때 바다 너머에서 만나자.\n\n- 윤슬' }
};
// 스토리 퀘스트. goal: [종류, 개수, 해역], g: 골드, p: 진주, b: [미끼, 개수], page: 완료하면 펼쳐지는 일지
export const STORY = [
  { id: 's1', map: 'lake', t: '첫 손님', who: '항구 주인', say: '등대가 다시 켜졌다더니 자네였군. 우선 손부터 풀게. 이 호수 물고기들은 새 얼굴을 좋아한다네.', goal: ['total', 3], g: 60 },
  { id: 's2', map: 'lake', t: '손에 맞는 도구', who: '항구 주인', say: '그 낡은 대나무대로는 오래 못 버텨. 상점에서 뭐든 하나 새로 장만하게.', goal: ['own', 1], g: 120, b: ['rare', 5] },
  { id: 's3', map: 'lake', t: '황금빛 주인', who: '항구 주인', say: '부두 밑에 황금 잉어가 있어. 윤슬이 매일 밤 말을 걸던 녀석이지. 비늘 사이에 종이 같은 게 끼어 있던데.', goal: ['boss', 1, 'lake'], g: 600, p: 10, page: ['lake'] },
  { id: 's4', map: 'river', t: '협곡의 물길', who: '협곡 뱃사공', say: '등대지기는 비만 오면 이 협곡에 왔어요. 폭포 뒤를 한참 바라보다 갔죠. 이곳 물고기부터 익혀 보세요.', goal: ['kind', 4, 'river'], g: 900 },
  { id: 's5', map: 'river', t: '망치 소리', who: '대장장이', say: '윤슬도 처음엔 여기서 낚싯대를 두드렸지. 뭐든 +3까지 올려 와 봐. 그 다음부터 물건이 달라져.', goal: ['forge', 3], g: 1500, b: ['rare', 5] },
  { id: 's6', map: 'river', t: '폭포 뒤의 그림자', who: '협곡 뱃사공', say: '피라루쿠가 또 같은 자리를 돌아요. 무언가를 지키는 것처럼요.', goal: ['boss', 1, 'river'], g: 4000, p: 10, page: ['river'] },
  { id: 's7', map: 'coral', t: '햇살 연안', who: '항구 주인', say: '연안에서 이상한 손님을 봤다는 소문이 돌아. 발자국이 바다에서 시작해서 바다로 끝난다더군.', goal: ['kind', 5, 'coral'], g: 6000 },
  { id: 's8', map: 'coral', t: '따뜻한 식탁', who: '횟집 요리사', say: '윤슬은 늘 두 사람 몫을 시켰어요. 한 접시는 꼭 바닷가에 두고 갔죠. 식당을 조금 넓히면 저도 도울 수 있을 것 같아요.', goal: ['rest', 2], g: 10000, b: ['epic', 3] },
  { id: 's9', map: 'coral', t: '산호의 왕', who: '네레이드', say: '대왕바리를 찾고 있군요. 그를 이기면 종이는 돌려받겠지만, 잃는 것도 있을 거예요.', goal: ['boss', 1, 'coral'], g: 20000, p: 10, page: ['coral'] },
  { id: 's10', map: 'cobalt', t: '먼바다로', who: '원양 선장', say: '요즘 파도가 이상해. 바람도 없는데 높아져. 먼바다 물고기들도 안절부절못한다네.', goal: ['kind', 5, 'cobalt'], g: 25000 },
  { id: 's11', map: 'cobalt', t: '거칠어진 물결', who: '원양 선장', say: '한 번 잡힌 큰 놈들이 돌아왔어. 전보다 훨씬 사나워져서. 거친 바다로 나가 직접 확인해 보게.', goal: ['rough', 1], g: 35000, b: ['epic', 5] },
  { id: 's12', map: 'cobalt', t: '푸른 돛', who: '네레이드', say: '돛새치는 먼바다의 문지기예요. 문지기가 쓰러지면 문은 어떻게 될까요?', goal: ['boss', 1, 'cobalt'], g: 50000, p: 10, page: ['cobalt'] },
  { id: 's13', map: 'tempest', t: '폭풍 속으로', who: '원양 선장', say: '저 너머에서 노래가 들려. 선원들은 귀를 막는데, 이상하게 나는 자꾸 졸리단 말이야.', goal: ['kind', 5, 'tempest'], g: 60000 },
  { id: 's14', map: 'tempest', t: '노래를 듣는 법', who: '세이렌', say: '내 노래가 들리는구나. 그렇다면 증명해 봐. 큰 숨을 가진 것들을 만나고 오면 가사를 알려 줄게.', goal: ['rankS', 10], g: 80000, b: ['epic', 5] },
  { id: 's15', map: 'tempest', t: '심장의 박자', who: '세이렌', say: '고래의 심장이 느려지고 있어. 그 박자가 멈추면 자장가도 끝나.', goal: ['boss', 1, 'tempest'], g: 120000, p: 10, page: ['tempest'] },
  { id: 's16', map: 'volcano', t: '불의 해구', who: '대장장이', say: '여기 돌은 스스로 달아올라. 바다 밑에서 뭔가가 뒤척이는 것 같지 않나?', goal: ['kind', 5, 'volcano'], g: 130000 },
  { id: 's17', map: 'volcano', t: '버티는 쇠', who: '대장장이', say: '해구의 주인을 상대하려면 +7은 돼야 해. 윤슬의 마지막 낚싯대도 +7이었어.', goal: ['forge', 7], g: 180000, b: ['epic', 5] },
  { id: 's18', map: 'volcano', t: '가장 오래된 이빨', who: '세이렌', say: '이제 여섯 번째야. 아직도 저들이 괴물로 보여?', goal: ['boss', 1, 'volcano'], g: 250000, p: 10, page: ['volcano'] },
  { id: 's19', map: 'aurora', t: '거울 바다', who: '네레이드', say: '여기까지 왔네요. 이곳의 물은 등대 불빛을 그대로 비춰요. 그가 그 빛을 보고 있거든요.', goal: ['kind', 5, 'aurora'], g: 300000 },
  { id: 's20', map: 'aurora', t: '바다가 기억하는 이름', who: '세이렌', say: '바다에 사는 것들의 이름을 알아야 해. 그래야 다시 재울 때 하나씩 불러 줄 수 있으니까.', goal: ['dex', 60], g: 400000, b: ['unique', 3] },
  { id: 's21', map: 'aurora', t: '마지막 자물쇠', who: '네레이드', say: '리바이어던이에요. 이기더라도 불은 끄지 마세요. 그에게는 아직 그 빛이 필요해요.', goal: ['boss', 1, 'aurora'], g: 1000000, p: 10, page: ['aurora', 'chart'] }
];
export const STORY_END = '일곱 바다의 불은 지켜졌습니다. 다음 등대의 불빛이 보이면 이야기가 이어집니다.';
export const GOAL_TEXT = {
  total: n => `물고기 ${n}마리 낚기`, own: () => '상점에서 장비를 새로 구매하기', boss: (n, name) => `${name} 잡기`, kind: (n, name) => `${name}에서 ${n}종 발견하기`,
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
// day: 낚시로는 하루에 이만큼까지 (퀘스트·양식장·첫 보스 보상은 따로). p: 얻을 확률, n: [개수, 비중]. rough: [잔잔, 거친, 폭풍]에서의 확률 배율, many: 한 번에 얻는 개수 배율. 갈 수 있는 해역 가운데 높은 쪽 top곳을 뺀 낮은 해역은 확률에 low를 곱함
export const PEARL_CATCH = { day: 10, grade: { '영웅': { p: 0.10, n: [[1, 1]] }, '전설': { p: 0.60, n: [[1, 0.7], [2, 0.3]] }, '보스': { p: 0.50, n: [[1, 0.3], [2, 0.6], [3, 0.1]] } }, rough: [1, 1.5, 2], many: [1, 1, 2], top: 3, low: 0.5 };

// ---------- 보스 장비 ----------
// 계열. two·three: 2부위·3부위 세트 효과 (aspd 공격속도, dmg 피해, crit 치명타 데미지, calm 노란 구간부터의 텐션 상승, aim 조준 범위, over 폭주에 필요한 콤보)
export const SETS = {
  storm: { name: '폭풍', color: '#6fb2ff', boss: 'tempest', style: '안정', two: { calm: 0.88 }, three: { calm: 0.75, aim: 1.2 }, text2: '노란 구간부터 텐션이 12% 천천히 오름', text3: '노란 구간부터 텐션이 25% 천천히 오르고 조준 범위 +20%' },
  abyss: { name: '심연', color: '#c46bff', boss: 'volcano', style: '한 방', two: { crit: 0.3 }, three: { crit: 0.3, aspd: 0.65, dmg: 1.8 }, text2: '치명타 데미지 +0.3배', text3: '공격속도가 35% 느려지는 대신 피해 +80%' },
  light: { name: '등대', color: '#ffd98a', boss: 'aurora', style: '속도', two: { aspd: 1.1 }, three: { aspd: 1.2, over: 40 }, text2: '공격속도 +10%', text3: '공격속도 +20%, 폭주가 40콤보마다 발동' }
};
// 능력치는 계열마다 [공격력, 공격속도, 감는 힘, 텐션, 줄 길이]. 등대 > 심연 > 폭풍
const STAT = { storm: [390, 18, 580, 75, 750], abyss: [460, 17.7, 620, 70, 780], light: [440, 21, 680, 73, 850] };
const boss = (cat, names) => Object.keys(STAT).map((set, i) => { const [power, aspd, pull, tension, maxDist] = STAT[set];
  return { id: `${cat}_${11 + i}`, name: names[i], price: 0, set, color: SETS[set].color, img: `./img/${cat}/${cat}_${11 + i}.png`, ...{ rod: { power }, reel: { aspd, pull }, line: { tension, maxDist } }[cat] }; });
export const BOSS_GEAR = {
  rods: boss('rod', ['폭풍고래 로드', '심연이빨 로드', '등불비늘 로드']),
  reels: boss('reel', ['폭풍고래 릴', '심연이빨 릴', '등불비늘 릴']),
  lines: boss('line', ['폭풍고래 힘줄', '심연이빨 강선', '등불비늘 명주줄'])
};
// 제작과 승급. 비늘은 앞에서부터 maps곳의 해역마다 scale개, 계열 조각 shard개. from: 같은 부위의 이 계열 장비를 승급해서 만듦
// 승급하면 강화는 UPGRADE_LOSS단계 낮아져 새 장비로 옮겨 가고, 이전 장비는 +0으로 남음
export const CRAFT = {
  storm: { maps: 5, scale: 8, shard: 80, gold: 8000000, pearl: 100 },
  abyss: { maps: 6, scale: 12, shard: 130, gold: 18000000, pearl: 100, from: 'storm' },
  light: { maps: 7, scale: 18, shard: 160, gold: 40000000, pearl: 150, from: 'abyss' }
};
export const UPGRADE_LOSS = 1;

// ---------- 진주 강화 (보스 장비와 악세서리) ----------
// 최대 +9, 실패해도 단계가 그대로. odds: 성공 확률(%), cost: 1회에 드는 진주, top: +9에서의 능력치 배율
export const PEARL_FORGE = { max: 9, odds: [100, 90, 80, 70, 60, 50, 40, 30, 20], boss: { cost: [10, 10, 15, 15, 20, 25, 30, 40, 50], top: 2 }, acc: { cost: [1, 1, 2, 2, 3, 3, 4, 5, 6], top: 1.7 } };
export const PEARL_FIX = 5, AMULET_PRICE = 5;              // 진주 즉시 복구, 수호 부적(손상·파괴를 한 번 막음)
// 보스 전리품: [잔잔, 거친, 폭풍]. big: S등급 이상일 때 더 주는 개수
export const DROP = { scale: [0, 1, 3], shard: [0, 1, 5], big: { S: 1, SS: 1, SSS: 2 } };
export const PITY = 15; // 거친 이상 깊은 구역에서 이만큼 연속으로 보스가 안 나오면 다음은 보스
export const SCALE = { lake: ['황금 비늘', '#f2c14a'], river: ['에메랄드 비늘', '#3fc28a'], coral: ['산호 비늘', '#ff8f7a'], cobalt: ['코발트 비늘', '#5b8dff'], tempest: ['폭풍 비늘', '#9fb6c8'], volcano: ['용암 비늘', '#ff7a3c'], aurora: ['오로라 비늘', '#8ff0e0'] };

// ---------- 보스 고유 기술 ----------
// 체력이 at 비율 아래로 내려갈 때마다 한 번씩 씀 (장비력이 필요한 양의 easy배를 넘으면 atEasy)
// 막아 내면 stun초 기절하고 최대 체력의 reward만큼 피해. 못 막으면 fail: [줄 내구도(%), 멀어지는 거리(줄 길이 비율), 보스가 회복하는 체력 비율]
// intro: 기술을 알리는 동안 시간이 멈추는 길이(초) [첫 번째, 두 번째부터, 다음 단계], rough: [잔잔, 거친, 폭풍]에서의 제한 시간 배율
export const BOSS_RULE = { at: [0.70, 0.35], atEasy: [0.5], easy: 2.5, stun: 2.5, reward: 0.05, fail: [13, 0.09, 0.03], intro: [1.5, 0.9, 0.7], rough: [1, 0.93, 0.86] };
// kind: shield 조준 유지, rapid 화살표대로 휘두르기, burrow 노란 구간 유지, leap 뛰는 순간 떼기, chase 달리는 보스를 맞춰 우클릭, shake 좌우로 흔들기
// time: 제한 시간(초), need: 유지할 시간(초)이나 횟수, dmg: 그동안 받는 피해 배율, steps: 여러 기술을 차례로 [kind, need, time]
export const BOSS_SKILL = {
  lake: { name: '황금 비늘', kind: 'shield', time: 9, need: 2.0, dmg: 0.2, col: '#ffd95e' },
  river: { name: '급류 돌진', kind: 'rapid', time: 7, need: 4, dmg: 0.6, col: '#7fe3a8' },
  coral: { name: '바위굴', kind: 'burrow', time: 8, need: 2.5, dmg: 0.4, col: '#ffb08a' },
  cobalt: { name: '삼단 도약', kind: 'leap', time: 9.5, need: 3, dmg: 0.6, col: '#8fb8ff' },
  tempest: { name: '번개 유영', kind: 'chase', time: 7.5, need: 3, dmg: 0.5, col: '#8fe0ff' },
  volcano: { name: '줄 물어뜯기', kind: 'shake', time: 7.5, need: 6, dmg: 0.6, col: '#ff7a4a' },
  aurora: { name: '성역의 시험', steps: [['chase', 2, 6.5], ['leap', 2, 7], ['shake', 4, 6.5]], dmg: 0.5, col: '#b9f0ff' }
};
// 기술마다의 손맛. chase: 맞힐 때마다 speed(1초에 움직이는 거리)가 빨라지고, 멈춰 숨을 고르는 rest(초)가 짧아짐. miss 빗맞혔을 때 줄 내구도
// leap: 뛰어오른 뒤 late초가 지나도 감고 있으면 줄 내구도 line만큼 상함, shake: 1초마다 상하는 줄 내구도, burrow: 텐션이 출렁이는 세기
export const SIG_FEEL = { chase: { speed: [2.4, 3.0, 3.6], rest: [0.75, 0.55, 0.42], miss: 3 }, leap: { late: 0.45, line: 8 }, shake: { line: 1.8 }, burrow: { sway: 28 } };

// ---------- 물고기 떼와 오늘의 해역 ----------
// stock: 한 포인트에서 이만큼 잡으면 떼가 옮겨 감 [최소, 최대], fresh: 새로 옮겨 온 떼에서 큰 개체가 잘 나오는 마릿수, luck: 그 보너스
export const SCHOOL = { stock: [5, 7], fresh: 3, luck: 0.4 };
// 매일 새벽 5시에 갈 수 있는 해역 가운데 높은 쪽 top곳에서 하나를 뽑음. gold: 시세 배율, boss: 보스가 나올 비중, bossRough: 거친·폭풍에서의 비중
export const TODAY = { top: 4, gold: 1.3, boss: 2, bossRough: 1.4 };

// ---------- 양식장 ----------
// 레벨 lv(산호초 해역이 열리는 때)부터. slots: 처음 칸 수, cost: 칸마다 여는 값(골드), meal: 먹이 한 번으로 자라는 시간, boost: 레어 미끼를 먹였을 때의 속도, sell: 자연산 대비 값
// hours: 가장 작은 개체가 가장 크게 자랄 때까지 먹이를 먹어야 하는 시간 (하루 두 번 먹이면 16시간씩 자람)
// bead·pearl: SSS까지 키워 놓아주면 받는 물결 구슬과 진주
export const FARM = {
  lv: 5, slots: 3, cost: [0, 0, 0, 60000, 200000, 600000, 1500000, 3000000], meal: 8, boost: 1.5, sell: 0.8,
  hours: { '일반': 32, '고급': 32, '희귀': 64, '영웅': 112, '전설': 160, '보스': 224 },
  bead: { '일반': 1, '고급': 1, '희귀': 3, '영웅': 6, '전설': 10 }, pearl: { '영웅': 1, '전설': 2 },
  // 물결 구슬로 바꾸는 것. week: 한 주에 바꿀 수 있는 횟수. fry: 같은 보스를 need번 잡으면 치어를 받을 수 있음
  shop: [{ bait: 'rare', n: 5, bead: 3 }, { bait: 'unique', n: 1, bead: 8 }, { bait: 'boss', n: 1, bead: 20, week: 1 }], fry: { bead: 30, need: 5 },
  pet: ['rare', 1] // 데리고 다니는 펫이 하루에 한 번 물어 오는 미끼
};

// ---------- 칭호 ----------
// 능력치는 없고 이름 위에 붙는 자랑거리. 명패 그림은 img/plate/plate_이름.webp, 명패마다의 글자색과 자리는 ui.css의 .p-이름
// 일반 칭호: 항목마다 다섯 등급. 기록이 쌓이면 다음 등급으로 바뀜. n: 등급마다 필요한 양 (대장간은 [강화 단계, 강화에 쓴 골드]를 모두 채워야 함)
export const TIERS = [['bronze', '브론즈'], ['silver', '실버'], ['gold', '골드'], ['emerald', '에메랄드'], ['aurora', '무지개']];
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
// lv: 참가할 수 있는 레벨, hp: 대회 물고기의 체력 배율, gear: 해역마다 빌려주는 장비 [단계, 강화], prize: [누구에게, 진주, 칭호] (바꿀 때는 contest.sql의 cup_prize도 함께)
export const CUP = {
  lv: 5, tries: 10, hp: 1.6, gear: { lake: [2, 0], river: [3, 4], coral: [5, 0], cobalt: [6, 4], tempest: [7, 6], volcano: [9, 0], aurora: [10, 0] },
  prize: [['1~3위', 20, 'king'], ['상위 10%', 15], ['상위 50%', 10], ['20번 이상 참여', 5]]
};
