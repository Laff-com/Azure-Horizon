// 낚시 화면의 물보라. 그림 파일 없이 시작할 때 한 번 그려 두고 겹쳐서 씀
// burst: 한 번 크게 튐, wake: 물고기가 내달리는 동안 계속 따라다님, draw: 매 프레임 그리기
export function createSplash() {
  const rnd = (a, b) => a + Math.random() * (b - a), TAU = Math.PI * 2;
  const make = (w, h, f) => { const c = document.createElement('canvas'); c.width = w; c.height = h; f(c.getContext('2d'), w, h); return c; };
  // 솟는 물: 갈래마다 아래는 뭉치고 위로 갈수록 잘게 흩어짐. 푸른 그늘을 먼저 깔고 흰 물을 얹음
  const plume = () => make(256, 256, (g, w, h) => {
    const arms = Array.from({ length: 7 }, (_, i) => ({ a: (i / 6 - 0.5) * 1.5 + rnd(-0.12, 0.12), l: h * rnd(0.5, 0.93) * (1 - Math.abs(i / 6 - 0.5) * 0.7), w: rnd(0.75, 1.25) })), dots = [];
    for (const m of arms) for (let i = 0; i < 260; i++) {
      const u = Math.pow(Math.random(), 1.35), side = (Math.random() + Math.random() - 1) * (15 + 26 * u) * m.w, d = m.l * u, a = m.a * (0.55 + 0.6 * u);
      dots.push([w / 2 + Math.sin(a) * d + side + m.a * 20, h - 10 - Math.cos(a) * d + u * u * 16, Math.max(0.7, (1 - u) * 10 * Math.random() + rnd(0.5, 2.3)), 1 - u * 0.55]);
    }
    for (let i = 0; i < 170; i++) dots.push([w / 2 + (Math.random() + Math.random() - 1) * 92, h - 10 - Math.random() * Math.random() * 30, rnd(3, 11), 0.95]); // 밑동의 거품
    for (const [ox, oy, col, k] of [[2.5, 4, '58,140,150', 0.5], [0, 0, '255,255,255', 0.82]]) for (const [x, y, r, al] of dots) { g.fillStyle = `rgba(${col},${al * k})`; g.beginPath(); g.ellipse(x + ox, y + oy, r, r * 1.15, 0, 0, TAU); g.fill(); }
    g.globalCompositeOperation = 'source-atop';
    for (let i = 0; i < 240; i++) { const m = arms[i % 7], u = Math.pow(Math.random(), 1.1) * 0.75, a = m.a * (0.55 + 0.6 * u) + rnd(-0.09, 0.09); g.fillStyle = i % 3 ? 'rgba(92,178,188,.34)' : 'rgba(255,255,255,.85)'; g.beginPath(); g.ellipse(w / 2 + Math.sin(a) * m.l * u + m.a * 20 + rnd(-16, 16), h - 12 - Math.cos(a) * m.l * u, rnd(1, 3.4), rnd(4, 15), a, 0, TAU); g.fill(); } // 갈래를 따라 흐르는 물결
    const q = g.createLinearGradient(0, h * 0.35, 0, h); q.addColorStop(0, 'rgba(160,225,225,0)'); q.addColorStop(1, 'rgba(120,205,208,.42)'); g.fillStyle = q; g.fillRect(0, 0, w, h);
  });
  // 물 위에 뜬 거품: 흰 덩어리에 구멍을 내어 레이스처럼
  const foam = () => make(256, 256, (g, w) => {
    for (let i = 0; i < 90; i++) { const a = rnd(0, TAU), d = Math.pow(Math.random(), 0.6) * 92; g.fillStyle = `rgba(255,255,255,${rnd(0.35, 0.8)})`; g.beginPath(); g.ellipse(w / 2 + Math.cos(a) * d, w / 2 + Math.sin(a) * d, rnd(6, 21), rnd(5, 16), a, 0, TAU); g.fill(); }
    g.globalCompositeOperation = 'destination-out';
    for (let i = 0; i < 120; i++) { const a = rnd(0, TAU), d = Math.sqrt(Math.random()) * 108; g.fillStyle = `rgba(0,0,0,${rnd(0.5, 1)})`; g.beginPath(); g.ellipse(w / 2 + Math.cos(a) * d, w / 2 + Math.sin(a) * d, rnd(3, 13), rnd(3, 10), rnd(0, 3), 0, TAU); g.fill(); }
  });
  const P = [plume(), plume(), plume(), plume()], F = [foam(), foam(), foam()];
  const plumes = [], foams = [], drops = []; let beat = 0, trail = 0;
  const any = (L) => L[Math.floor(Math.random() * L.length)];
  function up(x, y, w, h, d) { plumes.push({ c: any(P), x, y, w, h, d, t: 0, f: Math.random() < 0.5 ? -1 : 1 }); }
  function spray(x, y, n, k, U, lean = 0) { for (let i = 0; i < n; i++) { const a = rnd(-1, 1); drops.push({ x: x + a * 30 * k * U, y, y0: y + rnd(-3, 9) * U, vx: (a * 190 + lean * 150) * k * U, vy: -rnd(150, 520) * (1 - Math.abs(a) * 0.4) * Math.sqrt(k) * U, r: (1.1 + Math.pow(Math.random(), 3) * 3.4) * U }); } }
  return {
    clear() { plumes.length = foams.length = drops.length = 0; },
    // k: 세기 (1이 보통 크기의 물고기가 튈 때)
    burst(x, y, k, U, low) {
      foams.push({ c: any(F), x, y, r: 105 * k * U, t: 0, d: 1.5 });
      up(x, y + 8 * U, 190 * k * U, 165 * k * U, 0.62 + 0.14 * k); if (k > 0.5) { up(x - 34 * k * U, y + 7 * U, 130 * k * U, 100 * k * U, 0.55); up(x + 36 * k * U, y + 9 * U, 135 * k * U, 92 * k * U, 0.6); }
      spray(x, y, Math.round((low ? 9 : 24) * Math.min(2, k + 0.3)), k, U);
    },
    // e: 힘쓰는 정도 (0~1.6), size: 물고기 크기, dir: 가는 방향. 물속의 몸이 가려지지 않게 거품은 꼬리 뒤에, 튀는 물은 입 앞에만 생김
    wake(x, y, e, size, dir, U, dt, low) {
      if (e < 0.22) return; const k = size * (0.55 + 0.45 * e), hard = Math.max(0, e - 0.55); // hard: 내달리거나 팽팽하게 버틸 때
      trail += dt * (3 + 6 * e); if (trail > 1) { trail %= 1; foams.push({ c: any(F), x: x - dir * rnd(108, 150) * size * U, y: y + rnd(-7, 7) * U, r: rnd(20, 34) * k * U, t: 0, d: rnd(0.8, 1.2), a: Math.min(0.75, 0.28 + 0.45 * hard) }); }
      if (!hard) return; beat += dt * (1.5 + 7 * hard) * (low ? 0.6 : 1); if (beat > 1) { beat %= 1; const s = k * rnd(0.5, 0.95); up(x + dir * rnd(112, 142) * size * U, y + 5 * U, 74 * s * U, 66 * s * U, rnd(0.32, 0.46)); spray(x + dir * 126 * size * U, y, low ? 2 : Math.round(2 + 6 * hard), 0.5 * k, U, -dir); }
    },
    draw(g, dt, U) {
      g.save();
      for (let i = foams.length - 1; i >= 0; i--) { const p = foams[i]; p.t += dt / p.d; if (p.t >= 1) { foams.splice(i, 1); continue; } const r = p.r * (0.55 + 0.75 * Math.sqrt(p.t)); g.globalAlpha = (p.a || 0.82) * Math.pow(1 - p.t, 1.2); g.drawImage(p.c, p.x - r, p.y - r * 0.36, r * 2, r * 0.72); }
      for (let i = plumes.length - 1; i >= 0; i--) {
        const p = plumes[i]; p.t += dt / p.d; if (p.t >= 1) { plumes.splice(i, 1); continue; }
        const rise = Math.sin(Math.PI * Math.pow(Math.min(1, 0.06 + p.t * 0.94), 0.62)), w = p.w * (0.62 + 0.55 * p.t), h = p.h * Math.max(0.05, rise); // 빠르게 솟고 천천히 무너짐
        g.globalAlpha = Math.min(1, (1 - p.t) * 2.2); g.save(); g.translate(p.x, p.y); g.scale(p.f, 1); g.drawImage(p.c, -w / 2, -h * 0.96, w, h); g.restore();
      }
      for (let i = drops.length - 1; i >= 0; i--) {
        const p = drops[i]; p.vy += 1150 * U * dt; p.x += p.vx * dt; p.y += p.vy * dt; if (p.y > p.y0 && p.vy > 0) { drops.splice(i, 1); continue; }
        const st = Math.min(2.4, 1 + Math.hypot(p.vx, p.vy) / (430 * U)), a = Math.atan2(p.vy, p.vx); g.globalAlpha = 0.95;
        g.fillStyle = '#7cc6cc'; g.beginPath(); g.ellipse(p.x + U, p.y + 1.4 * U, p.r * st, p.r, a, 0, TAU); g.fill(); g.fillStyle = '#ffffff'; g.beginPath(); g.ellipse(p.x, p.y, p.r * st * 0.86, p.r * 0.84, a, 0, TAU); g.fill();
      }
      g.restore();
    }
  };
}
