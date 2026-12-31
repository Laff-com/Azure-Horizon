// 로비의 3D 장면과, 캐릭터가 착용하는 악세서리
import * as THREE from 'three';
import { LOBBY_Z } from './world.js';
import { setLamps, paintMaterial, P } from './paint.js';

const DECK_Y = 1.62, CAPTAIN_H = 3.0, FOV = 30;
const ACC_CATS = ['earrings', 'necklaces', 'bracelets'];
// 부두 그림: 정해진 자리에서 본 한 장을 바닥 · 난간 · 소품으로 나눠, 실제 깊이의 판에 되비춤 → 시점이 조금 움직여도 입체로 보임
// cam·tgt·fov: 그림의 시점, floor·back·props: 그림에서 잘라 온 세로 범위, planes: 소품마다 [왼쪽, 오른쪽, 위, 아래, 깊이], lamps: 등불 유리의 자리
const PIER = {
  W: 2688, H: 1512, cam: [0.0636, 3.62886, 8.35], tgt: [0.0, 3.04, 0.0], fov: 33.6, floor: [1000, 1512], back: [250, 1064], props: [660, 1176], backZ: -2.3,
  planes: [[125, 400, 824, 1154, -0.338], [443, 710, 775, 1110, -1.085], [750, 1083, 680, 1174, -0.056], [1704, 1896, 1004, 1132, -0.736], [2052, 2480, 665, 1137, -0.665], [2518, 2691, 826, 1159, -0.326]],
  lamps: [[525, 436], [2175, 436]]
};

// 2D 선장: char 폴더의 char_이름_full.webp(전신)와 _blink.webp(눈 감은 조각). 그림이 없으면 3D 모델을 씀
// w·h: 그림 크기, tall: 키, foot: 두 발 가운데의 x, feet: 발마다 [바닥에 닿는 x, y, 폭], eye: 눈 조각의 자리, still: 흔들리지 않는 [얼굴 x, 다리 x], wear: 장신구 조각(acc/이름_종류_번호.webp)의 왼쪽 위 (종류마다)
// 항해 화면의 뒷모습: char_이름_back.webp. 3D 모델(char_이름.glb)을 불러오지 못했을 때만 씀. 값의 뜻은 CAP2D와 같음
const BACK2D = {
  char_sera: { w: 336, h: 724, tall: 3.45, foot: 143, feet: [[84, 711, 40], [203, 711, 40]], still: [146, 143] },
  char_kai: { w: 474, h: 724, tall: 3.60, foot: 236, feet: [[164, 723, 40], [308, 723, 40]], still: [236, 236] },
  char_rose: { w: 440, h: 724, tall: 3.45, foot: 219, feet: [[173, 722, 36], [265, 723, 36]], still: [219, 219] },
  char_ren: { w: 477, h: 724, tall: 3.62, foot: 238, feet: [[163, 722, 40], [313, 722, 40]], still: [238, 238] }
};
const CAP2D = {
  char_sera: { w: 783, h: 1503, tall: 3.04, foot: 400, feet: [[300, 1470, 110], [478, 1497, 140]], eye: [320, 117, 433, 181], still: [388, 395], wear: { earring: [420, 154], necklace: [384, 248], bracelet: [616, 658] } },
  char_kai: { w: 556, h: 1543, tall: 3.20, foot: 262, feet: [[108, 1535, 100], [380, 1520, 130]], eye: [220, 140, 339, 185], still: [280, 262], wear: { earring: [332, 178], necklace: [249, 269], bracelet: [78, 725] } },
  char_rose: { w: 563, h: 1533, tall: 3.06, foot: 283, feet: [[139, 1526, 84], [410, 1503, 130]], eye: [238, 147, 362, 179], still: [300, 285], wear: { earring: [220, 180], necklace: [259, 264], bracelet: [493, 689] } },
  char_ren: { w: 585, h: 1534, tall: 3.24, foot: 284, feet: [[130, 1525, 95], [412, 1502, 140]], eye: [300, 119, 391, 173], still: [347, 287], wear: { earring: [251, 165], necklace: [250, 265], bracelet: [154, 647] } }
};

export function createLobby({ scene, camera, world, assets, getGLB, rigCaptain, rigU, getBounds, getCaptain, getEquippedAcc, getGear, getMapId }) {
  // ---------- 악세서리 입히기 (로비와 배 위의 선장이 함께 사용) ----------
  const texs = {}, tl = new THREE.TextureLoader();
  const loadTex = (url, flip) => texs[url] ||= assets.getCandidates(url).reduce((p, u) => p.then(t => t || tl.loadAsync(u).catch(() => null)), Promise.resolve(null)).then(t => {
    if (t) { t.colorSpace = THREE.SRGBColorSpace; t.flipY = !!flip; t.anisotropy = 8; } return t; });
  // 그림 한 조각을 선장의 키에 맞춘 판으로 만듦. 숨쉬기, 머리카락과 옷자락의 흔들림은 정점으로 움직임
  const U2 = D => D.tall / D.h, BASE = D => Math.max(...D.feet.map(f => f[1]));
  // 로비의 선장(과 펫)이 받는 빛. 어두운 해역이나 밤에도 얼굴과 옷이 잘 보이도록 밝기를 지키고, 그 바다의 색은 살짝만 묻어나게 함
  const heroTint = { value: new THREE.Color(1, 1, 1) }, HERO_LIGHT = { uTint: heroTint, uReg: { value: new THREE.Color(1, 1, 1) } };
  function lightHero() {
    const a = P.uTint.value, b = P.uReg.value, c = ['r', 'g', 'b'].map(k => a[k] * b[k]), L = Math.max(0.02, c[0] * 0.3 + c[1] * 0.59 + c[2] * 0.11), k = L >= 1 ? 1 : 1 - (1 - L) * 0.13; // k: 밝기
    heroTint.value.setRGB(...c.map(v => Math.min(1.12, (1 + (v / L - 1) * 0.28) * Math.min(1.05, k))));
  }
  function part2D(D, tex, [x0, y0, x1, y1], order, glow, own) {
    const k = U2(D), w = (x1 - x0) * k, h = (y1 - y0) * k, big = h > 1, g = new THREE.PlaneGeometry(w, h, big ? 24 : 4, big ? 60 : 4);
    g.translate(((x0 + x1) / 2 - D.foot) * k, (BASE(D) - (y0 + y1) / 2) * k, 0);
    const m = new THREE.Mesh(g, paintMaterial({
      map: tex, transparent: true, rim: 0, low: 1, fog: false, side: THREE.DoubleSide,
      rig: { key: 'cap2', uniforms: { uT: rigU.uT, uStill: { value: new THREE.Vector2(...D.still.map(x => (x - D.foot) * k)) } }, head: 'uniform float uT; uniform vec2 uStill;\n', body: `
        { float x = transformed.x, y = transformed.y, up = smoothstep(1.2, 2.6, y);
          float hair = smoothstep(.15, .42, abs(x - uStill.x)) * smoothstep(1.75, 2.05, y) * (1. - smoothstep(2.45, 2.85, y));
          float coat = smoothstep(.20, .62, abs(x - uStill.y)) * smoothstep(.40, .62, y) * (1. - smoothstep(.95, 1.75, y));
          transformed.x += (sin(uT*1.5 + y*2.4 + x) * .030 + sin(uT*2.9 + y*4.) * .010) * coat + (sin(uT*1.7 + y*3.2) * .016 + sin(uT*3.1 + y*5.) * .005) * hair + sin(uT*.8) * .010 * up;
          transformed.y += sin(uT*1.9) * .009 * up + sin(uT*1.5 + x*3.) * .010 * coat; }` },
      ...(glow ? { fragKey: 'glow2', uniforms: { uT: rigU.uT, ...HERO_LIGHT }, fragHead: 'uniform float uT;\n', frag: 'outgoingLight += vec3(.08,.30,.95)*smoothstep(.10,.42,diffuseColor.b - max(diffuseColor.r, diffuseColor.g*.75))*(.45+.25*sin(uT*2.2));' } : own ? { uniforms: HERO_LIGHT } : {})
    }));
    m.renderOrder = order; m.frustumCulled = false; return m;
  }
  async function make2D(cap) {
    const D = CAP2D[cap.id], t = D && await loadTex(`./img/char/${cap.id}_full.webp`, true); if (!t) return null;
    const root = new THREE.Group(), body = part2D(D, t, [0, 0, D.w, D.h], 19, false, true); root.add(body); root.userData = { two: D, id: cap.id };
    body.castShadow = true; body.customDepthMaterial = new THREE.MeshDepthMaterial({ depthPacking: THREE.RGBADepthPacking, map: t, alphaTest: 0.5, side: THREE.DoubleSide });
    const lid = await loadTex(`./img/char/${cap.id}_blink.webp`, true);
    if (lid) { root.userData.lid = part2D(D, lid, D.eye, 19.2, false, true); root.userData.lid.visible = false; root.add(root.userData.lid); }
    return root;
  }
  // 배 위에 세울 뒷모습
  async function makeBack(cap) {
    const D = BACK2D[cap.id], t = D && await loadTex(`./img/char/${cap.id}_back.webp`, true); if (!t) return null;
    const root = new THREE.Group(), body = part2D(D, t, [0, 0, D.w, D.h], 6); root.add(body); body.castShadow = true;
    body.customDepthMaterial = new THREE.MeshDepthMaterial({ depthPacking: THREE.RGBADepthPacking, map: t, alphaTest: 0.5, side: THREE.DoubleSide });
    world.reflect(root); return root;
  }
  async function dress2D(root) {
    const { two: D, id } = root.userData, want = ACC_CATS.map(c => getEquippedAcc(c)).filter(it => it && D.wear[it.model.split('_')[0]]), key = want.map(w => w.id).join() || '-';
    if (root.userData.dressed === key) return;
    root.userData.dressed = key;
    const g = new THREE.Group();
    await Promise.all(want.map(async it => {
      const t = await loadTex(`./img/acc/${id.replace('char_', '')}_${it.model}.webp`, true), [x, y] = D.wear[it.model.split('_')[0]]; if (!t) return;
      g.add(part2D(D, t, [x, y, x + t.image.width, y + t.image.height], 19.1, it.tier === 3, true));
    }));
    if (root.userData.dressed !== key) return;
    root.userData.acc?.removeFromParent(); root.userData.acc = g; root.add(g);
  }
  // 가끔 눈을 깜빡임 (가끔은 두 번)
  let lidAt = 0, lidNext = 2;
  function blink(...roots) {
    const t = performance.now() / 1000; if (t > lidNext) { lidAt = t; lidNext = t + (Math.random() < 0.18 ? 0.30 : 2.4 + Math.random() * 3.6); }
    for (const r of roots) if (r?.userData.lid) r.userData.lid.visible = t - lidAt < 0.13;
  }

  // 악세서리는 부두의 2D 그림에만 입힘 (항해 화면에서는 뒷모습이라 보이지 않음)
  async function dress(root) { if (root?.userData.two) return dress2D(root); }

  // ---------- 로비 장면 ----------
  const stage = new THREE.Group(); scene.add(stage);
  const hero = new THREE.Group(); hero.position.set(0, 0, 0.25); stage.add(hero);
  let heroRoot = null, heroId = '', on = false;
  function setCaptain() {
    const cap = getCaptain(); if (heroId === cap.id) { dress(heroRoot); return; }
    heroId = cap.id;
    makeRoot(cap).then(root => { if (!root || heroId !== cap.id) return; hero.clear(); hero.add(root); heroRoot = root; layFeet(feet, root); dress(root); });
  }
  // 발밑이 원점, 키가 CAPTAIN_H인 선장 하나를 새로 만듦
  async function makeRoot(cap) {
    const two = await make2D(cap); if (two) return two;
    const g = await getGLB(cap.img.replace(/\.png$/, '.glb')); if (!g) return null;
    const root = g.scene.clone(true); root.userData = {}; root.position.set(0, 0, 0); root.rotation.set(0, 0, 0); root.scale.setScalar(1); root.updateMatrixWorld(true);
    const inks = []; root.traverse(o => o.userData.ink && inks.push(o)); inks.forEach(o => o.removeFromParent());
    const box = new THREE.Box3().setFromObject(root), dim = box.getSize(new THREE.Vector3()), c = box.getCenter(new THREE.Vector3()), k = CAPTAIN_H / dim.y;
    root.userData.rig = { id: cap.id, mid: c, half: dim.y / 2 };
    root.traverse(o => { if (o.isMesh && !o.userData.ink) { o.castShadow = true; rigCaptain(o, root.userData.rig); } });
    root.scale.setScalar(k); root.position.set(-c.x * k, -box.min.y * k, -c.z * k); return root;
  }

  // 펫: 선장 곁에 물방울을 타고 떠 있음
  let petBox = null, petKey = ''; const petAt = [1.22, 2.16, 0.55];
  async function setPet(f, load) {
    if ((f?.id || '') === petKey) return; petKey = f?.id || ''; petBox?.removeFromParent(); petBox = null; if (!f) return; const map = await load(f.img); if (!map || petKey !== f.id) return;
    const g = new THREE.PlaneGeometry(1, 1), u = g.attributes.uv, [x, y, w, h] = f.box; for (let i = 0; i < 4; i++) u.setXY(i, (x + u.getX(i) * w) / 1000, 1 - (y + (1 - u.getY(i)) * h) / 1000);
    const S = 0.80, k = S / Math.max(w, h), fish = new THREE.Mesh(g, new THREE.MeshBasicMaterial({ map, transparent: true, fog: false, depthWrite: false })); fish.scale.set(w * k, h * k, 1); fish.renderOrder = 23;
    const c = document.createElement('canvas'), q = c.getContext('2d'); c.width = c.height = 256; const d = q.createRadialGradient(128, 128, 70, 128, 128, 124); d.addColorStop(0, 'rgba(190,240,255,.10)'); d.addColorStop(0.72, 'rgba(190,240,255,.20)'); d.addColorStop(0.94, 'rgba(235,252,255,.72)'); d.addColorStop(1, 'rgba(235,252,255,0)'); q.fillStyle = d; q.beginPath(); q.arc(128, 128, 126, 0, 7); q.fill();
    q.fillStyle = 'rgba(255,255,255,.85)'; q.beginPath(); q.ellipse(84, 66, 24, 12, -0.7, 0, 7); q.fill(); q.beginPath(); q.arc(190, 186, 7, 0, 7); q.fill(); const bt = new THREE.CanvasTexture(c); bt.colorSpace = THREE.SRGBColorSpace;
    const bub = new THREE.Mesh(new THREE.PlaneGeometry(S * 1.34, S * 1.34), new THREE.MeshBasicMaterial({ map: bt, transparent: true, fog: false, depthWrite: false })); bub.renderOrder = 24; petBox = new THREE.Group(); petBox.add(fish, bub); petBox.position.set(...petAt); stage.add(petBox);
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
  Promise.all(['floor', 'back', 'props'].map(k => loadTex(`./img/lobby/lobby_${k}.webp`, true))).then(([f, b, p]) => {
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
  // 그림 속 두 발의 자리에 맞춰 그림자를 놓음. 그림에서 높이 있는 발은 더 뒤에 있는 발
  function layFeet(list, root) {
    const D = root.userData.two; if (!D || !list.length) return; const k = U2(D), b = BASE(D), [a, ...two] = list, z = D.feet.map(f => 0.30 - (b - f[1]) * k / 0.24);
    a.position.x = 0.02; a.position.z = (z[0] + z[1]) / 2 + 0.02;
    two.forEach((m, i) => { m.position.x = (D.feet[i][0] - D.foot) * k; m.position.z = z[i]; m.scale.set(D.feet[i][2] * k * 2.1 / 0.62, 0.8, 1); });
  }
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
  let pRoot = null, pFeet = [], pId = '', pMap = '', pPier = false; const pSave = new THREE.Color(), pReg = new THREE.Color();
  pScene.background = new THREE.Color(0x5f94b4);
  function prepPortrait() {
    const cap = getCaptain(), map = getMapId?.() || 'lake';
    if (pId !== cap.id) { pId = cap.id; makeRoot(cap).then(r => { if (!r || pId !== cap.id) return; pHero.clear(); pHero.add(r); pRoot = r; layFeet(pFeet, r); }); }
    if (pRoot) dress(pRoot);
    if (pierOk && !pPier) { pPier = true; pier.children.forEach(m => pStage.add(m.clone())); pFeet = feet.map(m => m.clone()); pStage.add(...pFeet); if (pRoot) layFeet(pFeet, pRoot); }
    if (pMap !== map) { pMap = map; const no = ['lake', 'river', 'coral', 'cobalt', 'tempest', 'volcano', 'aurora'].indexOf(map) + 1; loadTex(`./img/map/map_${no}.png`, true).then(t => { if (!t || pMap !== map) return;
      const c = document.createElement('canvas'), g = c.getContext('2d'), im = t.image; c.width = 640; c.height = 744; const s = c.height / im.height * 1.12; g.filter = 'blur(5px) saturate(1.05)'; g.drawImage(im, (c.width - im.width * s) / 2, -c.height * 0.10, im.width * s, im.height * s); pScene.background?.dispose?.(); const q = new THREE.CanvasTexture(c); q.colorSpace = THREE.SRGBColorSpace; pScene.background = q; }); }
    return !!pRoot;
  }
  function portrait(renderer, W, H, yaw) {
    if (!prepPortrait()) return false;
    pStage.position.copy(stage.position); pHero.rotation.y = pRoot.userData.two ? Math.max(-0.30, Math.min(0.30, yaw * 0.35)) : yaw; blink(pRoot); pCam.aspect = W / H; pCam.updateProjectionMatrix(); pCam.position.set(0, stage.position.y + 1.86, stage.position.z + 8.3); pCam.lookAt(0, stage.position.y + 1.50, stage.position.z);
    const night = uNight.value, pr = renderer.getPixelRatio(), full = renderer.getSize(new THREE.Vector2()), lampW = P.uLampP.value.map(v => v.w);
    const hSave = heroTint.value.clone(); heroTint.value.setRGB(1, 1, 1);
    pSave.copy(P.uTint.value); pReg.copy(P.uReg.value); P.uTint.value.setRGB(1, 1, 1); P.uReg.value.setRGB(1, 1, 1); uNight.value = 0; P.uLampP.value.forEach(v => { v.w = 0; });
    renderer.setViewport(0, 0, W / pr, H / pr); renderer.setScissor(0, 0, W / pr, H / pr); renderer.setScissorTest(true); renderer.render(pScene, pCam); renderer.setScissorTest(false); renderer.setViewport(0, 0, full.x, full.y);
    heroTint.value.copy(hSave); P.uTint.value.copy(pSave); P.uReg.value.copy(pReg); uNight.value = night; P.uLampP.value.forEach((v, i) => { v.w = lampW[i]; });
    return true;
  }
  let tick = 0;
  function update(dt, t, dark) {   // dark: 0 낮 ~ 1 밤
    if (!on) return;
    blink(heroRoot); place(t); if (petBox) { petBox.position.y = petAt[1] + Math.sin(t * 1.3) * 0.07; petBox.children[0].rotation.z = Math.sin(t * 1.7) * 0.06; petBox.children.forEach(m => m.material.color.copy(heroTint.value)); } lightHero(); tick += dt; if (tick > 0.09) { tick = 0; refreshGear(); }
    world.calmPier(stage.position.z, true); // 폭풍이 쳐도 부두 둘레의 파도는 갑판 아래에 머묾
    const fl = i => 1 + Math.sin(t * 7 + i * 2) * 0.05 + Math.sin(t * 13.7 + i) * 0.03, z = stage.position.z; uNight.value = Math.min(1, dark * 1.8);
    halos.forEach((m, i) => { m.material.opacity = m.userData.k * uNight.value * fl(i >> 1); });
    setLamps([...lampAt.map(([x, y], i) => [x, DECK_Y + y, z + PIER.backZ + 0.35, uNight.value * 0.95 * fl(i)]), [-1.2, DECK_Y + 1.2, z + 0.75, aura.power * 0.055 * (0.8 + 0.2 * Math.sin(t * 3)) * (0.5 + 0.7 * dark)]]);
    sunShade.material.opacity = 0.44 * (1 - 0.6 * dark);
  }
  return { setOn, update, dress, setCaptain, setPet, makeBack, refreshGear, parkBoat, portrait, prepPortrait, get on() { return on; }, get hero() { return heroRoot; } };
}
