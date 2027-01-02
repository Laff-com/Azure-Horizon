// 전투 이펙트 가운데 2D 캔버스에 남긴 것: 조작을 알려 주는 화살표, 기절 별, 회복 표시. 나머지는 vfx.js(WebGL)
const TAU = Math.PI * 2, R = Math.random, clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v)), mix = (a, b, k) => a + (b - a) * k, smooth = (a, b, v) => { v = clamp((v - a) / (b - a)); return v * v * (3 - 2 * v); };
const SQ = 0.4; // 수면을 비스듬히 보는 납작한 정도
function vector(w, h, draw) { const c = Object.assign(document.createElement('canvas'), { width: w, height: h }); draw(c.getContext('2d'), w, h); return c; }

function paint() {
  const T = {}, glow = (c, core = 0.22) => vector(128, 128, (g) => { const G = g.createRadialGradient(64, 64, 0, 64, 64, 64); G.addColorStop(0, `rgba(${c},1)`); G.addColorStop(core, `rgba(${c},.62)`); G.addColorStop(0.55, `rgba(${c},.18)`); G.addColorStop(1, `rgba(${c},0)`); g.fillStyle = G; g.fillRect(0, 0, 128, 128); });
  Object.assign(T, { ember: glow('255,190,90', 0.12), white: glow('255,255,255', 0.15) });
  T.star = vector(96, 96, (g) => { g.translate(48, 50); const path = (a, b) => { g.beginPath(); for (let i = 0; i < 10; i++) { const r = i % 2 ? b : a, q = i * Math.PI / 5 - Math.PI / 2; g[i ? 'lineTo' : 'moveTo'](Math.cos(q) * r, Math.sin(q) * r); } g.closePath(); }; g.lineJoin = 'round'; g.shadowColor = '#ffb300'; g.shadowBlur = 16; path(32, 15); const G = g.createLinearGradient(0, -32, 0, 30); G.addColorStop(0, '#fffbe0'); G.addColorStop(0.45, '#ffe266'); G.addColorStop(1, '#f59a1b'); g.fillStyle = G; g.fill(); g.shadowBlur = 0; g.lineWidth = 3.5; g.strokeStyle = '#8a4a05'; g.stroke(); g.fillStyle = '#ffffffb0'; g.beginPath(); g.moveTo(0, -24); g.lineTo(6, -7); g.lineTo(0, -2); g.lineTo(-6, -7); g.fill(); });
  T.plus = vector(48, 48, (g) => { g.shadowColor = '#12d073'; g.shadowBlur = 10; g.fillStyle = '#c9ffe0'; g.fillRect(20, 9, 8, 30); g.fillRect(9, 20, 30, 8); g.fillRect(20, 9, 8, 30); });
  return T;
}

export function createSkillFx() {
  let T = null, P = [], rings = [], was = {}, on = {}, clock = 0, seen = null; // on: 나타난 정도(0~1)
  const add = (o) => { if (P.length < 60) P.push({ vx: 0, vy: 0, g: 0, age: 0, ...o }); }, img = (c, s, x, y, w, h = w) => c.drawImage(s, x - w / 2, y - h / 2, w, h);
  function step(S) {
    T ||= paint(); const { x, y, U, dt } = S, reach = S.reach; clock += dt; if (seen !== S.id) { seen = S.id; P = []; rings = []; was = {}; on = {}; }
    const now = { dive: S.dive && !S.guard, dash: !!S.dash, stun: S.stun > 0 }; on.stun = clamp((on.stun || 0) + (now.stun ? dt / 0.22 : -dt / 0.28));
    if (!now.dash && was.dash && now.stun) { rings.push({ x, y, U, t: 0, time: 0.4, r: 30, to: reach * 2, w: 9 }); for (let i = 0; i < 14; i++) { const a = R() * TAU; add({ s: T.ember, x, y, vx: Math.cos(a) * 420 * U * R(), vy: Math.sin(a) * 260 * U * R() - 60 * U, g: 300 * U, size: (16 + R() * 20) * U, life: 0.5, glow: 1 }); } } // 대쉬를 받아쳤을 때
    if (now.dive && R() < 9 * dt) { const a = R() * TAU, r = reach * R() * 0.5 * U; add({ s: T.plus, x: x + Math.cos(a) * r, y: y + Math.sin(a) * r * SQ, vy: -95 * U, size: (22 + R() * 12) * U, life: 0.8 }); }
    was = now; for (const p of P) { p.age += dt; p.vy += p.g * dt; p.x += p.vx * dt; p.y += p.vy * dt; } P = P.filter(p => p.age < p.life); for (const r of rings) r.t += dt; rings = rings.filter(r => r.t < r.time);
  }

  // 휘두를 방향(왼쪽·오른쪽·위·아래). left: 남은 시간의 비율. 물살처럼 뻗는 화살표
  function arrow(c, S) {
    const { U } = S, d = S.dash === 'left' ? -1 : 1, v = S.dash === 'up' ? -1 : S.dash === 'down' ? 1 : 0, beat = 0.5 + 0.5 * Math.sin(clock * 15), hurry = S.left < 0.35;
    c.save(); c.translate(S.cx - (v ? 235 * U : 0), S.y + (v ? 150 : 98) * U); if (v) c.rotate(v * Math.PI / 2); c.scale(d * U * (v ? 0.80 : 1), U * (v ? 0.95 : 1)); c.lineJoin = 'round';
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

  function over(c, S) {
    step(S); const { x, U } = S, y = S.y, r = S.reach * U, soft = S.soft ? 0.55 : 1; c.save();
    for (const q of rings) { const k = q.t / q.time, e = 1 - (1 - k) ** 2.4, rr = mix(q.r, q.to, e) * q.U; c.globalAlpha = (1 - k) * 0.9 * soft; c.strokeStyle = 'rgb(255,214,92)'; c.lineWidth = Math.max(0.5, q.w * q.U * (1 - k * 0.8)); c.beginPath(); c.ellipse(q.x, q.y, rr, rr * SQ, 0, 0, TAU); c.stroke(); }
    for (const p of P) { const k = p.age / p.life; c.globalAlpha = smooth(0, 0.12, k) * smooth(1, 0.55, k) * (p.glow ? soft : 1); img(c, p.s, p.x, p.y, p.size); }
    if (on.stun > 0) { // 머리 위를 도는 별. 뒤쪽은 작고 흐리게
      const cy = S.fy - 26 * U, rx = r * 0.92, ry = rx * 0.36; c.lineCap = 'round';
      for (let i = 0; i < 3; i++) { const a = clock * 3.6 + i * TAU / 3; for (let m = 0; m < 12; m++) { const b = a - m * 0.12, z = 0.5 + 0.5 * Math.sin(b); c.globalAlpha = on.stun * (1 - m / 12) * mix(0.25, 0.8, z); c.strokeStyle = '#ffd95e'; c.lineWidth = (9 - m * 0.68) * U; c.beginPath(); c.ellipse(x, cy, rx, ry, 0, b - 0.14, b); c.stroke(); } }
      for (const i of [0, 1, 2].sort((p, q) => Math.sin(clock * 3.6 + p * TAU / 3) - Math.sin(clock * 3.6 + q * TAU / 3))) { const a = clock * 3.6 + i * TAU / 3, z = 0.5 + 0.5 * Math.sin(a), s = mix(42, 74, z) * U; c.globalAlpha = on.stun * mix(0.65, 1, z); c.save(); c.translate(x + Math.cos(a) * rx, cy + Math.sin(a) * ry); c.rotate(Math.sin(clock * 5 + i) * 0.35); img(c, T.star, 0, 0, s); c.restore(); }
    }
    c.restore();
  }
  return { over, arrow, prep: () => { T ||= paint(); }, reset() { seen = null; } };
}
