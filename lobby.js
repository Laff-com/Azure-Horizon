// 로비의 3D 장면과, 캐릭터가 착용하는 악세서리
import * as THREE from 'three';
import { LOBBY_Z } from './world.js';
import { setLamps, paintMaterial, P } from './paint.js';

const DECK_Y = 1.62, CAPTAIN_H = 3.0, FOV = 30;
const ACC_CATS = ['gloves', 'necklaces', 'watches'];
// 부두 그림: 정해진 자리에서 본 한 장을 바닥 · 난간 · 소품으로 나눠, 실제 깊이의 판에 되비춤 → 시점이 조금 움직여도 입체로 보임
// cam·tgt·fov: 그림의 시점, floor·back·props: 그림에서 잘라 온 세로 범위, planes: 소품마다 [왼쪽, 오른쪽, 위, 아래, 깊이], lamps: 등불 유리의 자리
const PIER = {
  W: 2688, H: 1512, cam: [0.0636, 3.62886, 8.35], tgt: [0.0, 3.04, 0.0], fov: 33.6, floor: [1000, 1512], back: [250, 1064], props: [660, 1176], backZ: -2.3,
  planes: [[125, 400, 824, 1154, -0.338], [443, 710, 775, 1110, -1.085], [750, 1083, 680, 1174, -0.056], [1704, 1896, 1004, 1132, -0.736], [2052, 2480, 665, 1137, -0.665], [2518, 2691, 826, 1159, -0.326]],
  lamps: [[525, 436], [2175, 436]]
};

export function createLobby({ scene, camera, world, assets, getGLB, rigCaptain, rigU, getBounds, getCaptain, getEquippedAcc, getGear, getMapId }) {
  // ---------- 악세서리 입히기 (로비와 배 위의 선장이 함께 사용) ----------
  const texs = {}, tl = new THREE.TextureLoader();
  const loadTex = (url, flip) => texs[url] ||= assets.getCandidates(url).reduce((p, u) => p.then(t => t || tl.loadAsync(u).catch(() => null)), Promise.resolve(null)).then(t => {
    if (t) { t.colorSpace = THREE.SRGBColorSpace; t.flipY = !!flip; t.anisotropy = 8; } return t; });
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
      m.castShadow = true; rigCaptain(m, { ...R, glow: it.tier === 3 ? 1 : 0, ink: 0.9 });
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
    makeRoot(cap).then(root => { if (!root || heroId !== cap.id) return; hero.clear(); hero.add(root); heroRoot = root; dress(root); });
  }
  // 발밑이 원점, 키가 CAPTAIN_H인 선장 하나를 새로 만듦
  async function makeRoot(cap) {
    const g = await getGLB(cap.img.replace(/\.png$/, '.glb')); if (!g) return null;
    const root = g.scene.clone(true); root.userData = {}; root.position.set(0, 0, 0); root.rotation.set(0, 0, 0); root.scale.setScalar(1); root.updateMatrixWorld(true);
    [...root.children].forEach(c => { if (c.isGroup && c.children.every(x => x.isMesh && x.userData.cat)) c.removeFromParent(); }); // 배 위 선장이 입은 악세서리는 빼고 복제
    const inks = []; root.traverse(o => o.userData.ink && inks.push(o)); inks.forEach(o => o.removeFromParent());
    const box = new THREE.Box3().setFromObject(root), dim = box.getSize(new THREE.Vector3()), c = box.getCenter(new THREE.Vector3()), k = CAPTAIN_H / dim.y;
    root.userData.rig = { id: cap.id, mid: c, half: dim.y / 2 };
    root.traverse(o => { if (o.isMesh && !o.userData.ink) { o.castShadow = true; rigCaptain(o, root.userData.rig); } });
    root.scale.setScalar(k); root.position.set(-c.x * k, -box.min.y * k, -c.z * k); return root;
  }

  // ---------- 그림 부두 ----------
  const guide = new THREE.PerspectiveCamera(PIER.fov, PIER.W / PIER.H, 0.1, 100); guide.position.set(...PIER.cam); guide.lookAt(...PIER.tgt); guide.updateMatrixWorld();
  const uOrg = { value: new THREE.Vector3() }, uGuide = { value: new THREE.Matrix4().multiplyMatrices(guide.projectionMatrix, guide.matrixWorldInverse) }, uNight = { value: 0 };
  // 그림의 점(px, py)이 깊이 z의 판에서 놓이는 자리 (갑판 기준 높이)
  const at = (px, py, z) => { const d = new THREE.Vector3(px / PIER.W * 2 - 1, 1 - py / PIER.H * 2, 0.5).unproject(guide).sub(guide.position), k = (z - guide.position.z) / d.z; return [guide.position.x + d.x * k, guide.position.y + d.y * k - DECK_Y]; };
  const pier = new THREE.Group(); pier.visible = false; stage.add(pier); let pierOk = false;
  const glass = PIER.lamps.map(([x, y]) => `max(0., 1. - length((q - vec2(${(x / PIER.W).toFixed(5)}, ${(1 - y / PIER.H).toFixed(5)}))*vec2(${(PIER.W / 34).toFixed(2)}, ${(PIER.H / 52).toFixed(2)})))`).join(' + ');
  function pierMat(tex, [y0, y1], floor) {
    const lo = 1 - y1 / PIER.H, hi = 1 - y0 / PIER.H;
    return paintMaterial({
      map: tex, transparent: true, rim: 0, soft: 1, low: 1, fog: false, fragKey: 'pier' + (floor ? 'F' : '') + lo.toFixed(4), uniforms: { uOrg, uGuide, uNight },
      fragHead: 'uniform vec3 uOrg; uniform mat4 uGuide; uniform float uNight;\n',
      mapFrag: `vec3 lp = vPW - uOrg; ${floor ? 'if (lp.z > 3.02) lp.z = 6.04 - lp.z;' : ''}
        vec4 g = uGuide*vec4(lp,1.); vec2 q = g.xy/g.w*.5 + .5; vec2 st = vec2(q.x, (q.y - ${lo.toFixed(5)})/${(hi - lo).toFixed(5)});
        st.x = abs(mod(st.x + 1., 2.) - 1.); if (st.y < 0. || st.y > 1.) discard; // 아주 넓은 화면에서는 그림을 좌우로 뒤집어 이음
        diffuseColor *= texture2D(map, st); if (diffuseColor.a < .004) discard;`,
      frag: floor ? '' : `{ float gl = ${glass}, w = min(diffuseColor.r, diffuseColor.b); outgoingLight = mix(outgoingLight, vec3(1.35,.86,.40)*(.55+.6*w), smoothstep(0.,.35,gl)*smoothstep(.10,.30,w)*uNight); }`
    });
  }
  const pierPlane = (w, h, x, y, z, mat, order) => { const m = new THREE.Mesh(new THREE.PlaneGeometry(w, h), mat); m.position.set(x, y, z); m.renderOrder = order; pier.add(m); return m; };
  Promise.all(['floor', 'back', 'props'].map(k => loadTex(`./lobby/lobby_${k}.webp`, true))).then(([f, b, p]) => {
    if (!f || !b || !p) return; // 그림이 없으면 기존 3D 부두를 그대로 씀
    const fm = pierPlane(24, 12, 0, 0, 3.1, pierMat(f, PIER.floor, true), 10); fm.rotation.x = -Math.PI / 2;
    const quad = ([x0, x1, y0, y1], z, mat, order) => { const [l, t] = at(x0, y0, z), [r, bt] = at(x1, y1, z); return pierPlane(r - l, t - bt, (l + r) / 2, (t + bt) / 2, z, mat, order); };
    quad([-PIER.W * 0.5, PIER.W * 1.5, ...PIER.back], PIER.backZ, pierMat(b, PIER.back), 13);
    const pm = pierMat(p, PIER.props); PIER.planes.forEach(([x0, x1, y0, y1, z]) => quad([x0, x1, y0, y1], z, pm, 14));
    pierOk = true; pier.visible = true; if (on) world.showLobby(false);
  });
  // 사람 발밑: 넓고 옅은 그림자와 발에 붙는 짙은 그림자, 햇빛 그림자
  const sunShade = new THREE.Mesh(new THREE.PlaneGeometry(16, 9), new THREE.ShadowMaterial({ color: 0x1c1208, opacity: 0.42, fog: false })); sunShade.rotation.x = -Math.PI / 2; sunShade.position.set(0, 0.006, 1.6); sunShade.receiveShadow = true; sunShade.renderOrder = 11; stage.add(sunShade);
  // 등불 불빛
  const glowTex = (() => { const c = document.createElement('canvas'), g = c.getContext('2d'); c.width = c.height = 128; const d = g.createRadialGradient(64, 64, 0, 64, 64, 64); d.addColorStop(0, 'rgba(255,255,255,1)'); d.addColorStop(0.16, 'rgba(255,255,255,.52)'); d.addColorStop(0.42, 'rgba(255,255,255,.16)'); d.addColorStop(1, 'rgba(255,255,255,0)'); g.fillStyle = d; g.fillRect(0, 0, 128, 128); return new THREE.CanvasTexture(c); })();
  const lampAt = PIER.lamps.map(([x, y]) => at(x, y, PIER.backZ)), halos = lampAt.map(([x, y]) => [[1.5, 0.95], [5.2, 0.42]].map(([s, k]) => { const m = new THREE.Mesh(new THREE.PlaneGeometry(s, s), new THREE.MeshBasicMaterial({ map: glowTex, color: 0xffa54a, transparent: true, depthWrite: false, fog: false, blending: THREE.AdditiveBlending, opacity: 0 })); m.position.set(x, y, PIER.backZ + 0.1); m.renderOrder = 15; m.userData.k = k; stage.add(m); return m; })).flat();

  // 거치대의 낚싯대, 그 앞 바닥에 나란히 세운 릴과 낚싯줄: 강화한 모습 그대로 보여 줌
  const mkPlane = (order) => { const m = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), paintMaterial({ map: glowTex, transparent: true, rim: 0, low: 1, fog: false })); m.renderOrder = order; m.visible = false; stage.add(m); return m; };
  const show = { rods: mkPlane(18), reels: mkPlane(20), lines: mkPlane(21) }, shown = {}, cvTex = new Map();
  const texOf = c => { if (!cvTex.has(c)) { const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 8; cvTex.set(c, t); if (cvTex.size > 80) { const [k, v] = cvTex.entries().next().value; v.dispose(); cvTex.delete(k); } } return cvTex.get(c); };
  // 바닥에 놓인 느낌을 주는 그림자
  const shTex = (() => { const c = document.createElement('canvas'), g = c.getContext('2d'); c.width = c.height = 64; const d = g.createRadialGradient(32, 32, 4, 32, 32, 32); d.addColorStop(0, 'rgba(20,12,6,.75)'); d.addColorStop(0.55, 'rgba(20,12,6,.38)'); d.addColorStop(1, 'rgba(20,12,6,0)'); g.fillStyle = d; g.fillRect(0, 0, 64, 64); return new THREE.CanvasTexture(c); })();
  const STAND = { reels: { x: -1.57, z: 0.42, s: 0.80 }, lines: { x: -0.90, z: 0.50, s: 0.72 } }; // 바닥에 세우는 자리와 크기
  const shadow = Object.fromEntries(Object.entries(STAND).map(([k, p]) => { const m = new THREE.Mesh(new THREE.PlaneGeometry(p.s * 0.95, p.s * 0.42), new THREE.MeshBasicMaterial({ map: shTex, transparent: true, depthWrite: false })); m.rotation.x = -Math.PI / 2; m.position.set(p.x, 0.015, p.z + 0.02); m.renderOrder = 15; m.visible = false; stage.add(m); return [k, m]; }));
  const feet = [[0, 0.30, 1.9, 0.80, 0.55], [-0.19, 0.34, 0.62, 0.40, 0.85], [0.19, 0.34, 0.62, 0.40, 0.85]].map(([x, z, w, d, a]) => { const m = new THREE.Mesh(new THREE.PlaneGeometry(w, d), new THREE.MeshBasicMaterial({ map: shTex, transparent: true, depthWrite: false, opacity: a, fog: false })); m.rotation.x = -Math.PI / 2; m.position.set(x, 0.008, z); m.renderOrder = 12; stage.add(m); return m; });
  const aura = { color: P.uLampC.value[2], power: 0 };
  function refreshGear() {
    for (const cat of ['rods', 'reels', 'lines']) {
      const G = getGear(cat), m = show[cat]; if (!G) { m.visible = false; continue; }
      if (shown[cat] === G.c) continue; shown[cat] = G.c;
      m.material.map = texOf(G.c); m.material.needsUpdate = !m.userData.init; m.userData.init = true; m.visible = true;
      if (cat === 'rods') { const L = 2.95 * G.c.width / (G.c.width - G.pad * 2); m.scale.set(L, L * G.c.height / G.c.width, 1); m.rotation.z = Math.PI / 2; m.position.set(-1.50, 1.62, -0.36); }
      else { const p = STAND[cat]; m.scale.setScalar(p.s); m.position.set(p.x, p.s * (0.5 - G.foot) - 0.01, p.z); shadow[cat].visible = true; }
    }
    const L = getGear('light'); aura.color.set(L.color); aura.power = L.power;
  }

  function setOn(v) {
    on = v; stage.visible = v; world.showLobby(v && !pierOk);
    if (!v) { world.calmPier(0, false); setLamps([]); return; }
    stage.position.set(0, DECK_Y, getBounds().southZ - LOBBY_Z); uOrg.value.set(0, 0, stage.position.z); setCaptain(); refreshGear(); place(0, true);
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
    const fov = Math.max(26, Math.min(FOV, 2 * Math.atan(0.572 / camera.aspect) * 180 / Math.PI)); // 아주 넓은 화면에서는 조금 당겨 그림 끝이 덜 보이게
    if (Math.abs(camera.fov - fov) > 0.01) { camera.fov = fov; camera.updateProjectionMatrix(); }
  }
  // 장비 창에 보여 줄 작은 무대: 그림 부두 위의 선장을 해역 그림 앞에 세우고, 낮 빛으로 그림
  const pScene = new THREE.Scene(), pCam = new THREE.PerspectiveCamera(28.5, 0.86, 0.1, 80), pStage = new THREE.Group(), pHero = new THREE.Group(); pScene.add(pStage); pStage.add(pHero);
  let pRoot = null, pId = '', pMap = '', pPier = false; const pSave = new THREE.Color(), pReg = new THREE.Color();
  pScene.background = new THREE.Color(0x5f94b4);
  function prepPortrait() {
    const cap = getCaptain(), map = getMapId?.() || 'lake';
    if (pId !== cap.id) { pId = cap.id; makeRoot(cap).then(r => { if (!r || pId !== cap.id) return; pHero.clear(); pHero.add(r); pRoot = r; }); }
    if (pRoot) dress(pRoot);
    if (pierOk && !pPier) { pPier = true; [...pier.children, ...feet].forEach(m => pStage.add(m.clone())); }
    if (pMap !== map) { pMap = map; const no = ['lake', 'river', 'coral', 'cobalt', 'tempest', 'volcano', 'aurora'].indexOf(map) + 1; loadTex(`./assets/maps/map_${no}.png`, true).then(t => { if (!t || pMap !== map) return;
      const c = document.createElement('canvas'), g = c.getContext('2d'), im = t.image; c.width = 640; c.height = 744; const s = c.height / im.height * 1.12; g.filter = 'blur(5px) saturate(1.05)'; g.drawImage(im, (c.width - im.width * s) / 2, -c.height * 0.10, im.width * s, im.height * s); pScene.background?.dispose?.(); const q = new THREE.CanvasTexture(c); q.colorSpace = THREE.SRGBColorSpace; pScene.background = q; }); }
    return !!pRoot;
  }
  function portrait(renderer, W, H, yaw) {
    if (!prepPortrait()) return false;
    pStage.position.copy(stage.position); pHero.rotation.y = yaw; pCam.aspect = W / H; pCam.updateProjectionMatrix(); pCam.position.set(0, stage.position.y + 1.86, stage.position.z + 8.3); pCam.lookAt(0, stage.position.y + 1.50, stage.position.z);
    const night = uNight.value, pr = renderer.getPixelRatio(), full = renderer.getSize(new THREE.Vector2()), lampW = P.uLampP.value.map(v => v.w);
    pSave.copy(P.uTint.value); pReg.copy(P.uReg.value); P.uTint.value.setRGB(1, 1, 1); P.uReg.value.setRGB(1, 1, 1); uNight.value = 0; P.uLampP.value.forEach(v => { v.w = 0; });
    renderer.setViewport(0, 0, W / pr, H / pr); renderer.setScissor(0, 0, W / pr, H / pr); renderer.setScissorTest(true); renderer.render(pScene, pCam); renderer.setScissorTest(false); renderer.setViewport(0, 0, full.x, full.y);
    P.uTint.value.copy(pSave); P.uReg.value.copy(pReg); uNight.value = night; P.uLampP.value.forEach((v, i) => { v.w = lampW[i]; });
    return true;
  }
  let tick = 0;
  function update(dt, t, dark) {   // dark: 0 낮 ~ 1 밤
    if (!on) return;
    place(t); tick += dt; if (tick > 0.09) { tick = 0; refreshGear(); }
    world.calmPier(stage.position.z, true); // 폭풍이 쳐도 부두 둘레의 파도는 갑판 아래에 머묾
    const fl = i => 1 + Math.sin(t * 7 + i * 2) * 0.05 + Math.sin(t * 13.7 + i) * 0.03, z = stage.position.z; uNight.value = Math.min(1, dark * 1.8);
    halos.forEach((m, i) => { m.material.opacity = m.userData.k * uNight.value * fl(i >> 1); });
    setLamps([...lampAt.map(([x, y], i) => [x, DECK_Y + y, z + PIER.backZ + 0.35, uNight.value * 0.95 * fl(i)]), [-1.2, DECK_Y + 1.2, z + 0.75, aura.power * 0.055 * (0.8 + 0.2 * Math.sin(t * 3)) * (0.5 + 0.7 * dark)]]);
    sunShade.material.opacity = 0.44 * (1 - 0.6 * dark);
  }
  return { setOn, update, dress, setCaptain, refreshGear, parkBoat, portrait, prepPortrait, get on() { return on; }, get hero() { return heroRoot; } };
}
