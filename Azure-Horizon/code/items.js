// 선장, 낚싯대·릴·낚싯줄·배·악세서리 목록과 우편으로 보낼 수 있는 아이템. 게임(index.html)과 관리자 화면(admin.html)이 함께 씀
import { ACCESSORIES } from "./data.js";
import { BOSS_GEAR, SETS, SCALE, PEARL_FORGE } from "./quest.js";

// price: 진주 값(없으면 처음부터 함께함). perk 능력 설명, crit 치명타 확률, critDmg 치명타 데미지, calm 텐션이 오를 때의 배율, aim 조준 범위의 배율
export const CAPTAINS = [
  { id: 'char_sera', tall: 0.94, name: '세라', en: 'Sera', gender: '여성 선장', emoji: '👩‍✈️', color: '#3fb7b0', perk: '텐션이 오르는 속도 -5%', calm: 0.95, img: './img/char/char_sera.png', desc: '상인 조합을 떠나 바다로 나온 선장. 거친 물살 앞에서도 미소를 잃지 않습니다.' },
  { id: 'char_kai', tall: 0.99, name: '카이', en: 'Kai', gender: '남성 선장', emoji: '👨‍✈️', color: '#5f86c9', perk: '조준 범위 +5%', aim: 1.05, img: './img/char/char_kai.png', desc: '바다 생물을 연구하는 다정한 선장. 처음 보는 물고기 앞에서는 시간 가는 줄 모릅니다.' },
  { id: 'char_rose', tall: 0.945, name: '로제', en: 'Rose', gender: '여성 선장', emoji: '👩‍✈️', color: '#b9bcc4', price: 300, perk: '치명타 데미지 +40%p', critDmg: 0.4, img: './img/char/char_rose.png', desc: '큰 물고기만 노리는 승부사. 치명타 한 번의 피해가 커집니다.' },
  { id: 'char_ren', tall: 1, name: '렌', en: 'Ren', gender: '남성 선장', emoji: '👨‍✈️', color: '#d0566a', price: 300, perk: '치명타 확률 +10%p', crit: 0.1, img: './img/char/char_ren.png', desc: '빈틈을 놓치지 않는 냉정한 사냥꾼. 치명타가 더 자주 터집니다.' }
];

// forge: 강화 비용의 기준값 (없으면 price). 8~10번은 구매 가격만 올리고 강화 비용은 그대로 둠
export const SHOP_ITEMS = {
  rods: [
    { id: 'rod_1', name: '낡은 대나무대', price: 0, power: 4, color: '#a16207', img: './img/rod/rod_1.png' },
    { id: 'rod_2', name: '에메랄드 글래스로드', price: 240, power: 6, color: '#2f9e73', img: './img/rod/rod_2.png' },
    { id: 'rod_3', name: '산호초 카본대', price: 1300, power: 10.5, color: '#48a8c7', img: './img/rod/rod_3.png' },
    { id: 'rod_4', name: '백사장 지깅로드', price: 7500, power: 17, color: '#d4c39c', img: './img/rod/rod_4.png' },
    { id: 'rod_5', name: '코발트 원양대', price: 26000, power: 27, color: '#5b8fd9', img: './img/rod/rod_5.png' },
    { id: 'rod_6', name: '철갑 심해 트롤링대', price: 85000, power: 42, color: '#c9443a', img: './img/rod/rod_6.png' },
    { id: 'rod_7', name: '화산 흑요석 로드', price: 200000, power: 65, color: '#e07a3f', img: './img/rod/rod_7.png' },
    { id: 'rod_8', name: '고대 유물 청동대', price: 480000, forge: 320000, power: 100, color: '#8f7447', img: './img/rod/rod_8.png' },
    { id: 'rod_9', name: '성운 오로라 로드', price: 1250000, forge: 620000, power: 152.5, color: '#9c6ed1', img: './img/rod/rod_9.png' },
    { id: 'rod_10', name: '태초의 황금 신화대', price: 3000000, forge: 1400000, power: 230, color: '#e8cf9b', img: './img/rod/rod_10.png' }
  ],
  // pull: 감는 힘 (물고기의 버티는 힘보다 약하면 감아도 끌려옴)
  // aspd: 초당 공격 횟수 (장비력 = 공격력 x 공격속도. 둘을 반대로 같은 비율로 바꾸면 초당 피해는 그대로)
  reels: [
    { id: 'reel_1', name: '나무 실패 릴', price: 0, aspd: 6, pull: 10, color: '#8b6a43', img: './img/reel/reel_1.png' },
    { id: 'reel_2', name: '민트 스피닝 릴', price: 210, aspd: 6.6, pull: 17, color: '#3c9e82', img: './img/reel/reel_2.png' },
    { id: 'reel_3', name: '산호 경량 릴', price: 1150, aspd: 7.2, pull: 27, color: '#48a8c7', img: './img/reel/reel_3.png' },
    { id: 'reel_4', name: '백사장 드랙 릴', price: 6800, aspd: 7.8, pull: 40, color: '#c9b58b', img: './img/reel/reel_4.png' },
    { id: 'reel_5', name: '코발트 원양 릴', price: 23000, aspd: 8.4, pull: 59, color: '#5b8fd9', img: './img/reel/reel_5.png' },
    { id: 'reel_6', name: '철갑 파워 릴', price: 76000, aspd: 9, pull: 84, color: '#c9443a', img: './img/reel/reel_6.png' },
    { id: 'reel_7', name: '흑요석 기어 릴', price: 180000, aspd: 9.6, pull: 120, color: '#e07a3f', img: './img/reel/reel_7.png' },
    { id: 'reel_8', name: '청동 유물 릴', price: 430000, forge: 290000, aspd: 10.4, pull: 171, color: '#a88a54', img: './img/reel/reel_8.png' },
    { id: 'reel_9', name: '성운 마그네틱 릴', price: 1100000, forge: 560000, aspd: 11.2, pull: 242, color: '#9c6ed1', img: './img/reel/reel_9.png' },
    { id: 'reel_10', name: '황금 신화 릴', price: 2700000, forge: 1300000, aspd: 12, pull: 339, color: '#e8cf9b', img: './img/reel/reel_10.png' }
  ],
  // tension: 안정(초록) 구간에서 게이지가 움직이는 속도를 줄여 주는 비율(%), maxDist: 줄 길이(m)
  lines: [
    { id: 'line_1', name: '나일론 1호줄', price: 0, tension: 0, color: '#e9e4d2', maxDist: 75, img: './img/line/line_1.png' },
    { id: 'line_2', name: '모노필라멘트줄', price: 180, tension: 6, color: '#8fd3c0', maxDist: 95, img: './img/line/line_2.png' },
    { id: 'line_3', name: '플로로카본줄', price: 1000, tension: 12, color: '#9fd8ff', maxDist: 120, img: './img/line/line_3.png' },
    { id: 'line_4', name: '연안 합사줄', price: 6000, tension: 18, color: '#f0c98a', maxDist: 145, img: './img/line/line_4.png' },
    { id: 'line_5', name: '코발트 PE줄', price: 21000, tension: 24, color: '#5b8fd9', maxDist: 175, img: './img/line/line_5.png' },
    { id: 'line_6', name: '강철 와이어줄', price: 68000, tension: 30, color: '#aab4bd', maxDist: 215, img: './img/line/line_6.png' },
    { id: 'line_7', name: '내열 흑요석줄', price: 160000, tension: 36, color: '#ff8a4c', maxDist: 260, img: './img/line/line_7.png' },
    { id: 'line_8', name: '룬 각인 로프', price: 380000, forge: 260000, tension: 42, color: '#d2a24a', maxDist: 320, img: './img/line/line_8.png' },
    { id: 'line_9', name: '성운 섬유줄', price: 1000000, forge: 500000, tension: 48, color: '#b88cf0', maxDist: 390, img: './img/line/line_9.png' },
    { id: 'line_10', name: '신화의 황금줄', price: 2400000, forge: 1100000, tension: 54, color: '#ffd75e', maxDist: 490, img: './img/line/line_10.png' }
  ],
  boats: [
    { id: 'boat_1', name: '낡은 목조 조각배', price: 0, speed: 15, cargo: 8, tier: 1, img: './img/boat/boat_1.png' },
    { id: 'boat_2', name: '민트 강변 모터보트', price: 400, speed: 19, cargo: 12, tier: 2, img: './img/boat/boat_2.png' },
    { id: 'boat_3', name: '연안 목조 트롤선', price: 2200, speed: 24, cargo: 16, tier: 3, img: './img/boat/boat_3.png' },
    { id: 'boat_4', name: '산호초 스포츠 크루저', price: 10000, speed: 29, cargo: 22, tier: 4, img: './img/boat/boat_4.png' },
    { id: 'boat_5', name: '코발트 원양 트롤선', price: 40000, speed: 35, cargo: 30, tier: 5, img: './img/boat/boat_5.png' },
    { id: 'boat_6', name: '중장갑 심해 탐사선', price: 140000, speed: 42, cargo: 42, tier: 6, img: './img/boat/boat_6.png' },
    { id: 'boat_7', name: '고대 유물 탐사함', price: 380000, speed: 50, cargo: 56, tier: 7, img: './img/boat/boat_7.png' },
    { id: 'boat_8', name: '오로라 신화 함선', price: 1100000, speed: 60, cargo: 80, tier: 8, img: './img/boat/boat_8.png' }
  ],
  ...ACCESSORIES
};
for (const cat in BOSS_GEAR) SHOP_ITEMS[cat].push(...BOSS_GEAR[cat]); // 11~13번: 보스 재료로 만들고 승급하는 장비 (set: 계열)

// ---------- 우편 아이템 ----------
// 우편의 items는 [종류, 아이템, 강화 단계나 개수]의 목록. enh: 고를 수 있는 가장 높은 강화, n: 개수를 적는 것, one: 하나만 가질 수 있는 것
// 종류나 아이템을 늘리면 supabase/setup.sql의 mail_items도 함께 고칠 것
const pick = (L) => L.map(i => [i.id, i.name]);
export const GIFTS = {
  rods: { name: '낚싯대', list: pick(SHOP_ITEMS.rods), enh: 16 }, reels: { name: '릴', list: pick(SHOP_ITEMS.reels), enh: 16 }, lines: { name: '낚싯줄', list: pick(SHOP_ITEMS.lines), enh: 16 },
  boats: { name: '배', list: pick(SHOP_ITEMS.boats.slice(1)), one: true },
  earrings: { name: '귀걸이', list: pick(SHOP_ITEMS.earrings), enh: PEARL_FORGE.max }, necklaces: { name: '목걸이', list: pick(SHOP_ITEMS.necklaces), enh: PEARL_FORGE.max }, bracelets: { name: '팔찌', list: pick(SHOP_ITEMS.bracelets), enh: PEARL_FORGE.max },
  captains: { name: '선장', list: pick(CAPTAINS.filter(c => c.price)), one: true },
  amulet: { name: '수호 부적', list: [['amulet', '수호 부적']], n: 999 }, scale: { name: '보스 비늘', list: Object.entries(SCALE).map(([k, [n]]) => [k, n]), n: 999 },
  shard: { name: '계열 조각', list: Object.entries(SETS).map(([k, x]) => [k, `${x.name} 조각`]), n: 999 }, bead: { name: '물결 구슬', list: [['bead', '물결 구슬']], n: 9999 }
};
export const giftMax = (k, id) => GIFTS[k].enh === 16 && SHOP_ITEMS[k].find(i => i.id === id)?.set ? PEARL_FORGE.max : GIFTS[k].enh || GIFTS[k].n || 1;
export function giftName([k, id, n]) {
  const g = GIFTS[k], name = g?.list.find(x => x[0] === id)?.[1]; if (!name) return '';
  return g.n ? `${name} ${n.toLocaleString()}개` : g.one ? `${k === 'captains' ? '선장 ' : ''}${name}` : name + (n ? ` +${n}` : '');
}
