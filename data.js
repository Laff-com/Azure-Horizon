export const ENABLE_SPECIAL_GIMMICKS = false;
// id|이름|영문|해금Lv|권장힘|너비|길이|물색|파고|점색|설명
export const MAPS = `lake|비취빛 고요 호수|Jade Mirror Lake|1|14|140|220|26b59a|0.14|#34d399|아침 햇살이 비치는 맑은 비취색 호수와 수련밭.
river|에메랄드 협곡 강|Emerald Canyon River|3|38|190|320|16a38a|0.28|#10b981|바위 협곡과 시원한 폭포가 어우러진 에메랄드 강.
coral|산호초 햇살 연안|Sunlit Coral Coast|5|78|250|420|0ea5c6|0.42|#38bdf8|형형색색 산호초와 하얀 모래톱이 반짝이는 연안.
cobalt|코발트 수평선 외해|Cobalt Horizon Open Sea|8|155|340|560|1552a8|0.68|#60a5fa|끝없이 펼쳐진 짙은 코발트빛 대양과 원양 어종.
tempest|폭풍우 심연 해역|Tempest Abyssal Sea|12|280|430|700|163b4d|0.92|#f59e0b|거친 파도와 황금빛 햇살이 교차하는 맹수들의 바다.
volcano|태고의 화산 해구|Primordial Volcanic Trench|16|480|520|840|47232c|0.85|#f97316|흑요석 절벽과 용암 틈새에 고대 생물이 잠든 해구.
aurora|오로라 신화 성역|Aurora Mythical Sanctuary|20|760|620|980|252463|0.55|#e8cf9b|거울 같은 수면에 오로라가 비치는 전설의 최상위 성역.`.split('\n').map((l, i) => {
  const [id, name, en, unlockLv, recPower, width, height, water, waveAmp, dot, desc] = l.split('|');
  return { id, theme: id, img: `./assets/maps/map_${i + 1}.png`, name, en, unlockLv: +unlockLv, recPower: +recPower,
    width: +width, height: +height, waterColor: parseInt(water, 16), waveAmp: +waveAmp, dot, desc };
});
const G = (color, bg, skillChance, cookMult, escapeBase) => ({ color, bg, skillChance, cookMult, escapeBase });
export const GRADE_INFO = {
  '일반': G('#cbd5e1', 'rgba(148,163,184,0.18)', 0, 1, 3.8), '고급': G('#6de0b3', 'rgba(47,158,115,0.22)', 0, 1.15, 4.5),
  '희귀': G('#6cb4d4', 'rgba(72,168,199,0.24)', 0, 1.35, 5.4), '영웅': G('#c084fc', 'rgba(156,110,209,0.26)', 0.45, 1.6, 6.4),
  '전설': G('#fb923c', 'rgba(224,122,63,0.28)', 0.65, 1.9, 7.4), '보스': G('#facc15', 'rgba(234,179,8,0.34)', 0.85, 2.3, 8.6)
};
// 이름,아이콘,분류,등급(1~6),수심(s/m/d),기믹
const FISH = {
lake: '송사리,🐟,민물어,1s;피라미,🐟,민물어,1s;붕어,🐟,민물어,1s;미꾸라지,🐟,민물어,1s;민물가재,🦞,갑각류,2m;블루길,🐠,민물어,2m;배스,🐟,민물어,2m;자라,🐢,파충류,3d;잉어,🐠,민물어,3d;비단잉어,✨,민물어,4d,DASH;황금 대왕잉어,👑,보스,6d,DASH+JUMP',
river: '은어,🐟,민물어,1s;꺽지,🐟,민물어,1s;메기,🐋,민물어,1s;무지개송어,🐠,민물어,2s;쏘가리,🐠,민물어,2m;민물장어,🐍,민물어,2m;가물치,🐊,민물어,3m;연어,🐟,민물어,3d;악어거북,🐢,파충류,4d;철갑상어,🦈,민물어,4d,DIVE;에메랄드 피라루쿠,👑,보스,6d,DASH+DIVE',
coral: '정어리,🐟,해수어,1s;고등어,🐟,해수어,1s;우럭,🐟,해수어,1s;광어,🐟,해수어,1s;무늬오징어,🦑,두족류,2m;꽃게,🦀,갑각류,2m;참돔,🐠,해수어,2m;대구,🐟,해수어,3d;돌문어,🐙,두족류,3d;푸른바다거북,🐢,파충류,4d,DIVE;산호 대왕바리,👑,보스,6d,DIVE+DASH',
cobalt: '날치,🐟,해수어,1s;방어,🐟,해수어,1s;가다랑어,🐟,해수어,1s;만새기,🐠,해수어,2s;개복치,🐡,해수어,2m;쥐가오리(만타레이),🛸,연골어,2m;황다랑어,🐟,해수어,3m;다금바리,🐠,해수어,3d;청새치,🗡️,해수어,4d;참다랑어,🐟,해수어,4d,DASH;코발트 돛새치,👑,보스,6d,DASH+JUMP',
tempest: '심해아귀,🐡,심해어,1s;대왕킹크랩,🦀,갑각류,1s;바다악어,🐊,파충류,2s;귀상어,🦈,연골어,2m;대왕오징어,🦑,두족류,3m;산갈치,🐍,심해어,3m;돗돔,🐟,심해어,3d;범고래,🐋,포유류,4d;백상아리,🦈,연골어,4d;향유고래,🐳,포유류,5d,DIVE;흰긴수염고래,👑,보스,6d,DIVE+SHAKE',
volcano: '삼엽충,🪲,고대 갑각류,1s;암모나이트,🐚,고대 두족류,1s;아노말로카리스,🦐,고대 절지동물,2s;실러캔스,🐟,고대어,2m;헬리코프리온,🦈,고대 상어,3m;덩클레오스테우스,🦈,고대 갑주어,3m;아르켈론,🐢,고대 파충류,3d;엘라스모사우루스,🦕,수장룡,4d;모사사우루스,🐊,해양 파충류,4d;리비아탄,🐳,고대 고래,5d,DIVE+SHAKE;메갈로돈,👑,보스,6d,DASH+JUMP',
aurora: '성운 해파리,🪼,신화 생물,1s;수정 산호게,🦀,신화 갑각류,1s;히포캄푸스,🐴,신화 수생마,2s;현무,🐢,동양 신수,2m;아스피도켈론,🏝️,신화 거북,3m;카리브디스,🌀,신화 괴수,3m;황금 해룡,🐉,신화 용어,3d;요르문간드,🐍,신화 바다뱀,4d;바하무트,✨,신화 거어,4d;크라켄,🦑,신화 두족류,5d,SHAKE+DIVE;오로라 리바이어던,👑,보스,6d,ALL'
};
export const RAW_FISH_77 = Object.entries(FISH).flatMap(([map, s]) => s.split(';').map(r => {
  const [name, icon, cat, gd, gimmick = ''] = r.split(',');
  return [map, name, icon, cat, Object.keys(GRADE_INFO)[gd[0] - 1], { s: 'shallow', m: 'mid', d: 'deep' }[gd[1]], gimmick, ''];
}));
