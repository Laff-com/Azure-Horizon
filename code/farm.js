// 양식장: 가두리와 그 안의 물고기(3D), 자라는 시간 계산
import * as THREE from 'three';
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js';
import { FARM } from './quest.js';

const HOUR = 3600000;
// 양식장 만의 크기. 해역 자료(data.js의 MAPS)와 같은 모양
export const FARM_MAP = { id: 'farm', name: '내 양식장', width: 140, height: 130, waterColor: '26b59a', waveAmp: 0.12, dot: '#34d399' };
const SOUTH = FARM_MAP.height / 2 - 14, R = 7;
// 가두리 자리: 여는 순서대로 [x, z]
export const PENS = [[14, -16], [-14, -16], [33, -12], [-33, -12], [36, 22], [-31, 21], [57, 16], [-51, 17]].map(([x, z]) => ({ x, z: SOUTH + z }));
export const PEN_R = R + 1.6;

// ---------- 성장 ----------
// 가두리 한 칸: { id 어종, r 자란 정도(0~1), food 남은 먹이(밀리초), k 자라는 속도, at 마지막으로 계산한 시각 }
// pet: 데리고 다니는 펫, stars: 얻은 펫과 별의 수, eggs: 가진 알, opened: 지금까지 연 알, miss: 가장 드문 펫이 안 나온 알의 수, gift: 첫 알을 선물로 받았는지
export const newFarm = () => ({ v: 2, open: FARM.slots, pens: Array(8).fill(null), beads: 0, clock: 0, week: '', buy: {}, pet: null, stars: {}, eggs: 0, opened: 0, miss: 0, gift: 0 });
// 저장 데이터 불러오기. 예전 방식(보스 치어를 키워 얻던 펫)으로 얻은 펫은 알로 바꾸고, 자라던 치어는 치어 값 30구슬로 돌려줌
export function loadFarm(f, isBoss) {
  const F = { ...newFarm(), ...(f || {}) }; F.stars = { ...F.stars }; F.buy = { ...F.buy }; F.pens = F.pens.map(p => p && { ...p });
  if (f && !(f.v >= 2)) { F.v = 2; F.eggs = (f.pets || []).length; F.pet = null; F.buy = {}; F.pens = F.pens.map(p => { if (!p || !isBoss(p.id)) return p; F.beads += 30; return null; }); delete F.pets; delete F.petDay; }
  return F;
}
// speed: 테스터 모드의 배율. 먹이가 줄어드는 빠르기는 그대로이고 자라는 것만 빨라짐
export function growPen(p, grade, now, speed = 1) {
  const dt = Math.max(0, now - p.at), eat = Math.min(dt, p.food); p.at = now;
  if (!eat) return;
  p.food -= eat; p.r = Math.min(1, p.r + eat * (p.k || 1) * speed / (FARM.hours[grade] * HOUR)); if (p.food < 1) { p.food = 0; p.k = 1; }
}
export const mealsLeft = (p, grade, to, speed = 1) => Math.max(0, Math.ceil((to - p.r) * FARM.hours[grade] / (FARM.meal * speed) - 1e-6));
export function feedPen(p, boost) { p.food = FARM.meal * HOUR; p.k = boost ? FARM.boost : 1; }

// ---------- 3D ----------
export function createFarmScene({ world, camera, loadTex }) {
  const tex = {}, get = (u) => tex[u] ||= loadTex(u);
  let G = null, fishes = [], ring = null, pellets = null, drops = null, mats = null, busy = 0;
  const N = 12, TAU = Math.PI * 2, box = (w, h, d) => new THREE.BoxGeometry(w, h, d).toNonIndexed(), at = (g, x, y, z, ry = 0) => g.applyMatrix4(new THREE.Matrix4().makeRotationY(ry).setPosition(x, y, z));
  const strip = (g) => { for (const k of Object.keys(g.attributes)) if (!['position', 'normal', 'uv'].includes(k)) g.deleteAttribute(k); return g.index ? g.toNonIndexed() : g; };
  function pieces() {   // 가두리 하나를 이루는 조각을 재질별로 합침
    const P = { plank: [], post: [], rope: [], red: [], cream: [] }, sw = 2 * (R + 0.75) * Math.tan(Math.PI / N);
    for (let i = 0; i < N; i++) {
      const a = i / N * TAU, m = (i + 0.5) / N * TAU, b = (i + 1) / N * TAU, s = Math.sin(m), c = Math.cos(m), q = R - 0.75;
      for (let k = 0; k < 3; k++) P.plank.push(at(box(sw - 0.12 - (0.75 - k * 0.52) * 0.5, 0.2, 0.47), s * (R + 0.52 - k * 0.52), 0.42, c * (R + 0.52 - k * 0.52), m));
      if (i % 2 === 0) P[i % 4 ? 'cream' : 'red'].push(at(strip(new THREE.CapsuleGeometry(0.42, 1.5, 3, 8).rotateZ(Math.PI / 2)), s * (R + 1.15), 0.18, c * (R + 1.15), m));
      P.post.push(at(strip(new THREE.CylinderGeometry(0.17, 0.2, 2.3, 7)), Math.sin(a) * q, 1.15, Math.cos(a) * q)); P.rope.push(at(strip(new THREE.SphereGeometry(0.22, 7, 5)), Math.sin(a) * q, 2.32, Math.cos(a) * q));
      const A = new THREE.Vector3(Math.sin(a) * q, 2.1, Math.cos(a) * q), B = new THREE.Vector3(Math.sin(b) * q, 2.1, Math.cos(b) * q), M = A.clone().add(B).multiplyScalar(0.5); M.y -= 0.5;
      P.rope.push(strip(new THREE.TubeGeometry(new THREE.QuadraticBezierCurve3(A, M, B), 6, 0.075, 4)));
    }
    const lock = { rope: [strip(new THREE.TorusGeometry(R, 0.09, 4, 48).rotateX(Math.PI / 2).translate(0, 0.15, 0))], red: [], cream: [] };
    for (let i = 0; i < 10; i++) { const a = i / 10 * TAU; lock[i % 2 ? 'cream' : 'red'].push(at(strip(new THREE.SphereGeometry(0.42, 9, 7)), Math.sin(a) * R, 0.2, Math.cos(a) * R)); }
    const join = (o) => Object.fromEntries(Object.entries(o).map(([k, l]) => [k, mergeGeometries(l)]));
    return [join(P), join(lock)];
  }
  let geo = null;
  function materials(wood) {
    const c = document.createElement('canvas'), x = c.getContext('2d'); c.width = c.height = 512; if (wood?.image) { x.filter = 'brightness(2.1) saturate(.8)'; x.drawImage(wood.image, 0, 0, 512, 512); } else { x.fillStyle = '#b98a5c'; x.fillRect(0, 0, 512, 512); }
    const w = new THREE.CanvasTexture(c); w.colorSpace = THREE.SRGBColorSpace; w.wrapS = w.wrapT = THREE.RepeatWrapping; w.repeat.set(0.9, 0.35); w.anisotropy = 4;
    const L = (col, map = null) => new THREE.MeshLambertMaterial({ color: col, map, emissive: col, emissiveMap: map, emissiveIntensity: 0.34 });
    const n = document.createElement('canvas'), y = n.getContext('2d'); n.width = n.height = 128; y.strokeStyle = 'rgba(236,226,196,.95)'; y.lineWidth = 5; y.beginPath(); for (let i = -128; i < 256; i += 32) { y.moveTo(i, 0); y.lineTo(i + 128, 128); y.moveTo(i + 128, 0); y.lineTo(i, 128); } y.stroke();
    const net = new THREE.CanvasTexture(n); net.wrapS = net.wrapT = THREE.RepeatWrapping; net.repeat.set(26, 1); net.anisotropy = 4;
    return { plank: L(0xe2b98a, w), post: L(0xb98a5c, w), rope: L(0xd9bd84), red: L(0xe0573f), cream: L(0xf3e6c8), net: new THREE.MeshLambertMaterial({ map: net, transparent: true, opacity: 0.62, side: THREE.DoubleSide, depthWrite: false }), pool: new THREE.MeshBasicMaterial({ color: 0x1f8f8a, transparent: true, opacity: 0.42, depthWrite: false }) };
  }
  const flat = new THREE.PlaneGeometry(1, 1).rotateX(-Math.PI / 2), card = new THREE.PlaneGeometry(1, 1), crop = (g, [x, y, w, h]) => { const q = g.clone(), u = q.attributes.uv; for (let i = 0; i < 4; i++) u.setXY(i, (x + u.getX(i) * w) / 1000, 1 - (y + (1 - u.getY(i)) * h) / 1000); return q; };

  // open: 연 칸 수, pens: [{ img, box, r, done }] 또는 null
  async function build(group, open, pens) {
    const token = ++busy, wood = await get('./img/tex/tex_wood.jpg'); if (token !== busy) return;
    mats ||= materials(wood); geo ||= pieces(); G = new THREE.Group(); group.add(G); fishes = [];
    const _m = new THREE.Matrix4(), many = (g, mat, list, y = 0.12, order = 0) => { if (!list.length) return; const m = new THREE.InstancedMesh(g, mat, list.length); list.forEach((p, i) => m.setMatrixAt(i, _m.makeTranslation(p.x, y, p.z))); m.castShadow = m.receiveShadow = !mat.transparent; m.renderOrder = order; m.frustumCulled = false; G.add(m); world.reflect(m); return m; };
    const on = PENS.slice(0, open), off = PENS.slice(open);
    for (const k of ['plank', 'post', 'rope', 'red', 'cream']) many(geo[0][k], mats[k], on);
    for (const k of ['rope', 'red', 'cream']) many(geo[1][k], mats[k], off, 0.1);
    many(new THREE.CylinderGeometry(R - 0.78, R - 0.78, 1.5, 48, 1, true).translate(0, 1.05, 0), mats.net, on, 0.12, 3);
    many(new THREE.CircleGeometry(R - 0.5, 40).rotateX(-Math.PI / 2), mats.pool, on, 0.2, 2);
    ring = new THREE.Group(); ring.visible = false; for (const [w, o] of [[0.16, 0.95], [0.55, 0.28]]) { const m = new THREE.Mesh(new THREE.RingGeometry(R + 2.9 - w, R + 2.9 + w, 80).rotateX(-Math.PI / 2), new THREE.MeshBasicMaterial({ color: 0xffd447, transparent: true, opacity: o, depthWrite: false })); m.renderOrder = 3; ring.add(m); } G.add(ring);
    const dots = (n, size, col) => { const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.BufferAttribute(new Float32Array(n * 3).fill(-99), 3)); const p = new THREE.Points(g, new THREE.PointsMaterial({ color: col, size, transparent: true, opacity: 0.95, depthWrite: false })); p.frustumCulled = false; p.renderOrder = 6; p.userData.v = []; G.add(p); return p; };
    drops = dots(90, 0.42, 0xf4fdff); pellets = dots(60, 0.5, 0x9a6335);
    PENS.forEach((p, i) => setFish(i, pens[i]));
  }
  async function setFish(i, f) {
    const old = fishes[i]; if (old) { old.shade.removeFromParent(); old.jump.removeFromParent(); fishes[i] = null; }
    if (!f || !G) return; const token = busy, map = await get(f.img); if (!map || token !== busy) return;
    const p = PENS[i], aspect = f.box[3] / f.box[2], shade = new THREE.Mesh(crop(flat, f.box), new THREE.MeshBasicMaterial({ map, color: 0x0c2f3d, transparent: true, opacity: 0.9, depthWrite: false, toneMapped: false, alphaTest: 0.02 })), jump = new THREE.Mesh(crop(card, f.box), new THREE.MeshBasicMaterial({ map, transparent: true, depthWrite: false, side: THREE.DoubleSide, alphaTest: 0.05 }));
    shade.renderOrder = 3; jump.renderOrder = 6; jump.visible = false; G.add(shade, jump); fishes[i] = { ...f, p, aspect, shade, jump, a: i * 1.7, wait: 1 + i * 0.6, t: 0 };
  }
  // 자란 정도가 바뀌면 크기만 고침
  function setGrow(i, r, done, hungry) { const f = fishes[i]; if (f) Object.assign(f, { r, done, hungry }); }
  function burst(P, x, z, n, up, spread, y = 0.3) { for (let i = 0; i < n; i++) { P.userData.v.push({ x: x + (Math.random() - 0.5) * spread, y, z: z + (Math.random() - 0.5) * spread, vx: (Math.random() - 0.5) * spread * 1.6, vy: up * (0.5 + Math.random() * 0.7), vz: (Math.random() - 0.5) * spread * 1.6 }); if (P.userData.v.length > P.geometry.attributes.position.count) P.userData.v.shift(); } }
  function flow(P, dt) { const A = P.geometry.attributes.position, V = P.userData.v; for (const v of V) { v.vy -= 13 * dt; v.x += v.vx * dt; v.y += v.vy * dt; v.z += v.vz * dt; } P.userData.v = V.filter(v => v.y > 0.1); for (let i = 0; i < A.count; i++) { const v = P.userData.v[i]; A.setXYZ(i, v?.x ?? 0, v?.y ?? -99, v?.z ?? 0); } A.needsUpdate = true; }
  const feedFx = (i) => pellets && burst(pellets, PENS[i].x, PENS[i].z, 16, 5.5, 3.4, 2.4);
  function update(dt, t, night) {
    if (!G?.parent) return; for (const k of ['plank', 'post', 'rope', 'red', 'cream']) mats[k].emissiveIntensity = 0.34 * (1 - 0.75 * night);
    for (const f of fishes) { if (!f) continue;
      const L = 3 + 5 * f.r, v = f.hungry ? 0.16 : 0.42, rad = 3.6 - 1.7 * f.r; f.a += v * dt; const x = f.p.x + Math.sin(f.a) * rad, z = f.p.z + Math.cos(f.a) * rad;
      f.shade.position.set(x, 0.27, z); f.shade.rotation.y = f.a + Math.PI; f.shade.scale.set(L, 1, L * f.aspect); f.shade.visible = !f.jump.visible;
      if (!f.done) { f.jump.visible = false; continue; } // 다 자라면 이따금 물 위로 뛰어오름
      f.wait -= dt; if (f.wait > 0) continue; if (!f.jump.visible) { f.jump.visible = true; f.t = 0; burst(drops, f.p.x - 2.4, f.p.z, 14, 6, 1.6); }
      f.t += dt / 1.15; if (f.t >= 1) { f.jump.visible = false; f.wait = 2.6 + Math.random() * 2.8; burst(drops, f.p.x + 2.4, f.p.z, 20, 7.5, 2); continue; }
      const s = Math.sin(f.t * Math.PI), W = 3.6 + 1.6 * f.r, right = new THREE.Vector3(1, 0, 0).applyQuaternion(camera.quaternion), k = (0.5 - f.t) * 4.8; // 왼쪽을 보는 그림이라 오른쪽에서 왼쪽으로
      f.jump.position.set(f.p.x + right.x * k, 0.2 + s * 4.4, f.p.z + right.z * k); f.jump.quaternion.copy(camera.quaternion); f.jump.rotateZ(-Math.cos(f.t * Math.PI) * 0.85); f.jump.scale.set(W, W * f.aspect, 1); f.jump.material.color.copy(world.tint.value);
    }
    if (ring.visible) { const s = 1 + 0.018 * Math.sin(t * 4); ring.scale.set(s, 1, s); }
    flow(drops, dt); flow(pellets, dt);
  }
  function mark(i, col) { if (!ring) return; ring.visible = i >= 0; if (i < 0) return; ring.position.set(PENS[i].x, 0.3, PENS[i].z); ring.children.forEach(m => m.material.color.setHex(col)); }
  const clear = () => { busy++; G = null; fishes = []; ring = null; drops = pellets = null; };
  return { build, setFish, setGrow, update, mark, feedFx, clear };
}

// ---------- 펫: 항해할 때 배 옆에서 헤엄치다 이따금 뛰어오름 ----------
export function createPet({ scene, world, camera, loadTex }) {
  const flat = new THREE.PlaneGeometry(1, 1).rotateX(-Math.PI / 2), card = new THREE.PlaneGeometry(1, 1), crop = (g, [x, y, w, h]) => { const q = g.clone(), u = q.attributes.uv; for (let i = 0; i < 4; i++) u.setXY(i, (x + u.getX(i) * w) / 1000, 1 - (y + (1 - u.getY(i)) * h) / 1000); return q; };
  const G = new THREE.Group(); G.visible = false; scene.add(G); let key = '', shade = null, jump = null, aspect = 1, t = 0, wait = 2, px = 0, pz = 0, first = true;
  const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.BufferAttribute(new Float32Array(72).fill(-99), 3)); const drops = new THREE.Points(g, new THREE.PointsMaterial({ color: 0xf4fdff, size: 0.34, transparent: true, opacity: 0.95, depthWrite: false })); drops.frustumCulled = false; drops.renderOrder = 6; G.add(drops); let V = [];
  const splash = (x, z, n) => { for (let i = 0; i < n; i++) V.push({ x: x + (Math.random() - 0.5), y: 0.3, z: z + (Math.random() - 0.5), vx: (Math.random() - 0.5) * 3, vy: 3 + Math.random() * 4, vz: (Math.random() - 0.5) * 3 }); V = V.slice(-24); };
  async function set(f) {   // f: { id, img, box } 또는 null
    if ((f?.id || '') === key) return; key = f?.id || ''; shade?.removeFromParent(); jump?.removeFromParent(); shade = jump = null; if (!f) return;
    const map = await loadTex(f.img); if (!map || key !== f.id) return; aspect = f.box[3] / f.box[2];
    shade = new THREE.Mesh(crop(flat, f.box), new THREE.MeshBasicMaterial({ map, color: 0x8fc3cb, transparent: true, opacity: 0.74, depthWrite: false, toneMapped: false, alphaTest: 0.02 })); jump = new THREE.Mesh(crop(card, f.box), new THREE.MeshBasicMaterial({ map, transparent: true, depthWrite: false, side: THREE.DoubleSide, alphaTest: 0.05 }));
    shade.renderOrder = 3; jump.renderOrder = 7; jump.visible = false; G.add(shade, jump);
  }
  function update(dt, time, boat, on) {
    G.visible = on && !!shade; if (!G.visible) { first = true; return; }
    const fx = Math.sin(boat.angle), fz = -Math.cos(boat.angle), side = boat.len * 0.36 + 3.4, tx = boat.x + fz * side + fx * 2.5, tz = boat.z - fx * side + fz * 2.5, k = first ? 1 : Math.min(1, dt * 2.2); first = false; px += (tx - px) * k; pz += (tz - pz) * k;
    const W = 3.6, sway = Math.sin(time * 1.6) * 0.5; shade.position.set(px + fz * sway, 0.22 + world.wave(px, pz, time), pz - fx * sway); shade.rotation.y = -boat.angle - Math.PI / 2 + Math.sin(time * 2.4) * 0.12; shade.scale.set(W, 1, W * aspect); shade.visible = !jump.visible;
    wait -= dt; if (wait <= 0 && !jump.visible) { jump.visible = true; t = 0; splash(px, pz, 10); }
    if (jump.visible) { t += dt / 1.05; if (t >= 1) { jump.visible = false; wait = 3.2 + Math.random() * 3; splash(px, pz, 14); }
      const right = new THREE.Vector3(1, 0, 0).applyQuaternion(camera.quaternion), a = (0.5 - t) * 3.2; jump.position.set(px + right.x * a, 0.2 + Math.sin(t * Math.PI) * 3.4, pz + right.z * a); jump.quaternion.copy(camera.quaternion); jump.rotateZ(-Math.cos(t * Math.PI) * 0.85); jump.scale.set(W, W * aspect, 1); jump.material.color.copy(world.tint.value); }
    for (const v of V) { v.vy -= 12 * dt; v.x += v.vx * dt; v.y += v.vy * dt; v.z += v.vz * dt; } V = V.filter(v => v.y > 0.05); const A = g.attributes.position; for (let i = 0; i < A.count; i++) { const v = V[i]; A.setXYZ(i, v?.x ?? 0, v?.y ?? -99, v?.z ?? 0); } A.needsUpdate = true;
  }
  return { set, update };
}
