// 로비의 3D 장면과, 캐릭터가 착용하는 악세서리
import * as THREE from 'three';
import { LOBBY_Z } from './world.js';

const DECK_Y = 1.62, CAPTAIN_H = 3.0, FOV = 30;
const ACC_CATS = ['gloves', 'necklaces', 'watches'];

export function createLobby({ scene, camera, world, assets, getGLB, rigCaptain, rigU, getBounds, getCaptain, getEquippedAcc, getGear }) {
  // ---------- 악세서리 입히기 (로비와 배 위의 선장이 함께 사용) ----------
  const texs = {}, tl = new THREE.TextureLoader();
  const loadTex = url => texs[url] ||= assets.getCandidates(url).reduce((p, u) => p.then(t => t || tl.loadAsync(u).catch(() => null)), Promise.resolve(null)).then(t => {
    if (t) { t.colorSpace = THREE.SRGBColorSpace; t.flipY = false; t.anisotropy = 8; } return t; });
  // root: 캐릭터 GLB의 최상위 (userData.rig = { id, mid, half })
  async function dress(root) {
    const R = root?.userData.rig; if (!R) return;
    const want = ACC_CATS.map(c => getEquippedAcc(c)).filter(Boolean), key = want.map(w => w.id).join() || '-';
    if (root.userData.dressed === key) return;
    root.userData.dressed = key;
    const parts = await Promise.all(want.map(async it => {
      const base = `./acc/${R.id.replace('char_', '')}_${it.model}`, [g, t] = await Promise.all([getGLB(base + '.glb'), loadTex(base + '.jpg')]);
      let src = null; g?.scene.traverse(o => { if (o.isMesh) src = o; });
      if (!src || !t) return null;
      const m = new THREE.Mesh(src.geometry, new THREE.MeshStandardMaterial({ map: t, roughness: 0.62, metalness: 0.05, side: THREE.DoubleSide }));
      m.castShadow = true; rigCaptain(m, { ...R, glow: it.tier === 3 ? 1 : 0 });
      m.userData.cat = it.cat; return m;
    }));
    if (root.userData.dressed !== key) return; // 불러오는 사이 다른 것을 착용함
    root.userData.acc?.removeFromParent();
    const g = root.userData.acc = new THREE.Group(); parts.forEach(p => p && g.add(p)); root.add(g);
  }

  // ---------- 로비 장면 ----------
  const stage = new THREE.Group(); scene.add(stage);
  const hero = new THREE.Group(); hero.position.set(0, 0, 0.25); stage.add(hero);
  let heroRoot = null, heroId = '', on = false;
  function setCaptain() {
    const cap = getCaptain(); if (heroId === cap.id) { dress(heroRoot); return; }
    heroId = cap.id;
    getGLB(cap.img.replace(/\.png$/, '.glb')).then(g => {
      if (!g || heroId !== cap.id) return;
      const root = g.scene.clone(true); root.userData = {}; root.position.set(0, 0, 0); root.rotation.set(0, 0, 0); root.scale.setScalar(1); root.updateMatrixWorld(true);
      [...root.children].forEach(c => { if (c.isGroup && c.children.every(x => x.isMesh && x.userData.cat)) c.removeFromParent(); }); // 배 위 선장이 입은 악세서리는 빼고 복제
      const box = new THREE.Box3().setFromObject(root), dim = box.getSize(new THREE.Vector3()), c = box.getCenter(new THREE.Vector3()), k = CAPTAIN_H / dim.y;
      root.userData.rig = { id: cap.id, mid: c, half: dim.y / 2 };
      root.traverse(o => { if (o.isMesh) { o.material = o.material.clone(); o.material.userData = {}; o.castShadow = true; rigCaptain(o, root.userData.rig); } });
      root.scale.setScalar(k); root.position.set(-c.x * k, -box.min.y * k, -c.z * k);
      hero.clear(); hero.add(root); heroRoot = root; dress(root);
    });
  }

  // 거치대의 낚싯대, 그 앞 바닥에 나란히 세운 릴과 낚싯줄: 강화한 모습 그대로 보여 줌
  const mkPlane = (order) => { const m = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), new THREE.MeshBasicMaterial({ transparent: true, depthWrite: false, fog: false })); m.renderOrder = order; m.visible = false; stage.add(m); return m; };
  const show = { rods: mkPlane(3), reels: mkPlane(5), lines: mkPlane(6) }, shown = {}, cvTex = new Map();
  const texOf = c => { if (!cvTex.has(c)) { const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 8; cvTex.set(c, t); if (cvTex.size > 80) { const [k, v] = cvTex.entries().next().value; v.dispose(); cvTex.delete(k); } } return cvTex.get(c); };
  // 바닥에 놓인 느낌을 주는 그림자
  const shTex = (() => { const c = document.createElement('canvas'), g = c.getContext('2d'); c.width = c.height = 64; const d = g.createRadialGradient(32, 32, 4, 32, 32, 32); d.addColorStop(0, 'rgba(20,12,6,.75)'); d.addColorStop(0.55, 'rgba(20,12,6,.38)'); d.addColorStop(1, 'rgba(20,12,6,0)'); g.fillStyle = d; g.fillRect(0, 0, 64, 64); return new THREE.CanvasTexture(c); })();
  const STAND = { reels: { x: -1.57, z: 0.42, s: 0.80 }, lines: { x: -0.90, z: 0.50, s: 0.72 } }; // 바닥에 세우는 자리와 크기
  const shadow = Object.fromEntries(Object.entries(STAND).map(([k, p]) => { const m = new THREE.Mesh(new THREE.PlaneGeometry(p.s * 0.95, p.s * 0.42), new THREE.MeshBasicMaterial({ map: shTex, transparent: true, depthWrite: false })); m.rotation.x = -Math.PI / 2; m.position.set(p.x, 0.015, p.z + 0.02); m.renderOrder = 4; m.visible = false; stage.add(m); return [k, m]; }));
  const auraL = new THREE.PointLight(0xffffff, 0, 5, 1.6); auraL.position.set(-1.35, 1.4, 0.35); stage.add(auraL);
  function refreshGear() {
    for (const cat of ['rods', 'reels', 'lines']) {
      const G = getGear(cat), m = show[cat]; if (!G) { m.visible = false; continue; }
      if (shown[cat] === G.c) continue; shown[cat] = G.c;
      m.material.map = texOf(G.c); m.material.needsUpdate = !m.userData.init; m.userData.init = true; m.visible = true;
      if (cat === 'rods') { const L = 2.95 * G.c.width / (G.c.width - G.pad * 2); m.scale.set(L, L * G.c.height / G.c.width, 1); m.rotation.z = Math.PI / 2; m.position.set(-1.50, 1.62, -0.36); }
      else { const p = STAND[cat]; m.scale.setScalar(p.s); m.position.set(p.x, p.s * (0.5 - G.foot) - 0.01, p.z); shadow[cat].visible = true; }
    }
    const L = getGear('light'); auraL.color.set(L.color); auraL.userData.i = L.power;
  }

  // 얼굴이 어두워지지 않게 비추는 빛과 등불
  const key = new THREE.PointLight(0xfff0dc, 0, 16, 1.7); key.position.set(-1.6, 3.4, 5.4); stage.add(key);
  const lamps = [-3.42, 3.42].map(x => { const l = new THREE.PointLight(0xffc36b, 0, 9, 1.8); l.position.set(x, 2.6, -1.7); stage.add(l); return l; });

  function setOn(v) {
    on = v; stage.visible = v; world.showLobby(v);
    if (!v) return;
    stage.position.set(0, DECK_Y, getBounds().southZ - LOBBY_Z); setCaptain(); refreshGear(); place(0, true);
  }
  // 배는 난간 너머에 비스듬히. 큰 배일수록 멀리
  function parkBoat(boat, tier) {
    const z = 9.5 + tier * 0.95; boat.x = (z + 8.35) * 0.155; boat.z = getBounds().southZ - LOBBY_Z - z; boat.angle = Math.PI + 0.85; boat.speed = 0; boat.turnVel = 0;
  }
  const look = new THREE.Vector3(), ptr = { x: 0, y: 0, sx: 0, sy: 0 };
  window.addEventListener('pointermove', e => { ptr.x = e.clientX / innerWidth - 0.5; ptr.y = e.clientY / innerHeight - 0.5; });
  function place(t, snap) {
    const z = getBounds().southZ - LOBBY_Z, k = snap ? 1 : 0.05;
    ptr.sx += (ptr.x - ptr.sx) * k; ptr.sy += (ptr.y - ptr.sy) * k;
    camera.position.set(ptr.sx * 0.7 + Math.sin(t * 0.32) * 0.10, DECK_Y + 2.02 - ptr.sy * 0.25 + Math.sin(t * 0.45) * 0.03, z + 8.35 * Math.max(1, 1.74 / camera.aspect)); // 좁은 화면에서는 뒤로 물러남
    look.set(0, DECK_Y + 1.42, z); camera.lookAt(look);
    if (camera.fov !== FOV) { camera.fov = FOV; camera.updateProjectionMatrix(); }
  }
  let tick = 0;
  function update(dt, t, dark) {   // dark: 0 낮 ~ 1 밤
    if (!on) return;
    place(t); tick += dt; if (tick > 0.09) { tick = 0; refreshGear(); }
    for (const m of Object.values(show)) m.material.color.copy(world.tint.value).multiplyScalar(1.02);
    auraL.intensity = (auraL.userData.i || 0) * (0.8 + 0.2 * Math.sin(t * 3)) * (0.6 + 0.6 * dark);
    key.intensity = 40 + 10 * dark; lamps.forEach((l, i) => { l.intensity = dark * (10 + Math.sin(t * 7 + i * 2) * 0.8); });
  }
  return { setOn, update, dress, setCaptain, refreshGear, parkBoat, get on() { return on; }, get hero() { return heroRoot; } };
}
