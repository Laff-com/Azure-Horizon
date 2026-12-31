// 전투의 스킬 이펙트: 잠수, 잠수 막기, 대쉬, 점프, 빙결, 기절, 분노, 침묵
// 무거운 그림(소용돌이, 얼음, 방패, 문양)은 처음에 한 번만 그려 두고, 전투 중에는 옮기고 돌리기만 함
// 쓰는 쪽(index.html)은 매 프레임 상태만 넘기면 되고, 시작과 끝의 물보라는 상태가 바뀌는 순간을 보고 스스로 냄

const TAU = Math.PI * 2, R = Math.random, clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v)), mix = (a, b, k) => a + (b - a) * k, smooth = (a, b, v) => { v = clamp((v - a) / (b - a)); return v * v * (3 - 2 * v); };
const SQ = 0.4; // 수면을 비스듬히 보는 납작한 정도

// ---------- 그림 만들기 ----------
const canvas = (w, h = w) => Object.assign(document.createElement('canvas'), { width: w, height: h });
function vector(w, h, draw) { const c = canvas(w, h); draw(c.getContext('2d'), w, h); return c; }
// 점마다 색을 계산하는 그림. f(x, y) → [r, g, b, a], x와 y는 -1~1
function pixels(w, h, f) {
  const c = canvas(w, h), g = c.getContext('2d'), D = g.createImageData(w, h);
  for (let j = 0, p = 0; j < h; j++) for (let i = 0; i < w; i++, p += 4) { const q = f(i / w * 2 - 1, j / h * 2 - 1); D.data[p] = q[0]; D.data[p + 1] = q[1]; D.data[p + 2] = q[2]; D.data[p + 3] = q[3]; }
  g.putImageData(D, 0, 0); return c;
}
const hash = (x, y) => { const s = Math.sin(x * 127.1 + y * 311.7) * 43758.5453; return s - Math.floor(s); };
function noise(x, y) { const i = Math.floor(x), j = Math.floor(y), u = smooth(0, 1, x - i), v = smooth(0, 1, y - j); return mix(mix(hash(i, j), hash(i + 1, j), u), mix(hash(i, j + 1), hash(i + 1, j + 1), u), v); }
const fbm = (x, y) => noise(x, y) * 0.55 + noise(x * 2.1 + 7, y * 2.1 + 3) * 0.3 + noise(x * 4.3 + 1, y * 4.3 + 9) * 0.15;
// 가장 가까운 두 점까지의 거리: 갈라진 금과 물결 무늬에 씀
function cells(x, y) {
  const i = Math.floor(x), j = Math.floor(y); let a = 9, b = 9;
  for (let m = -1; m < 2; m++) for (let n = -1; n < 2; n++) { const d = Math.hypot(i + m + hash(i + m, j + n) - x, j + n + hash(i + m + 57, j + n + 113) - y); if (d < a) { b = a; a = d; } else if (d < b) b = d; }
  return [a, b - a];
}

function paint() {
  const T = {};
  // 소용돌이: 짙은 가운데로 말려 들어가는 거품 줄기
  T.whirl = pixels(420, 420, (x, y) => {
    const r = Math.hypot(x, y); if (r > 1) return [0, 0, 0, 0];
    const th = Math.atan2(y, x), n = fbm(Math.cos(th) * r * 4 + 9, Math.sin(th) * r * 4 + 9), s = Math.sin(th * 4 + Math.log(r + 0.05) * 6.5 + n * 3.4);
    const foam = smooth(0.32, 0.98, s) * smooth(0.10, 0.34, r) * (0.55 + n * 0.8), line = smooth(0.80, 1, Math.sin(th * 7 + Math.log(r + 0.05) * 11 + n * 5)) * smooth(0.2, 0.5, r) * 0.55, f = clamp(foam + line);
    const dark = smooth(1, 0.1, r), edge = smooth(1, 0.74, r);
    const w = clamp(f * 1.25); return [mix(mix(10, 2, dark), 244, w), mix(mix(104, 30, dark), 254, w), mix(mix(146, 62, dark), 255, w), 255 * edge * clamp(0.34 + dark * 0.60 + w * 0.8)];
  });
  // 언 수면: 결이 갈라진 얼음판. 가장자리는 들쭉날쭉
  T.ice = pixels(420, 420, (x, y) => {
    const r = Math.hypot(x, y), th = Math.atan2(y, x), rim = 0.72 + noise(Math.cos(th) * 3.2 + 5, Math.sin(th) * 3.2 + 5) * 0.27; if (r > rim) return [0, 0, 0, 0];
    const [d, e] = cells(x * 4.2 + 11, y * 4.2 + 11), [, e2] = cells(x * 10 + 3, y * 10 + 3), crack = smooth(0.10, 0, e), fine = smooth(0.07, 0, e2) * 0.4, frost = smooth(rim - 0.16, rim - 0.02, r), v = clamp(0.36 + (1 - d) * 0.24 + crack * 0.7 + fine + frost * 0.6);
    return [mix(74, 246, v), mix(158, 253, v), mix(206, 255, v), 255 * clamp(0.50 + v * 0.46) * smooth(rim, rim - 0.03, r)];
  });
  // 물 방패: 물결 무늬가 도는 반구
  const dome = (seed) => pixels(360, 300, (x, y) => {
    const top = 1 - (y + 1) / 2 * 1.4, r = Math.hypot(x, top < 0 ? top / 0.4 : top); if (r > 1) return [0, 0, 0, 0]; // 아래쪽은 수면에 닿은 둥근 가장자리
    const z = Math.sqrt(1 - r * r), [, e] = cells(x / (0.45 + z) * 2.6 + seed, top / (0.45 + z) * 2.6 + seed), net = smooth(0.17, 0, e), rim = smooth(0.70, 0.985, r), shine = smooth(0.34, 0, Math.hypot(x + 0.42, top - 0.62)) * 0.8, a = clamp(0.13 + net * 0.42 + rim * 0.85 + shine);
    return [mix(70, 240, a), mix(190, 253, a), mix(240, 255, a), 255 * a * smooth(1, 0.985, r) * (top < 0 ? 0.75 : 1)];
  });
  T.dome = [dome(4), dome(23)];
  // 봉인 문양
  T.seal = vector(420, 420, (g) => {
    g.translate(210, 210); g.strokeStyle = '#d9b3ff'; g.shadowColor = '#8a2be2'; g.shadowBlur = 16; g.lineCap = 'round';
    const base = g.createRadialGradient(0, 0, 10, 0, 0, 196); base.addColorStop(0, 'rgba(70,20,120,.70)'); base.addColorStop(0.75, 'rgba(84,26,140,.46)'); base.addColorStop(1, 'rgba(84,26,140,0)'); g.fillStyle = base; g.beginPath(); g.arc(0, 0, 196, 0, TAU); g.fill();
    for (const [r, w] of [[188, 5], [174, 2], [128, 3], [58, 3]]) { g.lineWidth = w; g.beginPath(); g.arc(0, 0, r, 0, TAU); g.stroke(); }
    g.lineWidth = 3; for (const o of [0, Math.PI]) { g.beginPath(); for (let i = 0; i < 4; i++) { const a = o + i * TAU / 3 - Math.PI / 2; g[i ? 'lineTo' : 'moveTo'](Math.cos(a) * 128, Math.sin(a) * 128); } g.stroke(); }
    g.lineWidth = 4; const RUNE = ['M-7-10V10M-7-10L7-2L-7 4', 'M0-11V11M-8-4L8 5M8-4L-8 5', 'M-7 10V-10L7 10V-10', 'M0-11L8 0L0 11L-8 0Z', 'M-8-10L0 0L8-10M0 0V11', 'M-7-10H7L-7 10H7'];
    for (let i = 0; i < 12; i++) { g.save(); g.rotate(i / 12 * TAU); g.translate(0, -151); g.stroke(new Path2D(RUNE[i % 6])); g.restore(); }
  });
  // 봉인 글자 하나
  T.rune = ['M-7-10V10M-7-10L7-2L-7 4', 'M0-11V11M-8-4L8 5M8-4L-8 5', 'M-8-10L0 0L8-10M0 0V11'].map(p => vector(56, 56, (g) => { g.translate(28, 28); g.scale(1.25, 1.25); g.lineCap = 'round'; g.lineWidth = 3.4; g.strokeStyle = '#efdcff'; g.shadowColor = '#a13dff'; g.shadowBlur = 12; g.stroke(new Path2D(p)); g.stroke(new Path2D(p)); }));
  // 빛무리
  const glow = (c, core = 0.22) => vector(128, 128, (g) => { const G = g.createRadialGradient(64, 64, 0, 64, 64, 64); G.addColorStop(0, `rgba(${c},1)`); G.addColorStop(core, `rgba(${c},.62)`); G.addColorStop(0.55, `rgba(${c},.18)`); G.addColorStop(1, `rgba(${c},0)`); g.fillStyle = G; g.fillRect(0, 0, 128, 128); });
  Object.assign(T, { gold: glow('255,206,84'), green: glow('92,255,168'), cyan: glow('120,226,255'), red: glow('255,62,26'), ember: glow('255,170,70', 0.12), white: glow('255,255,255', 0.15) });
  // 물방울, 기포, 얼음 조각, 눈꽃, 별, 불꽃, 물안개, 회복 표시
  T.drop = vector(48, 48, (g) => { const G = g.createRadialGradient(20, 17, 1, 24, 24, 20); G.addColorStop(0, '#fff'); G.addColorStop(0.45, '#e4f8ff'); G.addColorStop(0.85, 'rgba(120,200,232,.85)'); G.addColorStop(1, 'rgba(90,170,210,0)'); g.fillStyle = G; g.beginPath(); g.arc(24, 24, 20, 0, TAU); g.fill(); });
  T.bubble = vector(64, 64, (g) => { const G = g.createRadialGradient(32, 32, 12, 32, 32, 27); G.addColorStop(0, 'rgba(220,250,255,.06)'); G.addColorStop(0.72, 'rgba(210,246,255,.26)'); G.addColorStop(1, 'rgba(240,254,255,.95)'); g.fillStyle = G; g.beginPath(); g.arc(32, 32, 26, 0, TAU); g.fill(); g.strokeStyle = 'rgba(255,255,255,.95)'; g.lineWidth = 3.4; g.lineCap = 'round'; g.beginPath(); g.arc(32, 32, 18, 3.5, 4.5); g.stroke(); });
  T.shard = [0, 1, 2].map(k => vector(64, 64, (g) => { const P = [[[32, 3], [46, 26], [37, 61], [21, 40]], [[14, 9], [52, 20], [44, 53], [20, 44]], [[28, 4], [54, 38], [26, 60], [15, 28]]][k], G = g.createLinearGradient(12, 4, 48, 60); G.addColorStop(0, '#ffffff'); G.addColorStop(0.45, '#aee6fb'); G.addColorStop(1, '#4ea6d2'); g.fillStyle = G; g.strokeStyle = '#f4fdff'; g.lineWidth = 2; g.beginPath(); P.forEach((q, i) => g[i ? 'lineTo' : 'moveTo'](...q)); g.closePath(); g.fill(); g.stroke(); g.fillStyle = '#ffffff66'; g.beginPath(); g.moveTo(...P[0]); g.lineTo(...P[1]); g.lineTo(32, 32); g.fill(); }));
  T.flake = vector(64, 64, (g) => { g.translate(32, 32); g.strokeStyle = '#f6feff'; g.shadowColor = '#5cc8ff'; g.shadowBlur = 8; g.lineCap = 'round'; g.lineWidth = 3; for (let i = 0; i < 6; i++) { g.rotate(TAU / 6); g.beginPath(); g.moveTo(0, 0); g.lineTo(0, -24); g.moveTo(-7, -20); g.lineTo(0, -13); g.lineTo(7, -20); g.stroke(); } });
  T.star = vector(96, 96, (g) => { g.translate(48, 50); const path = (a, b) => { g.beginPath(); for (let i = 0; i < 10; i++) { const r = i % 2 ? b : a, q = i * Math.PI / 5 - Math.PI / 2; g[i ? 'lineTo' : 'moveTo'](Math.cos(q) * r, Math.sin(q) * r); } g.closePath(); }; g.lineJoin = 'round'; g.shadowColor = '#ffb300'; g.shadowBlur = 16; path(32, 15); const G = g.createLinearGradient(0, -32, 0, 30); G.addColorStop(0, '#fffbe0'); G.addColorStop(0.45, '#ffe266'); G.addColorStop(1, '#f59a1b'); g.fillStyle = G; g.fill(); g.shadowBlur = 0; g.lineWidth = 3.5; g.strokeStyle = '#8a4a05'; g.stroke(); g.fillStyle = '#ffffffb0'; g.beginPath(); g.moveTo(0, -24); g.lineTo(6, -7); g.lineTo(0, -2); g.lineTo(-6, -7); g.fill(); });
  T.flame = pixels(96, 180, (x, y) => { const v = (1 - y) / 2, n = fbm(x * 2.2 + 4, v * 4.5 + 2) - 0.5, w = 0.62 * Math.pow(1 - v, 0.75) * smooth(0, 0.16, v) + 0.02, d = Math.abs(x + n * 0.75 * v + Math.sin(v * 5) * 0.10) / w, a = smooth(1, 0.15, d) * smooth(1, 0.55, v), hot = smooth(0.75, 0, d) * (1 - v * 0.8); return [255, mix(36, 224, hot), mix(14, 120, hot), 255 * a]; });
  T.mist = pixels(128, 128, (x, y) => { const r = Math.hypot(x, y), n = fbm(x * 2.6 + 6, y * 2.6 + 6); return [238, 251, 255, 255 * clamp(smooth(1, 0.2, r + (n - 0.5) * 0.9)) * (0.45 + n * 0.6)]; });
  T.plus = vector(48, 48, (g) => { g.shadowColor = '#12d073'; g.shadowBlur = 10; g.fillStyle = '#c9ffe0'; g.fillRect(20, 9, 8, 30); g.fillRect(9, 20, 30, 8); g.fillRect(20, 9, 8, 30); });
  return T;
}

// ---------- 화면에 그리기 ----------
export function createSkillFx() {
  let T = null, P = [], jets = [], rings = [], trail = [], was = {}, on = {}, clock = 0, seen = null; // on: 이펙트마다 나타난 정도(0~1)
  const add = (o) => { if (P.length < 190) P.push({ vx: 0, vy: 0, g: 0, rot: 0, vr: 0, a: 1, grow: 0, sq: 1, age: 0, ...o }); };
  // 솟는 물줄기. n 줄기 수, h 높이, r 밑동의 반지름, out 바깥으로 벌어지는 정도, time 지속 시간
  const splash = (x, y, U, { n = 11, h = 120, r = 40, out = 0.7, time = 0.55, drops = 12, foam = 1 } = {}) => {
    jets.push({ x, y, U, t: 0, time, r, L: Array.from({ length: n }, (_, i) => { const a = (i + R() * 0.6) / n * TAU; return { a, h: h * (0.38 + R() * 0.75), w: (7 + R() * 11), o: out * (0.6 + R() * 0.7), d: R() * 0.10 }; }).sort((p, q) => Math.sin(p.a) - Math.sin(q.a)) });
    if (foam) { rings.push({ x, y, U, t: 0, time: time * 1.5, r, to: r * 3.1, w: 13 }); rings.push({ x, y, U, t: -0.09, time: time * 1.5, r: r * 0.7, to: r * 2.3, w: 7 }); }
    for (let i = 0; i < drops; i++) { const a = R() * TAU, v = 0.5 + R(); add({ s: T.drop, x: x + Math.cos(a) * r * U, y: y + Math.sin(a) * r * SQ * U, vx: Math.cos(a) * 170 * v * U, vy: (-210 - R() * h * 2.1) * U, g: 880 * U, size: (7 + R() * 11) * U, life: 0.5 + R() * 0.4 }); }
  };
  const img = (c, s, x, y, w, h = w) => c.drawImage(s, x - w / 2, y - h / 2, w, h);
  // 수면에 눕힌 그림
  const flat = (c, s, x, y, r, rot, a) => { if (a <= 0.01) return; c.save(); c.globalAlpha = a; c.translate(x, y); c.scale(1, SQ); c.rotate(rot); c.drawImage(s, -r, -r, r * 2, r * 2); c.restore(); };

  function step(S) {
    const { x, y, U, dt } = S, many = S.low ? 0.5 : 1, reach = S.reach; clock += dt;
    if (seen !== S.id) { seen = S.id; P = []; jets = []; rings = []; trail = []; was = {}; on = {}; }
    const now = { dive: S.dive, guard: S.dive && S.guard, dash: !!S.dash, jump: S.jump > 0, freeze: S.freeze > 0, stun: S.stun > 0, rage: S.rage > 0, silence: S.silence > 0 };
    for (const k in now) on[k] = clamp((on[k] || 0) + (now[k] ? dt / 0.22 : -dt / 0.28)); // 갑자기 나타나거나 사라지지 않게
    // 시작과 끝
    if (now.dive && !was.dive) splash(x, y, U, { n: 12, h: 105, r: reach * 0.42, time: 0.5 });
    if (!now.dive && was.dive) S.guarded ? (splash(x, y, U, { n: 17, h: 215, r: reach * 0.62, out: 0.55, time: 0.62, drops: 26 * many }), burst(S, 'dome')) : splash(x, y, U, { n: 9, h: 80, r: reach * 0.35, time: 0.45, drops: 8 });
    if (!now.dash && was.dash && now.stun) { rings.push({ x, y, U, t: 0, time: 0.4, r: 30, to: reach * 2, w: 12, c: '255,214,92' }); for (let i = 0; i < 16 * many; i++) { const a = R() * TAU; add({ s: T.ember, x, y, vx: Math.cos(a) * 420 * U * R(), vy: Math.sin(a) * 260 * U * R() - 60 * U, g: 300 * U, size: (16 + R() * 20) * U, life: 0.4 + R() * 0.25, glow: 1 }); } }
    if (now.jump && !was.jump) splash(x, y, U, { n: 14, h: 235, r: reach * 0.40, out: 0.42, time: 0.60, drops: 20 * many });
    if (!now.jump && was.jump) splash(x, y, U, { n: 18, h: 135, r: reach * 0.72, out: 1.05, time: 0.58, drops: 24 * many });
    if (now.freeze && !was.freeze) { for (let i = 0; i < 12 * many; i++) shardAt(S, 0.55); rings.push({ x, y, U, t: 0, time: 0.35, r: 30, to: reach * 1.5, w: 9, c: '200,244,255' }); }
    if (!now.freeze && was.freeze) for (let i = 0; i < 18 * many; i++) shardAt(S, 1);
    if (now.rage && !was.rage) { rings.push({ x, y, U, t: 0, time: 0.5, r: 30, to: reach * 2.4, w: 20, c: '255,70,30' }); splash(x, y, U, { n: 12, h: 130, r: reach * 0.55, out: 0.9, foam: 0 }); }
    if (now.silence && !was.silence) rings.push({ x, y, U, t: 0, time: 0.4, r: reach * 1.6, to: reach * 0.8, w: 8, c: '201,140,255' });
    was = now;
    // 이어지는 동안 계속 나오는 것
    const every = (rate) => R() < rate * many * dt, ring = (k = 1) => { const a = R() * TAU, r = reach * k * U; return [x + Math.cos(a) * r, y + Math.sin(a) * r * SQ]; };
    if (now.dive) {
      if (every(26)) { const [a, b] = ring(0.15 + R() * 0.7); add({ s: T.bubble, x: a, y: b, vx: (x - a) * 0.5, vy: -(40 + R() * 70) * U, size: (9 + R() * 17) * U, life: 0.55 + R() * 0.5, wob: 1 }); }
      if (!now.guard && every(9)) { const [a, b] = ring(R() * 0.5); add({ s: T.plus, x: a, y: b, vy: -95 * U, size: (22 + R() * 12) * U, life: 0.8 }); }
      if (now.guard && every(16)) { const [a, b] = ring(1); add({ s: T.drop, x: a, y: b, vx: (a - x) * 1.3, vy: -(70 + R() * 80) * U, g: 520 * U, size: (5 + R() * 7) * U, life: 0.45 }); }
    }
    if (now.dash || now.rage) { trail.push({ x, y, t: 0 }); if (now.dash && every(34)) add({ s: T.drop, x: x - S.face * reach * 0.5 * U, y: y + (R() - 0.5) * 18 * U, vx: -S.face * (90 + R() * 170) * U, vy: -(60 + R() * 130) * U, g: 620 * U, size: (5 + R() * 9) * U, life: 0.45 }); }
    trail = trail.filter(p => (p.t += dt) < 0.42);
    if (now.freeze && every(11)) { const [a, b] = ring(0.3 + R() * 0.8); add({ s: T.flake, x: a, y: b, vx: (R() - 0.5) * 30 * U, vy: -(26 + R() * 40) * U, rot: R() * 6, vr: 1.2, size: (13 + R() * 15) * U, life: 1 }); }
    if (now.rage) {
      if (every(24)) { const [a, b] = ring(0.55 + R() * 0.3); add({ s: T.flame, x: a, y: b - 24 * U, vy: -(50 + R() * 60) * U, size: (40 + R() * 34) * U, tall: 1.9, life: 0.42 + R() * 0.2, a: 0.85, glow: 1 }); }
      if (every(16)) { const [a, b] = ring(R()); add({ s: T.ember, x: a, y: b, vx: (R() - 0.5) * 60 * U, vy: -(120 + R() * 130) * U, size: (9 + R() * 10) * U, life: 0.8, wob: 1, glow: 1 }); }
    }
    if (now.silence && every(4.5)) { const [a, b] = ring(0.4 + R() * 0.6); add({ s: T.rune[R() * 3 | 0], x: a, y: b, vy: -58 * U, size: (24 + R() * 10) * U, life: 1.0 }); }
    if (now.stun && every(7)) { const [a, b] = ring(0.8); add({ s: T.gold, x: a, y: b - 30 * U, vy: -30 * U, size: (16 + R() * 14) * U, life: 0.4, glow: 1 }); }
    for (const p of P) { p.age += dt; p.vy += p.g * dt; p.x += (p.vx + (p.wob ? Math.sin(p.age * 11 + p.size) * 26 * U : 0)) * dt; p.y += p.vy * dt; p.rot += p.vr * dt; }
    P = P.filter(p => p.age < p.life);
    for (const j of jets) j.t += dt; jets = jets.filter(j => j.t < j.time + 0.1);
    for (const r of rings) r.t += dt; rings = rings.filter(r => r.t < r.time);
  }
  function shardAt(S, k) { const a = R() * TAU, r = S.reach * S.U * (0.3 + R() * 0.7); add({ s: T.shard[R() * 3 | 0], x: S.x + Math.cos(a) * r, y: S.y + Math.sin(a) * r * SQ, vx: Math.cos(a) * 190 * k * S.U * (0.5 + R()), vy: -(130 + R() * 230) * k * S.U, g: 760 * S.U, rot: R() * 6, vr: (R() - 0.5) * 12, size: (14 + R() * 20) * S.U, life: 0.5 + R() * 0.3 }); }
  // 끝까지 막은 물 방패가 터짐
  function burst(S) { rings.push({ x: S.x, y: S.y, U: S.U, t: 0, time: 0.45, r: 40, to: S.reach * 2.5, w: 15, c: '170,240,255' }); for (let i = 0; i < 14; i++) { const a = -R() * Math.PI, v = 200 + R() * 240; add({ s: T.shard[i % 3], x: S.x + Math.cos(a) * S.reach * 0.8 * S.U, y: S.y + Math.sin(a) * S.reach * 0.7 * S.U, vx: Math.cos(a) * v * S.U, vy: Math.sin(a) * v * S.U, g: 560 * S.U, rot: R() * 6, vr: (R() - 0.5) * 9, size: (13 + R() * 17) * S.U, life: 0.55, a: 0.9 }); } }

  // 물고기 그림자와 조준 원보다 아래: 소용돌이, 얼음, 문양, 물살
  function under(c, S) {
    T ||= paint(); step(S); const { x, y, U } = S, r = S.reach * U, soft = S.soft ? 0.5 : 1; c.save();
    if (on.dive > 0) {
      const k = on.dive * (S.guard ? 0.86 : 1), big = r * 1.42 * mix(0.35, 1, smooth(0, 1, on.dive)), v = S.guard ? 1.6 : 3.4;
      flat(c, T.whirl, x, y + 6 * U, big, -clock * v, 0.95 * k); flat(c, T.whirl, x, y + 9 * U, big * 0.60, -clock * v * 1.9 + 1, 0.9 * k);
      if (!S.guard && S.dive) { c.globalCompositeOperation = 'lighter'; flat(c, T.green, x, y + 6 * U, r * 1.1, 0, (0.40 + 0.22 * Math.sin(clock * 9)) * on.dive * soft); c.globalCompositeOperation = 'source-over'; }
    }
    if (on.freeze > 0) flat(c, T.ice, x, y + 4 * U, r * 1.5 * smooth(0, 1, on.freeze), 0.4, 0.90 * on.freeze);
    if (on.silence > 0) { flat(c, T.seal, x, y + 4 * U, r * 1.45 * mix(1.3, 1, on.silence), clock * 0.8, 0.95 * on.silence); }
    if (on.rage > 0) { flat(c, T.red, x, y + 4 * U, r * (1.75 + 0.14 * Math.sin(clock * 10)), 0, 0.85 * on.rage); }
    for (const p of trail) { const k = p.t / 0.42; flat(c, T.mist, p.x, p.y + 6 * U, r * (0.34 + k * 0.62), p.x * 0.05, 0.62 * (1 - k)); }
    c.lineCap = 'round';
    for (const q of rings) { if (q.t < 0) continue; const k = q.t / q.time, e = 1 - (1 - k) ** 2.4; c.globalAlpha = (1 - k) * (q.c ? 0.95 * soft : 0.85); c.strokeStyle = `rgb(${q.c || '238,251,255'})`; c.lineWidth = Math.max(0.5, q.w * q.U * (1 - k * 0.8)); const rr = mix(q.r, q.to, e) * q.U; c.beginPath(); c.ellipse(q.x, q.y + 6 * q.U, rr, rr * SQ, 0, 0, TAU); c.stroke(); }
    c.restore();
  }

  // 대쉬의 휘두를 방향. left: 남은 시간의 비율. 물살처럼 뻗는 화살표
  function arrow(c, S) {
    const { U } = S, d = S.dash === 'left' ? -1 : 1, beat = 0.5 + 0.5 * Math.sin(clock * 15), hurry = S.left < 0.35;
    c.save(); c.translate(S.cx, S.y + 98 * U); c.scale(d * U, U); c.lineJoin = 'round';
    const at = (k) => [mix(mix(-262, 0, k), mix(0, 206, k), k), mix(mix(22, 74, k), mix(74, 4, k), k)], N = 22, top = [], bot = [];
    for (let i = 0; i <= N; i++) { const k = i / N, [px, py] = at(k), w = 4 + 21 * k ** 0.8; top.push([px, py - w]); bot.unshift([px, py + w]); }
    const body = new Path2D(); [...top, ...bot].forEach((q, i) => body[i ? 'lineTo' : 'moveTo'](...q)); body.closePath();
    const head = new Path2D('M182-66L300-22L206 66L214 18L190-14Z');
    const G = c.createLinearGradient(-262, 0, 290, 0), hot = hurry ? ['255,96,40', '255,170,80'] : ['255,170,40', '255,226,120']; G.addColorStop(0, `rgba(${hot[0]},0)`); G.addColorStop(0.35, `rgba(${hot[0]},.75)`); G.addColorStop(0.8, `rgb(${hot[1]})`); G.addColorStop(1, '#fffbe2');
    c.globalAlpha = 0.5; c.strokeStyle = '#3a1500'; c.lineWidth = 9; const D = c.createLinearGradient(-262, 0, 120, 0); D.addColorStop(0, 'rgba(58,21,0,0)'); D.addColorStop(1, 'rgba(58,21,0,1)'); c.strokeStyle = D; c.stroke(body); c.strokeStyle = '#3a1500'; c.stroke(head);
    c.globalAlpha = 1; c.shadowColor = hurry ? '#ff5a1e' : '#ffb020'; c.shadowBlur = (14 + beat * 16) * U * (S.soft ? 0.5 : 1); c.fillStyle = G; c.fill(body); c.fill(head); c.shadowBlur = 0;
    // 몸통을 따라 흐르는 빛
    c.save(); c.clip(body); c.globalCompositeOperation = 'lighter'; for (let i = 0; i < 3; i++) { const k = (clock * 1.5 + i / 3) % 1, [px, py] = at(k); c.globalAlpha = 0.85 * Math.sin(k * Math.PI); img(c, T.white, px, py, 120, 60); } c.restore();
    c.strokeStyle = '#fffdf0'; c.globalAlpha = 0.9; c.lineWidth = 3; const E = c.createLinearGradient(-120, 0, 200, 0); E.addColorStop(0, 'rgba(255,253,240,0)'); E.addColorStop(1, 'rgba(255,253,240,1)'); c.strokeStyle = E; c.beginPath(); top.forEach((q, i) => c[i ? 'lineTo' : 'moveTo'](q[0], q[1] + 5)); c.stroke();
    // 화살촉 앞으로 튀는 빛줄기
    c.strokeStyle = '#fff3c4'; c.lineCap = 'round'; for (let i = 0; i < 4; i++) { const k = (clock * 2.6 + i * 0.25) % 1, yy = -52 + i * 34; c.globalAlpha = 0.85 * (1 - k); c.lineWidth = 5 * (1 - k) + 1; c.beginPath(); c.moveTo(292 + k * 46, yy * 0.8); c.lineTo(318 + k * 74, yy); c.stroke(); }
    c.restore();
  }

  // 물고기보다 위: 물 방패, 물줄기, 별, 튀는 것들
  function over(c, S) {
    if (!T) return; const { x, U } = S, y = S.y, r = S.reach * U, soft = S.soft ? 0.55 : 1; c.save();
    if (on.guard > 0) {
      const k = on.guard, W = r * 2.3 * mix(0.8, 1, k), H = r * 1.72 * smooth(0, 1, k), dy = y + 6 * U - H / 1.4, s = 0.5 + 0.5 * Math.sin(clock * 4);
      c.globalAlpha = 0.95 * k * mix(0.55, 1, s); c.drawImage(T.dome[0], x - W / 2, dy, W, H); c.globalAlpha = 0.95 * k * mix(1, 0.55, s); c.save(); c.translate(x, 0); c.scale(-1, 1); c.drawImage(T.dome[1], -W / 2, dy, W, H); c.restore();
      for (let i = 0; i < 3; i++) { const a = clock * 2.2 + i * TAU / 3; c.globalAlpha = k; c.strokeStyle = i ? '#c9f6ff' : '#ffffff'; c.lineWidth = 7 * U; c.lineCap = 'round'; c.beginPath(); c.ellipse(x, y + 10 * U, W * 0.52, W * 0.52 * SQ, 0, a, a + 1.25); c.stroke(); }
    }
    for (const j of jets) for (const l of j.L) { // 솟았다가 가라앉는 물줄기
      const k = (j.t - l.d) / j.time; if (k <= 0 || k >= 1) continue; const u = j.U, h = l.h * u * Math.sin(Math.PI * Math.pow(k, 0.62)), bx = j.x + Math.cos(l.a) * j.r * u * (1 + k * 0.5), by = j.y + 6 * u + Math.sin(l.a) * j.r * SQ * u, tx = bx + Math.cos(l.a) * h * l.o, ty = by - h, w = l.w * u * (1 - k * 0.45);
      const G = c.createLinearGradient(0, by, 0, ty); G.addColorStop(0, 'rgba(160,222,242,.10)'); G.addColorStop(0.35, 'rgba(196,238,250,.72)'); G.addColorStop(1, 'rgba(255,255,255,.98)');
      c.globalAlpha = smooth(1, 0.6, k); c.fillStyle = G; c.beginPath(); c.moveTo(bx - w, by); c.quadraticCurveTo(bx - w * 0.35, by - h * 0.55, tx, ty); c.quadraticCurveTo(bx + w * 0.75, by - h * 0.5, bx + w, by); c.fill(); img(c, T.drop, tx, ty, w * 0.62); if (l.o > 0 && l.w > 11) { c.globalAlpha *= 0.55; img(c, T.mist, mix(bx, tx, 0.72), mix(by, ty, 0.72), w * 4.2); }
    }
    for (const p of P) { const k = p.age / p.life, s = p.size * (1 + p.grow * k); c.globalAlpha = p.a * smooth(0, 0.12, k) * smooth(1, 0.55, k) * (p.glow ? soft : 1); if (p.rot) { c.save(); c.translate(p.x, p.y); c.rotate(p.rot); img(c, p.s, 0, 0, s); c.restore(); } else img(c, p.s, p.x, p.y, s, s * (p.tall || 1)); }
    if (on.stun > 0) { // 머리 위를 도는 별. 뒤쪽은 작고 흐리게
      const cy = S.fy - 26 * U, rx = r * 0.80, ry = rx * 0.34; c.lineCap = 'round';
      for (let i = 0; i < 3; i++) { const a = clock * 3.6 + i * TAU / 3; for (let m = 0; m < 9; m++) { const b = a - m * 0.13, z = 0.5 + 0.5 * Math.sin(b); c.globalAlpha = on.stun * (1 - m / 9) * mix(0.25, 0.8, z); c.strokeStyle = '#ffd95e'; c.lineWidth = (7 - m * 0.65) * U; c.beginPath(); c.ellipse(x, cy, rx, ry, 0, b - 0.14, b); c.stroke(); } }
      for (const i of [0, 1, 2].sort((p, q) => Math.sin(clock * 3.6 + p * TAU / 3) - Math.sin(clock * 3.6 + q * TAU / 3))) { const a = clock * 3.6 + i * TAU / 3, z = 0.5 + 0.5 * Math.sin(a), s = mix(34, 58, z) * U; c.globalAlpha = on.stun * mix(0.65, 1, z); c.save(); c.translate(x + Math.cos(a) * rx, cy + Math.sin(a) * ry); c.rotate(Math.sin(clock * 5 + i) * 0.35); img(c, T.star, 0, 0, s); c.restore(); }
    }
    c.restore();
  }
  return { under, over, arrow, prep: () => { T ||= paint(); }, drop: () => T?.drop, reset() { seen = null; } };
}
