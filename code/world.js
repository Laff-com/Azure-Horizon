// 3D 바다 세계: 하늘 · 물 · 먼 배경 그림 · 섬과 구조물 · 날씨
// index.html 이 createWorld() 하나만 불러서 씀
import * as THREE from 'three';
import { paintMaterial, addInk } from './paint.js';

// ---------------------------------------------------------------------------
// 해역별 설정
//   pics: 먼 섬 그림(a)  n=개수 w=너비   landmark: 랜드마크 그림(b) w=너비 x=좌우 far=북쪽 끝에서의 거리
//   tex: 바위와 땅에 입힐 무늬 (tex 폴더)  stone·turf: 바위·땅 물들임  hill: 섬 높이  shore: 땅 무늬가 시작되는 물 위 높이  cover: 바위 위를 덮는 정도
//   cloud: 잔잔할 때 구름 양 (0~1)       weather: [잔잔, 거친, 폭풍] 날씨
// ---------------------------------------------------------------------------
const RAIN = (n, bolt = 0, tint) => ({ kind: 'rain', n, bolt, tint });
const CALM = {}, SPRAY = { kind: 'spray', n: 0.75 };
const LAKE = { no: 1, pics: { n: 9, w: 420 }, landmark: { w: 92, x: -34, far: 62 }, cloud: 0.42, tex: ['cliff', 'meadow'], stone: 0xfff6e6, turf: 0xe9f2c6, hill: 0.55, shore: 0.5, cover: 0.12, weather: [CALM, SPRAY, RAIN(1, 1)] };
const REGIONS = {
  lake: LAKE, farm: LAKE, // farm: 양식장은 호수의 풍경을 빌려 씀
  river: { no: 2, pics: { n: 9, w: 400 }, landmark: { w: 128, x: 0, far: 84 }, cloud: 0.48, tex: ['cliff', 'meadow'], stone: 0xffffff, turf: 0xd9e6b4, hill: 1.05, shore: 1.3, weather: [CALM, SPRAY, RAIN(1, 1)] },
  coral: { no: 3, pics: { n: 6, w: 430 }, landmark: { w: 150, x: 62, far: 105 }, cloud: 0.4, tex: ['cliff', 'sand'], stone: 0xffecd0, turf: 0xfff4e0, hill: 0.42, shore: 0, cover: 0.42, weather: [CALM, SPRAY, RAIN(1, 1)] },
  cobalt: { no: 4, pics: { n: 5, w: 470 }, landmark: { w: 165, x: -78, far: 150 }, cloud: 0.44, tex: ['rock', 'grass'], stone: 0xffffff, turf: 0xd5e0a8, hill: 1, shore: 1.3, weather: [CALM, SPRAY, RAIN(1, 1)] },
  tempest: { no: 5, pics: { n: 7, w: 520 }, dim: 0.62, landmark: { w: 215, x: 70, far: 160 }, cloud: 0.74, tex: ['storm', 'meadow'], stone: 0xe6f0f4, turf: 0x7d8c78, hill: 1.1, shore: 1.6, weather: [RAIN(0.16), RAIN(0.5, 0.45), RAIN(1, 1.4)] },
  volcano: { no: 6, pics: { n: 7, w: 560 }, landmark: { w: 520, x: -40, far: 210 }, cloud: 0.66, tex: ['lava', 'ash'], stone: 0xffffff, turf: 0x63544e, hill: 1.05, shore: 1.6, weather: [CALM, { kind: 'ash', n: 0.8 }, { kind: 'ember', n: 1, bolt: 1.1, tint: 0xff5a3c }] },
  aurora: { no: 7, pics: { n: 8, w: 600 }, landmark: { w: 210, x: 0, far: 150 }, cloud: 0.3, tex: ['ice', 'snow'], stone: 0xf0f4ff, turf: 0xe2eeff, hill: 0.95, shore: 0.8, cover: 0.2, weather: [CALM, { kind: 'snow', n: 0.7 }, { kind: 'blizzard', n: 1 }] }
};
// 무늬별 밝기 맞춤. rock: [배율 r,g,b]  ground: [파일, 배율, 채도, 평균 초록값]
const ROCK_TEX = { rock: [4.25, 4.05, 3.85], cliff: [4.5, 4.7, 5.2], storm: [4.6, 4.7, 4.9], lava: [5.6, 5.4, 5.4], ice: [1.5, 1.45, 1.42] };
const GROUND_TEX = { grass: ['grass', 1, 1, 0.30], meadow: ['meadow', 1.75, 1, 0.15], sand: ['sand', 1.4, 1, 0.574], ash: ['sand', 0.8, 0.12, 0.574], snow: ['sand', 1.45, 0, 0.574] };
// 따로 파일로 둔 모델. k=크기 y=높이 옮김 gain=밝기  tex: 함께 쓰는 그림  glow: 밤에 빛나는 곳
//   ship·wreck·lighthouse 는 Meshy(CC BY 4.0)로 만든 모델 → 설정 창의 출처 표시를 지우지 말 것
const EXTRA = {
  lighthouse: { k: 7.4, y: 7.0, gain: 1.9, glow: 1 }, ship: { k: 8.95, y: 4.75, gain: 1.55 }, wreck: { k: 9.6, y: 1.9, gain: 2.2 },
  hut: { k: 1, y: 0, gain: 1.9, tex: 'img/tex/tex_harbor.jpg', glow: 2 }, buoy: { k: 0.76, y: 0.12, gain: 2.4, tex: 'img/tex/tex_harbor.jpg' },
  pillar: { k: 1, y: 0, gain: 1.9, tex: 'img/tex/tex_ruin.jpg', glow: 3 }, pillar_b: { k: 1, y: 0, gain: 1.9, tex: 'img/tex/tex_ruin.jpg', glow: 3 },
  // 식물. leaf: 투명한 잎이 있는 모델  sway: 바람에 흔들리는 정도  hues: 색을 돌려 쓸 수 있음
  tree: { k: 1, y: 0, gain: 2.9, tex: 'img/plant/plant_tree.png', leaf: 1, sway: 1 }, pine: { k: 1, y: 0, gain: 3.0, tex: 'img/plant/plant_pine.png', leaf: 1, sway: 0.7 }, snowpine: { k: 1, y: 0, gain: 1.8, tex: 'img/plant/plant_snowpine.png', leaf: 1, sway: 0.5 },
  palm: { k: 1.05, y: 0, gain: 2.1, tex: 'img/plant/plant_palm.png', leaf: 1, sway: 1.6 }, reed: { k: 1, y: 0, gain: 2.1, tex: 'img/plant/plant_reed.png', leaf: 1, sway: 5 }, coral: { k: 1.25, y: 0, gain: 2.3, tex: 'img/plant/plant_coral.jpg', hues: 1 },
  lily: { k: 0.95, y: 0.12, gain: 1.8, tex: 'img/plant/plant_lily.png', leaf: 1 }
};
// 품질 단계: px=화면 해상도 배율 상한, shadow=그림자 지도 크기(0=끔), drops=비·눈 양, mirror=물에 비친 모습의 해상도 배율(없으면 끔)
export const QUALITY = {
  high: { label: '높음', px: 2, detail: 2, shadow: 1536, drops: 1, mirror: 0.4, note: '물에 비친 모습까지 모두 표시 · 끊기면 낮추세요' },
  mid: { label: '보통', px: 1.25, detail: 1, shadow: 1024, drops: 0.6, note: '물에 비친 모습을 끄고 해상도를 조금 낮춤' },
  low: { label: '낮음', px: 0.7, detail: 0, shadow: 0, drops: 0.35, note: '그림자도 끄고 가장 가볍게' }
};

function seeded(seed) { let s = seed * 9301 + 49297; return () => { s = (s * 1664525 + 1013904223) >>> 0; return s / 4294967296; }; }

// 물결(RG) · 거품 그물(B) · 구름(A)을 한 장에 담은 이음매 없는 무늬
function makeNoiseTexture() {
  const N = 256, rnd = seeded(7), px = new Uint8Array(N * N * 4), gx = new Float32Array(N * N), gy = new Float32Array(N * N);
  for (let w = 0; w < 46; w++) {
    const a = rnd() * 6.283, k = 2 + Math.pow(rnd(), 1.6) * 15, kx = Math.round(Math.cos(a) * k), ky = Math.round(Math.sin(a) * k), len = Math.hypot(kx, ky) || 1, ph = rnd() * 6.283;
    const tab = new Float32Array(N); for (let i = 0; i < N; i++) tab[i] = Math.cos(i / N * 6.28318 + ph) / Math.pow(len, 0.35);
    for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) { const c = tab[(kx * x + ky * y) & 255], i = y * N + x; gx[i] += c * kx / len; gy[i] += c * ky / len; }
  }
  let mg = 0; for (let i = 0; i < N * N; i++) mg = Math.max(mg, Math.abs(gx[i]), Math.abs(gy[i]));
  const G = 10, pt = Array.from({ length: G * G }, () => [rnd(), rnd()]);
  const cl = new Float32Array(N * N); let lo = 9, hi = -9;
  for (let o = 0, f = 4, am = 1; o < 6; o++, f *= 2, am *= 0.52) {
    const g = Float32Array.from({ length: f * f }, rnd);
    for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) {
      const u = x / N * f, v = y / N * f, x0 = u | 0, y0 = v | 0, a = u - x0, b = v - y0, s = a * a * (3 - 2 * a), t = b * b * (3 - 2 * b), x1 = (x0 + 1) % f, y1 = (y0 + 1) % f;
      cl[y * N + x] += am * ((g[y0 * f + x0] * (1 - s) + g[y0 * f + x1] * s) * (1 - t) + (g[y1 * f + x0] * (1 - s) + g[y1 * f + x1] * s) * t);
    }
  }
  for (const v of cl) { lo = Math.min(lo, v); hi = Math.max(hi, v); }
  for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) {
    const i = y * N + x, u = x / N * G, v = y / N * G, cx = u | 0, cy = v | 0; let d1 = 9, d2 = 9;
    for (let j = -1; j < 2; j++) for (let k = -1; k < 2; k++) {
      const p = pt[((cy + j + G) % G) * G + (cx + k + G) % G], d = Math.hypot(cx + k + p[0] - u, cy + j + p[1] - v);
      if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) d2 = d;
    }
    px[i * 4] = 128 + gx[i] / mg * 127; px[i * 4 + 1] = 128 + gy[i] / mg * 127; px[i * 4 + 2] = Math.min(255, (d2 - d1) * 300); px[i * 4 + 3] = (cl[i] - lo) / (hi - lo) * 255;
  }
  const t = new THREE.DataTexture(px, N, N); t.wrapS = t.wrapT = THREE.RepeatWrapping; t.magFilter = THREE.LinearFilter; t.minFilter = THREE.LinearMipmapLinearFilter; t.generateMipmaps = true; t.anisotropy = 4; t.needsUpdate = true;
  return t;
}

// 물결 높이: 셰이더와 자바스크립트가 같은 식을 써야 배가 물 위에 정확히 떠 있음
export const WAVE = 'uniform float t, amp, chop; uniform vec3 calm; float ck(vec2 p){ return 1.-calm.z*(1.-smoothstep(16.,74.,distance(p,calm.xy))); } float wave(vec2 p){ return (sin(p.x*.07+t*1.7)*.55 + cos(p.y*.06+t*1.4)*.45 + sin((p.x*.8+p.y*.6)*.13+t*2.2)*.30*chop) * amp*ck(p); }';
// 잔물결의 기울기 n과, 그만큼 꺾여 보이는 물고기 그림 F. 바다와 가려진 물고기의 실루엣(fish3d.js)이 같은 식을 써야 둘이 어긋나지 않음. w: 수면의 자리, p: w.xz, cp: 화면 자리, at: 화면 자리를 그림 T의 자리로 바꿈
export const RIPPLE = `float d = length(cameraPosition-w), near = exp(-d*.016), mid = exp(-d*.0045);
        vec4 a = texture2D(noise, p*.0062 + t*vec2(.006,.004)), b = texture2D(noise, p*.021 + t*vec2(-.011,.009)), c3 = texture2D(noise, p*.068 + t*vec2(.026,-.021)), c4 = vec4(.5);
        #if Q > 1
        c4 = texture2D(noise, p.yx*.173 + t*vec2(-.045,.038));
        #endif
        vec2 s = (a.xy-.5)*.14 + (b.xy-.5)*.27*mid + (c3.xy-.5)*.30*(.3*mid+.7*near) + (c4.yx-.5)*.36*near; s *= .85 + .50*chop;
        float A = amp*ck(p); vec2 big = A*vec2(.0385*cos(p.x*.07+t*1.7), -.027*sin(p.y*.06+t*1.4)) + A*.30*chop*.13*cos((p.x*.8+p.y*.6)*.13+t*2.2)*vec2(.8,.6);
        vec3 n = normalize(vec3(-big.x-s.x, 1., -big.y-s.y));`;
export const swim = (T, at = (q) => q) => `vec2 q = cp.xy/cp.w*.5+.5 + n.xz*vec2(.034,-.050)*(.30+.70*near), e = swimB*vec2(1., 1.7); vec4 F = texture2D(${T}, ${at('q')})*.28 + (texture2D(${T}, ${at('q+e')}) + texture2D(${T}, ${at('q-e')}) + texture2D(${T}, ${at('q+vec2(e.x,-e.y)')}) + texture2D(${T}, ${at('q+vec2(-e.x,e.y)')}))*.18;`;

// 낚시할 때 시야를 가리는 것들의 [꼭대기 높이, 반지름, 작은 것인지] (크기 1일 때). 연잎·갈대·산호·부표처럼 작은 것은 낚시 방향을 고를 때는 빼고 실루엣에 맡김
const TALL = { tree: [7.9, 3.4], pine: [9.9, 2.8], snowpine: [9.9, 2.8], palm: [9.1, 3.8], cliff_a: [11.5, 3.3], cliff_b: [9.8, 3.6], cliff_c: [2.7, 3.8], basalt: [8.9, 3.1], crystal: [5.3, 2.2], pillar: [13.7, 3.2], pillar_b: [9, 3.3], ship: [10.8, 6.5], wreck: [6.6, 8.5], ribs: [12, 11], lighthouse: [14, 2.5], hut: [6.2, 3.9], lily: [0.8, 3.1, 1], reed: [3.3, 1.9, 1], coral: [3.4, 3.1, 1], buoy: [3.9, 1.3, 1] };

export const LOBBY_Z = 14; // 로비 갑판의 위치 (남쪽 끝에서 바다 쪽으로)
export function createWorld({ scene, camera, renderer, assets, getGLB, onThunder }) {
  const U = {   // 모든 셰이더가 함께 쓰는 값
    t: { value: 0 }, amp: { value: 0.2 }, chop: { value: 0 }, noise: { value: makeNoiseTexture() },
    hor: { value: new THREE.Color() }, top: { value: new THREE.Color() }, sunC: { value: new THREE.Color() }, sun: { value: new THREE.Vector3(0, 1, 0) },
    dens: { value: 0.002 }, uVolcano: { value: 0 }, uAurora: { value: 0 }, uStorm: { value: 0 }, uFlash: { value: 0 }, flashC: { value: new THREE.Color(0xc8e4ff) },
    tint: { value: new THREE.Color(1, 1, 1) }, wind: { value: new THREE.Vector2() }, cover: { value: 0.4 }, cloudC: { value: new THREE.Color() }, cloudEm: { value: new THREE.Color() }, foamK: { value: 1 }, lampK: { value: 0 }, dusk: { value: 1 }, boatL: { value: new THREE.Vector4(0, 0, 0, 6) }, boatD: { value: new THREE.Vector2(0, -1) }, boatH: { value: new THREE.Vector2(1, 3) }, calm: { value: new THREE.Vector3(0, 0, 0) } // boatL: 배의 전조등 [x, z, 세기, 배 길이], boatD: 뱃머리 방향, boatH: 전조등이 [가운데에서 옆으로, 앞으로] 떨어진 거리, calm: 부두 자리(x, z)와 파도를 낮추는 정도
  };
  const calmAt = (x, z) => { const c = U.calm.value; if (!c.z) return 1; const k = Math.max(0, Math.min(1, (Math.hypot(x - c.x, z - c.y) - 16) / 58)); return 1 - c.z * (1 - k * k * (3 - 2 * k)); };
  const wave = (x, z, t) => (Math.sin(x * 0.07 + t * 1.7) * 0.55 + Math.cos(z * 0.06 + t * 1.4) * 0.45 + Math.sin((x * 0.8 + z * 0.6) * 0.13 + t * 2.2) * 0.30 * U.chop.value) * U.amp.value * calmAt(x, z);
  let quality = QUALITY.high, now = 0;

  // ---------------- 하늘 ----------------
  const skyMat = new THREE.ShaderMaterial({
    side: THREE.BackSide, depthWrite: false, defines: { Q: 2 },
    uniforms: { ...U, orbC: { value: new THREE.Color() }, orb: { value: 1 }, night: { value: 0 } },
    vertexShader: 'varying vec3 d; void main(){ d = position; gl_Position = projectionMatrix*modelViewMatrix*vec4(position,1.); }',
    fragmentShader: `uniform vec3 hor, top, sunC, sun, orbC, cloudC, cloudEm, flashC; uniform vec2 wind; uniform float t, night, orb, cover, uAurora, uVolcano, uStorm, uFlash; uniform sampler2D noise; varying vec3 d;
      void main(){
        vec3 n = normalize(d); float h = clamp(n.y, 0., 1.);
        vec3 c = mix(hor, top, pow(clamp(h*2.1, 0., 1.), .62));
        float s = max(dot(n, sun), 0.);
        c += sunC * (pow(s, 8.)*.16 + pow(s, 90.)*.34) * (1.-uStorm*.8);
        vec3 q = floor(n*260.);
        c += night * step(.9968, fract(sin(dot(q, vec3(12.9,78.2,37.7)))*43758.5)) * smoothstep(.04,.22,h) * (.7+.3*sin(t*2.+q.x));
        c = mix(c, orbC, orb * smoothstep(.99895, .99925, s));
        if (uVolcano > .01) c += vec3(.92,.26,.07) * exp(-abs(n.y-.03)*6.5) * (.75+.25*sin(n.x*5.+t*.6)) * uVolcano * .55;
        if (uAurora > .01 && h > .04) {
          float ang = atan(n.x, -n.z);
          float w1 = sin(ang*4. + t*.42 + sin(ang*2. - t*.25)*1.4), w2 = sin(ang*6. - t*.58 + cos(ang*3. + t*.3));   // 정수 배로 돌아야 남쪽 하늘에서 끊기지 않음
          float b1 = h - (.17+.05*w1), b2 = h - (.29+.06*w2);     // 아래는 또렷하고 위로 길게 풀리는 커튼
          float c1 = exp(-b1*(b1>0. ? 5.5 : -34.)), c2 = exp(-b2*(b2>0. ? 5. : -28.));
          float ray = smoothstep(.25,.85, textureLod(noise, vec2(ang*2.0690+w1*.10+t*.004, .2+h*.10), 1.).a), r2 = smoothstep(.25,.85, textureLod(noise, vec2(ang*3.3423-w2*.09-t*.005, .7+h*.10), 1.).a);
          c += (mix(mix(vec3(.08,.95,.55), vec3(.18,.62,1.), .5+.5*w1), vec3(.55,.22,.95), clamp(b1*4.,0.,1.))*c1*(.12+.95*ray) + mix(mix(vec3(.60,.28,.98), vec3(.14,.88,.78), .5+.5*w2), vec3(.85,.25,.75), clamp(b2*4.,0.,1.))*c2*.62*(.08+.95*r2)) * uAurora * .58;
        }
        // 흐르는 구름. 폭풍일수록 하늘을 두껍게 덮음
        vec2 uv = n.xz/(n.y+.20)*.20;
        float a1 = texture2D(noise, uv*.62 + wind).a, a2 = texture2D(noise, uv*1.9 + wind*1.7).a, a3 = .5;
        #if Q > 1
        a3 = texture2D(noise, uv*5.3 + wind*2.4).a;
        #endif
        float dn = a1*.62 + a2*.28 + a3*.10, edge = 1. - cover*.82;
        float a = smoothstep(edge-.10, edge+.13, dn) * smoothstep(.012, .13, h);
        float lit = a1;
        #if Q > 0
        lit = texture2D(noise, (uv + sun.xz*.10)*.62 + wind).a;
        #endif
        vec3 shade = mix(cloudC, hor, .35) * (.62 - .22*uStorm) + cloudEm*.2, bright = cloudC + sunC*.10*(1.-uStorm);
        vec3 cc = mix(shade, bright, clamp(.62 + (a1-lit)*2.6 - (dn-edge)*1.1, 0., 1.));
        cc += flashC * uFlash * smoothstep(.35,.8,a2) * .9;
        c = mix(c, cc, a*(.93 - .30*uAurora*(1.-uStorm)));
        c += flashC * uFlash * .28;
        gl_FragColor = vec4(c, 1.);
        #include <colorspace_fragment>
      }`
  });
  const sky = new THREE.Mesh(new THREE.SphereGeometry(camera.far * 0.95, 32, 20), skyMat);
  sky.renderOrder = 5; /* 물과 섬을 먼저 그리고 남은 자리만 칠해 가볍게 */ sky.frustumCulled = false; scene.add(sky);

  // ---------------- 물 ----------------
  const WATER = 1500, CELLS = 150, waterGeo = new THREE.PlaneGeometry(2, 2, CELLS, CELLS); waterGeo.rotateX(-Math.PI / 2);
  { const p = waterGeo.attributes.position, f = v => Math.sign(v) * (0.10 * Math.abs(v) + 0.90 * Math.pow(Math.abs(v), 2.6)) * WATER; // 가까운 곳은 촘촘하게
    for (let i = 0; i < p.count; i++) p.setXYZ(i, f(p.getX(i)), 0, f(p.getZ(i))); }
  const waterMat = new THREE.ShaderMaterial({
    defines: { Q: 2 }, uniforms: { ...U, deep: { value: new THREE.Color() }, surf: { value: new THREE.Color() }, refl: { value: null }, reflK: { value: 0 }, swimT: { value: null }, swimK: { value: 0 }, swimG: { value: new THREE.Color(0) }, swimB: { value: 0.001 }, swimC: { value: 0 }, swimL: { value: 0 }, swimP: { value: new THREE.Vector4(0.5, 0.5, 1, 1) } }, // swim: 낚시할 때 물속의 물고기 그림(fish3d.js), 보일지, 둘레 빛, 흐림, 그 위의 거품·물결·반사를 더 걷어 내는 정도(0~1), 둘레 물에 번지는 빛과 그 자리(가운데 xy, 반지름 xy)
    vertexShader: `${WAVE} varying vec3 w; varying float hgt; varying vec4 sp, cp; void main(){ vec4 p = modelMatrix*vec4(position,1.); float d = length(p.xz-cameraPosition.xz); hgt = wave(p.xz); p.y += hgt*(1.-smoothstep(420.,900.,d)); w = p.xyz; sp = projectionMatrix*viewMatrix*vec4(p.x, 0., p.z, 1.); gl_Position = cp = projectionMatrix*viewMatrix*p; }`,
    fragmentShader: `uniform sampler2D refl, swimT; uniform float reflK, swimK, swimB, swimL, swimC; uniform vec3 swimG; uniform vec4 swimP; varying vec4 sp, cp; uniform vec3 deep, surf, hor, top, sunC, sun, flashC; uniform float dens, uVolcano, uAurora, uFlash, uStorm, foamK; uniform vec4 boatL; uniform vec2 boatD, boatH; uniform sampler2D noise; ${WAVE} varying vec3 w; varying float hgt;
      float step4(float x, float n, float k){ x = x*n + k; float f = fract(x); return (floor(x) + smoothstep(.36,.64,f))/n; }
      void main(){
        vec2 p = w.xz; ${RIPPLE} vec3 v = normalize(cameraPosition-w);
        float ndv = max(dot(n,v), 0.), f = .03 + .97*pow(1.-ndv, 4.2);
        float hh = clamp(hgt/max(A,.05)*.5+.5, 0., 1.);
        // 물빛: 물결의 앞면과 마루는 밝게, 골은 깊게. 붓으로 칠한 배경과 어울리게 명암을 몇 단계의 색면으로 나눔
        float jit = (c3.b-.5)*.20 + (c4.a-.5)*.16*near;
        float body = .07 + .43*hh*(.4+.6*mid) - .05*near + .9*clamp(dot(n.xz, -normalize(v.xz)), -.2, .35) + (a.a-.5)*.30 + (c4.b-.4)*.16*near;
        vec3 col = mix(deep, surf, mix(clamp(body, 0., 1.), step4(clamp(body, 0., 1.), 5., jit), .72*mid + .10));
        // 물속의 물고기: 물결의 기울기만큼 꺾여 보이고, 그 위를 반사와 거품이 덮음
        float fishA = 0.;
        if (swimK > .5) {
          ${swim('swimT')}
          vec2 o = vec2(.009,.016); float ga = (texture2D(swimT, q+o).a + texture2D(swimT, q-o).a + texture2D(swimT, q+vec2(o.x,-o.y)).a + texture2D(swimT, q+vec2(-o.x,o.y)).a)*.25; // 둘레로 번진 정도
          vec2 sq = (cp.xy/cp.w*.5+.5 - swimP.xy)/swimP.zw; col += (surf*.85 + hor*.15)*swimL*exp(-dot(sq,sq)*1.3)*(.55+.75*clamp(body,0.,1.)); // 물고기 둘레의 물에 번지는 옅은 빛
          col = col*(1.-.26*ga) + swimG*ga; col = col*(1.-F.a) + F.rgb; fishA = F.a;
        }
        vec3 r = reflect(-v, n); r.y = abs(r.y);
        float up = pow(clamp(r.y*2.1,0.,1.), .62); vec3 sky = mix(hor, top, mix(up, step4(up, 6., jit), .70*mid));
        float rk = clamp(f*.80, 0., .72);
        if (reflK > .5) { vec2 q = sp.xy/sp.w*vec2(.5,-.5)+.5; q += n.xz*vec2(.050,-.085)*(.22+.78*mid); vec4 m = texture2D(refl, clamp(q, .002, .998)); m.rgb /= max(m.a,.001); float mk = m.a*(1.-.55*min(chop,1.)); sky = mix(sky, m.rgb, mk); rk = mix(rk, clamp(rk+.20, 0., .74), mk); }
        col = mix(col, sky, rk*(1.-(.72+.10*swimC)*fishA));
        // 붓 자국: 물결을 따라 얹은 밝은 색면과 어두운 색면
        #if Q > 0
        float s1 = texture2D(noise, p*vec2(.030,.052) + (b.xy-.5)*.34 + t*vec2(.010,.012)).a, s2 = texture2D(noise, p*vec2(.085,.15) + (c3.xy-.5)*.20 - t*vec2(.014,.012)).a, sk = s1*.58 + s2*.42 + (hh-.5)*.10*min(chop,1.), sf = (.85*near + .30*mid)*(1.-(.60+.20*swimC)*fishA);
        col = mix(col, mix(surf, hor, .35), smoothstep(.565,.590,sk)*.17*sf); col = mix(col, mix(surf, hor, .62), smoothstep(.635,.655,sk)*.26*sf);
        col = mix(col, deep*.80, smoothstep(.430,.405,sk)*.26*sf);
        #endif
        if (uVolcano > .01) col += (1.-.72*fishA) * vec3(.95,.30,.07) * (smoothstep(.45,.02,texture2D(noise, p*.019 + (b.xy-.5)*.10 + (c3.xy-.5)*.05 - t*.004).b)*smoothstep(.42,.72,a.a)*.42*mid + pow(hh,3.)*.10 + .30*f) * uVolcano;
        if (uAurora > .01) col += mix(vec3(.08,.80,.58), vec3(.50,.26,.92), .5+.5*sin(p.x*.02+t*.5+a.a*6.)) * (.022+.36*f) * uAurora * (1.-.5*fishA);
        // 햇빛 반짝임
        float g = max(dot(r, sun), 0.);
        col += sunC * (smoothstep(.30,.42, pow(g,300.) + jit*.30)*.40 + smoothstep(.34,.44, pow(g,70.) + jit*.7)*.13 + pow(g,10.)*.05) * (1.-uStorm*.85) * (1.-.55*fishA);
        // 잔물결마다 부서지는 햇빛과, 햇빛이 비쳐 드는 물마루
        #if Q > 0
        float gl = smoothstep(.50,.78, pow(g,26.) + (c4.b-.5)*.62*near + (c3.b-.5)*.50), spk = smoothstep(.69,.75, c4.r*.55+c4.a*.45)*smoothstep(.52,.64,c3.a);
        col += sunC * gl * spk * (.55*near + .35*mid) * (1.-uStorm*.8) * (1.-.55*fishA); col += surf * smoothstep(.62,1.,hh) * (.10 + .10*c3.b) * mid * (1.-uStorm*.5);
        #endif
        // 흰 물결: 거칠수록 마루에 거품이 일고 바람 방향으로 줄이 생김
        vec2 wp = (b.xy-.5)*.16 + (c3.xy-.5)*.10;
        float web1 = texture2D(noise, p*.034 + wp + t*vec2(.010,.006)).b, web2 = .3;
        #if Q > 0
        web2 = texture2D(noise, p.yx*.091 - wp*1.3 - t*vec2(.008,.011)).b;
        #endif
        float lace = (1.-smoothstep(.04,.50,web1)) * (.25+.75*(1.-smoothstep(.10,.75,web2))) * smoothstep(.22,.62, c3.a*.5+c4.a*.5+.12*hh) * 1.5;
        float patchy = smoothstep(.50,.72, texture2D(noise, p*.009 - t*vec2(.012,.004)).a + (hh-.5)*.55*min(chop,1.));
        float streak = 0.;
        #if Q > 1
        if (chop > .7) streak = smoothstep(.60,.80, texture2D(noise, vec2(dot(p,vec2(.83,.55))*.0085 - t*.03, dot(p,vec2(-.55,.83))*.095) + wp*.12).a) * smoothstep(.35,.65,b.a) * (1.-.75*near);
        #endif
        float foam = lace*patchy*(.05*near + .85*min(chop,1.4)) + streak*max(0.,chop-.7)*.42*mid;
        float cap = smoothstep(.70,.97,hh)*smoothstep(.45,.62,c3.a*.45+b.a*.55)*min(chop,1.6)*(.12+.80*lace);
        vec3 fc = mix(hor, vec3(1.), .55)*(.94-.34*uStorm);
        col = mix(col, fc, clamp((foam+cap)*(.25+.75*mid)*(1.-.45*near)*foamK, 0., .85)*(1.-(.60+.20*swimC)*fishA)); // 거품이 물고기를 다 덮지 않게
        // 배의 빛: 뱃머리 양옆에서 앞으로 뻗어 멀리서 하나로 겹치는 두 줄기와, 배 둘레의 옅은 빛. 좌우·끝단 알파 페이드 완화
        if (boatL.z > .01) {
          vec2 q = p-boatL.xy; float al = dot(q, boatD), ac = dot(q, vec2(-boatD.y, boatD.x)), bl = boatL.w, ed = jit*.40 + (c3.a-.5)*.40 + (b.a-.5)*.30;
          float r = max(al-boatH.y, 0.), wd = .78 + r*.175, off = boatH.x + r*.095;
          float c1 = pow(smoothstep(1.42,.08, abs(ac-off)/wd + ed*.26), 1.45), c2 = pow(smoothstep(1.42,.08, abs(ac+off)/wd + ed*.26), 1.45);
          float cone = (max(c1,c2) + min(c1,c2)*.34) * smoothstep(-1.0, 8.5, al-boatH.y) * exp(-max(r-6.,0.)*.0185), pool = exp(-dot(q,q)/(bl*bl*.90))*.30;
          float volcFade = 1. - .68*uVolcano;
          float L = clamp(max(cone, pool), 0., 1.10); L = mix(L, step4(L, 7., ed*.7), .14) * boatL.z * volcFade;
          col = col*(1.+.56*L*(1.-.85*fishA)) + (surf*.36 + vec3(1.00,.76,.40)) * L * (.10 + .42*clamp(body,0.,1.) + .14*(lace+cap)) * (1.-.92*fishA);
          col += vec3(1.,.82,.50) * smoothstep(.52,.74, .30 + (c3.a-.5)*.90 + (c4.b-.4)*.70 + (hh-.5)*.15) * L * .30 * (1.-.80*fishA);
        }
        col += flashC*uFlash*(.14+.40*f);
        col = mix(col, hor, 1.-exp(-dens*dens*d*d));
        gl_FragColor = vec4(col, 1.);
        #include <colorspace_fragment>
      }`
  });
  const water = new THREE.Mesh(waterGeo, waterMat); water.frustumCulled = false; water.renderOrder = 4; scene.add(water);

  // ---------------- 물 위에 붙는 무늬 (포인트 원, 섬 둘레 거품, 배 그림자) ----------------
  const ringGeo = new THREE.RingGeometry(0, 1, 72, 14); ringGeo.rotateX(-Math.PI / 2);
  const decalVS = `${WAVE} varying vec2 u; varying vec3 w; void main(){ u = position.xz; vec4 p = vec4(position,1.);
    #ifdef USE_INSTANCING
      p = instanceMatrix*p;
    #endif
    p = modelMatrix*p; p.y = wave(p.xz) + .22; w = p.xyz; gl_Position = projectionMatrix*viewMatrix*p; gl_Position.z -= .0006*gl_Position.w; }`;
  const decal = (fragment, uniforms = {}) => new THREE.ShaderMaterial({ transparent: true, depthWrite: false, uniforms: { ...U, ...uniforms }, vertexShader: decalVS,
    fragmentShader: `uniform vec3 hor; uniform float dens, uStorm; uniform sampler2D noise; ${WAVE} varying vec2 u; varying vec3 w; ${fragment}` });
  const HAZE = 'float hz = exp(-dens*dens*dot(cameraPosition-w,cameraPosition-w));';
  const foamMat = decal(`void main(){ float r = length(u)*1.55; ${HAZE}
      float nz = texture2D(noise, w.xz*.022 + t*vec2(.008,.005)).a, lc = 1.-smoothstep(.05,.40, texture2D(noise, w.xz*.055 - t*.012).b);
      float lap = .05*sin(t*1.1 + nz*9.), e = 1.02 + (nz-.5)*.26 + lap;
      float a = smoothstep(e+.16, e, r)*.80 + smoothstep(e+.42+.2*chop, e+.05, r)*lc*(.45+.3*chop);
      gl_FragColor = vec4(mix(hor, vec3(1.), .7)*(1.-.28*uStorm), a*hz*.85*smoothstep(1.55,1.3,r)); 
      #include <colorspace_fragment>
    }`);
  const shadeMat = decal(`void main(){ float r = length(u); gl_FragColor = vec4(0.,.02,.05, .42*smoothstep(1.,.25,r)); }`);
  const boatShade = new THREE.Mesh(ringGeo, shadeMat); boatShade.frustumCulled = false; boatShade.renderOrder = 1; scene.add(boatShade);
  // 뱃전을 두른 거품: 빠를수록 뱃머리 쪽이 커짐
  const hullU = { sp: { value: 0 } };
  const hullFoam = new THREE.Mesh(ringGeo, decal(`uniform float sp; void main(){ float r = length(u); ${HAZE} float bow = smoothstep(.5,-.9,u.y);
      float nz = texture2D(noise, u*.55 + t*vec2(.02,.05+.12*sp)).a, lc = 1.-smoothstep(.06,.46, texture2D(noise, w.xz*.13 + vec2(0.,t*.03)).b);
      float e = .80 + (nz-.5)*.22 + .02*sin(t*1.7+u.x*6.), a = smoothstep(e-.13,e,r)*smoothstep(e+.13+.10*sp*bow,e+.02,r);
      a *= (.34+.66*lc)*(.42 + sp*(.45+.9*bow)); a += smoothstep(1.,.55,r)*lc*sp*bow*.35;
      gl_FragColor = vec4(mix(hor, vec3(1.), .7)*(1.-.30*uStorm)*dusk, clamp(a,0.,.92)*hz*smoothstep(1.,.9,r));
      #include <colorspace_fragment>
    }`.replace('void main', 'uniform float dusk; void main'), hullU)); hullFoam.frustumCulled = false; hullFoam.renderOrder = 3; scene.add(hullFoam);
  // 지나온 자리에 남는 물거품 띠
  const WN = 90, wakePts = [], wakeGeo = new THREE.BufferGeometry(), wakeA = new Float32Array(WN * 2 * 3), wakeB = new Float32Array(WN * 2 * 3);
  { const idx = []; for (let i = 0; i < WN - 1; i++) { const q = i * 2; idx.push(q, q + 2, q + 1, q + 1, q + 2, q + 3); } wakeGeo.setIndex(idx); wakeGeo.setAttribute('position', new THREE.BufferAttribute(wakeA, 3).setUsage(THREE.DynamicDrawUsage)); wakeGeo.setAttribute('info', new THREE.BufferAttribute(wakeB, 3).setUsage(THREE.DynamicDrawUsage)); wakeGeo.setDrawRange(0, 0); }
  const wakeMat = new THREE.ShaderMaterial({ transparent: true, depthWrite: false, side: THREE.DoubleSide, uniforms: { ...U },
    vertexShader: `${WAVE} attribute vec3 info; varying vec3 w, k; void main(){ k = info; vec4 p = modelMatrix*vec4(position,1.); p.y = wave(p.xz) + .20; w = p.xyz; gl_Position = projectionMatrix*viewMatrix*p; gl_Position.z -= .0006*gl_Position.w; }`,
    fragmentShader: `uniform vec3 hor; uniform float t, dens, uStorm, dusk; uniform sampler2D noise; varying vec3 w, k; void main(){ ${HAZE} float s = abs(k.x), a = k.y, q = 1.-a;
      float n1 = texture2D(noise, w.xz*.060 + t*.006).a, lc = 1.-smoothstep(.05,.44, texture2D(noise, w.xz*.105 - t*.005).b), lc2 = 1.-smoothstep(.05,.5, texture2D(noise, w.zx*.23).b);
      float edge = smoothstep(.58+.10*n1,.84,s)*smoothstep(1.,.90,s)*q*q*1.15, mid = smoothstep(.40+.16*n1,.04,s)*pow(q,2.2)*1.25;
      float f = edge*(.62+.60*lc) + mid*(.50+.70*max(lc,lc2*.8)); f *= smoothstep(0.,.05,a)*k.z; f = smoothstep(.10,.75,f + (n1-.5)*.35*f);
      gl_FragColor = vec4(mix(hor, vec3(1.), .68)*(1.-.30*uStorm)*dusk, f*.88*hz);
      #include <colorspace_fragment>
    }` });
  const wakeMesh = new THREE.Mesh(wakeGeo, wakeMat); wakeMesh.frustumCulled = false; wakeMesh.renderOrder = 2; scene.add(wakeMesh); let wakeT = 0;
  function updateWake(dt, bt, on) {
    const len = bt.len || 6; hullU.sp.value += (Math.min(1, Math.abs(bt.speed) / 26) - hullU.sp.value) * Math.min(1, dt * 3);
    hullFoam.position.set(bt.x, 0, bt.z); hullFoam.rotation.y = -bt.angle; hullFoam.scale.set(len * 0.30, 1, len * 0.60); hullFoam.visible = on;
    if (!on) { wakePts.length = 0; wakeGeo.setDrawRange(0, 0); return; }
    for (const p of wakePts) p.age += dt / 3.4;
    while (wakePts.length && wakePts[wakePts.length - 1].age >= 1) wakePts.pop();
    wakeT += dt; const sx = bt.x - Math.sin(bt.angle) * len * 0.36, sz = bt.z + Math.cos(bt.angle) * len * 0.36, k = Math.min(1, Math.max(0, (Math.abs(bt.speed) - 1.2) / 12));
    if (wakeT > 0.045 && (k > 0 || wakePts.length)) { wakeT = 0; const h = wakePts[0]; if (!h || Math.hypot(h.x - sx, h.z - sz) > 0.35) { wakePts.unshift({ x: sx, z: sz, a: bt.angle, age: 0, k }); if (wakePts.length > WN) wakePts.pop(); } }
    const n = wakePts.length; for (let i = 0; i < n; i++) { const p = wakePts[i], W2 = len * 0.15 + p.age * (1.6 + 4.6 * p.k), cx = Math.cos(p.a) * W2, cz = Math.sin(p.a) * W2, o = i * 6;
      wakeA[o] = p.x - cx; wakeA[o + 2] = p.z - cz; wakeA[o + 3] = p.x + cx; wakeA[o + 5] = p.z + cz; wakeB[o] = -1; wakeB[o + 3] = 1; wakeB[o + 1] = wakeB[o + 4] = p.age; wakeB[o + 2] = wakeB[o + 5] = p.k; }
    wakeGeo.setDrawRange(0, Math.max(0, n - 1) * 6); wakeGeo.attributes.position.needsUpdate = wakeGeo.attributes.info.needsUpdate = true;
  }

  // 물에 비친 모습 ('높음' 품질): 섬·배·먼 산을 물 위아래로 뒤집어 작은 화면에 그려 두고, 물이 그것을 일렁이며 비춤
  const REFL = 1, mirror = new THREE.PerspectiveCamera(); let mirrorRT = null; mirror.layers.set(REFL);
  const _mq = new THREE.Vector4(), _mp = new THREE.Plane(), _mc = new THREE.Vector4(), flipY = new THREE.Matrix4().makeScale(1, -1, 1);
  const reflect = o => { o.traverse(q => { if (!q.userData.ink) q.layers.enable(REFL); }); return o; };
  function renderMirror() {
    const on = quality.mirror && camera.position.y > 0.5; waterMat.uniforms.reflK.value = on ? 1 : 0; if (!on) return;
    const cv = renderer.domElement, W = Math.max(256, Math.round(cv.width * quality.mirror)), H = Math.max(144, Math.round(cv.height * quality.mirror));
    if (!mirrorRT) { mirrorRT = new THREE.WebGLRenderTarget(W, H, { type: THREE.HalfFloatType, samples: 0 }); waterMat.uniforms.refl.value = mirrorRT.texture; } else if (mirrorRT.width !== W || mirrorRT.height !== H) mirrorRT.setSize(W, H);
    camera.updateMatrixWorld(); mirror.matrixAutoUpdate = false; mirror.matrixWorld.copy(camera.matrixWorld).premultiply(flipY).multiply(flipY); mirror.matrixWorldInverse.copy(mirror.matrixWorld).invert(); mirror.matrix.copy(mirror.matrixWorld);
    // 위아래로 뒤집은 카메라. 화면의 위아래도 뒤집힌 채 나오므로 물 셰이더에서 되돌려 읽음
    mirror.projectionMatrix.copy(camera.projectionMatrix); _mp.setComponents(0, 1, 0, -0.02).applyMatrix4(mirror.matrixWorldInverse); _mc.set(_mp.normal.x, _mp.normal.y, _mp.normal.z, _mp.constant);
    const e = mirror.projectionMatrix.elements; _mq.set((Math.sign(_mc.x) + e[8]) / e[0], (Math.sign(_mc.y) + e[9]) / e[5], -1, (1 + e[10]) / e[14]); _mc.multiplyScalar(2 / _mc.dot(_mq)); e[2] = _mc.x; e[6] = _mc.y; e[10] = _mc.z + 1; e[14] = _mc.w; mirror.projectionMatrixInverse.copy(mirror.projectionMatrix).invert();
    const bg = scene.background, au = renderer.shadowMap.autoUpdate, rt = renderer.getRenderTarget(), al = renderer.getClearAlpha(); renderer.getClearColor(_c); const cc = _c.clone(); scene.background = null; renderer.shadowMap.autoUpdate = false; renderer.setClearColor(0x000000, 0); renderer.setRenderTarget(mirrorRT); renderer.clear(); mirror.matrixWorldAutoUpdate = false; renderer.render(scene, mirror);
    renderer.setRenderTarget(rt); scene.background = bg; renderer.shadowMap.autoUpdate = au; renderer.setClearColor(cc, al);
  }
  const fishTex = { value: null };
  function makeSpot(color) {   // 낚시 포인트: 물결을 따라 출렁이는 원 + 안쪽에서 도는 물고기 그림자
    const m = new THREE.Mesh(ringGeo, decal(`uniform vec3 col; uniform float ph; uniform sampler2D fish; uniform float hasFish;
      float shape(vec2 c, float an, float s){ vec2 q = u-c; q = vec2(q.x*cos(an)+q.y*sin(an), -q.x*sin(an)+q.y*cos(an))/s; if (max(abs(q.x),abs(q.y))>.5) return 0.; return hasFish>.5 ? (abs(q.y*2.41)>.5 ? 0. : texture2D(fish, vec2(q.x, q.y*2.41)+.5).a) : 1.-smoothstep(.2,.5,length(q*vec2(1.,2.4))); }
      void main(){ float r = length(u); ${HAZE} float an = atan(u.y,u.x);
        float pl = fract(t*.22+ph), ring = smoothstep(.045,.0,abs(r-.955)) * (.72+.28*sin(an*40.+t*1.5)) + smoothstep(.05,0.,abs(r-pl*.9))*(1.-pl)*.45;
        float k = t*.42+ph*6.28, f1 = shape(vec2(cos(k),sin(k))*.42, k+1.5708, .46), f2 = shape(vec2(cos(-k*.8+2.),sin(-k*.8+2.))*.66, -k*.8+2.-1.5708, .30);
        float fs = max(f1, f2*.8); vec3 c = mix(col*1.25, vec3(.01,.05,.09), fs*.9);
        gl_FragColor = vec4(c, max(max(ring*.95, .10*smoothstep(1.,.2,r)), fs*.70)*hz*step(r,1.)); 
        #include <colorspace_fragment>
      }`, { col: { value: new THREE.Color(color) }, ph: { value: Math.random() }, fish: fishTex, hasFish: { value: 0 } }));
    m.frustumCulled = false; m.renderOrder = 2; m.onBeforeRender = () => { m.material.uniforms.hasFish.value = fishTex.value ? 1 : 0; };
    return m;
  }
  // 항해 사건: 떠다니는 유리병과 상자(둘레에 반짝이는 고리), 물속을 지나가는 거대한 그림자
  function makeDrift(kind) {
    const g = new THREE.Group(), add = (geo, color, at = [0, 0, 0], rot = [0, 0, 0], o = {}, ink = 1.6) => { const m = new THREE.Mesh(geo, paintMaterial({ color, ...o })); m.position.set(...at); m.rotation.set(...rot); g.userData.body.add(m); if (ink) addInk(m, ink); return m; };
    const halo = new THREE.Mesh(ringGeo, decal(`uniform vec3 col; void main(){ float r = length(u); ${HAZE} float an = atan(u.y,u.x), p = fract(t*.45);
        float a = smoothstep(.07,0.,abs(r-p*.95))*(1.-p)*.8 + smoothstep(1.,.15,r)*.20 + smoothstep(.035,0.,abs(r-.93))*(.45+.45*sin(an*6.+t*2.));
        gl_FragColor = vec4(col, a*hz*step(r,1.));
        #include <colorspace_fragment>
      }`, { col: { value: new THREE.Color(kind === 'bottle' ? 0x9dfff0 : 0xffd98a) } }));
    halo.scale.set(7.5, 1, 7.5); halo.frustumCulled = false; halo.renderOrder = 2; g.add(halo); g.userData.body = new THREE.Group(); g.add(g.userData.body);
    if (kind === 'bottle') {
      const P = [[0, 0], [.78, .02], [.86, .16], [.86, 1.75], [.74, 2.1], [.34, 2.5], [.30, 3.1], [.40, 3.14], [.40, 3.32], [0, 3.32]].map(p => new THREE.Vector2(...p));
      add(new THREE.CylinderGeometry(.42, .42, 1.7, 14), 0xfff0cf, [0, 1.05, 0], [0, 0, .16]); add(new THREE.TorusGeometry(.44, .07, 6, 18), 0xd2483c, [0, 1.05, 0], [Math.PI / 2, .16, 0], {}, 0);
      add(new THREE.LatheGeometry(P, 20), 0x8fe3d2, [0, 0, 0], [0, 0, 0], { transparent: true }, 1.8).material.opacity = .42; add(new THREE.CylinderGeometry(.30, .26, .62, 12), 0xb98548, [0, 3.45, 0]);
      g.userData.body.scale.setScalar(1.15);
    } else {
      const wood = 0xb07a45, dark = 0x7c5230, box = (x, y, z, c, at) => add(new THREE.BoxGeometry(x, y, z), c, at);
      box(3, 2.2, 2.4, wood, [0, 1.1, 0]); for (const y of [.18, 1.1, 2.02]) box(3.12, .28, 2.52, dark, [0, y, 0]); for (const x of [-1.42, 1.42]) box(.34, 2.36, 2.62, dark, [x, 1.1, 0]);
      add(new THREE.BoxGeometry(.8, .8, .16), 0xe2b04a, [0, 1.25, 1.32]); g.userData.body.scale.setScalar(.95);
    }
    return g;
  }
  // 그림자: 오른쪽을 보는 그림(tex)을 물결 위에 얹고 꼬리 쪽을 흔듦. 둘레에 물살
  function makeGiant() {
    const m = new THREE.Mesh(ringGeo, decal(`uniform float show; void main(){ ${HAZE} float r = length(u*vec2(1.,1.5)), p = fract(t*.28), foam = smoothstep(.05,0.,abs(r-(.55+p*.42)))*(1.-p)*.5;
        gl_FragColor = vec4(.75,.95,1., foam*show*hz*step(length(u),1.));
        #include <colorspace_fragment>
      }`, { show: { value: 0 } }));
    m.frustumCulled = false; m.renderOrder = 2; return m;
  }
  // PNG는 다른 그림과 같은 규칙으로 찾음 (asset-map → 폴더 → 최상위)
  function loadTexture(path, set) {
    const urls = assets.getCandidates(path), next = i => { if (i >= urls.length) return set(null);
      new THREE.TextureLoader().load(urls[i], t => { t.premultiplyAlpha = true; t.anisotropy = 4; set(t); }, undefined, () => next(i + 1)); };
    next(0);
  }
  let fishAsked = false;

  // ---------------- 먼 배경 그림 ----------------
  const far = new THREE.Group(); scene.add(far); const pics = {}; let farList = [], curId = 'lake';
  const quad = new THREE.PlaneGeometry(1, 1); quad.translate(0, 0.5, 0);
  function backdrop(tex, w, haze, flip, flat) {
    const m = new THREE.Mesh(quad, new THREE.ShaderMaterial({ transparent: true, depthWrite: false, side: THREE.DoubleSide,
      uniforms: { ...U, map: { value: tex }, haze: { value: haze }, dim: { value: REGIONS[curId].dim || 1 }, flip: { value: flip ? 1 : 0 } },
      vertexShader: 'varying vec2 u; void main(){ u = uv; gl_Position = projectionMatrix*modelViewMatrix*vec4(position,1.); }',
      fragmentShader: `uniform sampler2D map; uniform vec3 hor, tint, sunC, flashC; uniform float haze, dim, flip, dens, uFlash, uStorm; varying vec2 u;
        void main(){ vec4 k = texture2D(map, vec2(mix(u.x, 1.-u.x, flip), u.y)); if (k.a < .01) discard;
          vec3 c = pow(k.rgb/k.a, vec3(2.2)) * tint * 1.06 * dim;
          float glow = max(0., c.r - max(c.g,c.b)*1.6);                                        // 용암은 어두워도 빛남
          float hz = clamp(haze + (dens-.0018)*34. + .22*(1.-smoothstep(0.,.34,u.y)), 0., .90);
          c = mix(c, hor, hz) + vec3(1.,.35,.1)*glow*.5 + flashC*uFlash*.10;
          gl_FragColor = vec4(c, k.a*smoothstep(0.,.012,u.y));
          #include <colorspace_fragment>
        }` }));
    m.scale.set(w, w * tex.image.height / tex.image.width, 1); m.renderOrder = -2; m.userData.flat = flat; reflect(m); far.add(m); return m;
  }
  function buildBackdrop(id, R, hw, hh, token) {
    far.clear(); farList = []; curId = id;
    const rnd = seeded(R.no * 31 + 5), get = (k, fn) => { const key = `${R.no}${k}`; if (pics[key]) return fn(pics[key]);
      loadTexture(`./img/bg/bg_${key}.png`, t => { if (!t) return; pics[key] = t; if (token === buildId) fn(t); }); };
    get('a', tex => { const n = R.pics.n;
      for (let i = 0; i < n; i++) {
        const a = (i + 0.5 + (rnd() - 0.5) * 0.35) / n * Math.PI * 2, k = 0.8 + rnd() * 0.45, m = backdrop(tex, R.pics.w * k, 0.34 + (i % 2) * 0.12, rnd() < 0.5, false);
        m.position.set(Math.sin(a) * (hw + 270 + (i % 2) * 70), -0.6, -Math.cos(a) * (hh + 230 + (i % 2) * 70)); m.rotation.y = Math.atan2(-m.position.x, -m.position.z);
      } });
    get('b', tex => { const L = R.landmark, m = backdrop(tex, L.w, 0.14, false, true); m.position.set(L.x, -0.8, -hh - L.far); m.renderOrder = -1; farList.push(m); });
  }

  // ---------------- 가까운 3D 모델 ----------------
  // world.glb 안의 모델을 이름으로 꺼내 씀. 같은 모델은 한 번에 그려서(인스턴스) 가볍게 처리
  const GLOW = { pier_lamp: 0xffd68a, lobby_lamp: 0xffd68a, buoy_lamp: 0xffe27a };
  const ROCKY = /^(cliff|shelf|isle_top|basalt)/;

  const paint = {}; const paintOf = name => paint[name] ||= GLOW[name] ? new THREE.MeshBasicMaterial({ color: GLOW[name] })
    : new THREE.MeshLambertMaterial({ vertexColors: true, side: THREE.FrontSide });
  // 배경 그림에서 뽑은 무늬(tex 폴더)를 입힌 재질. 모델의 꼭짓점 알파값이 표면 종류를 알려 줌
  const TEX = {}, texCache = {}; const blank = new THREE.DataTexture(new Uint8Array([128, 128, 128, 255]), 1, 1); blank.needsUpdate = true;
  const PU = { rockK: { value: new THREE.Vector3(1, 1, 1) }, groundK: { value: new THREE.Vector3(1, 1, 0.3) }, turf: { value: new THREE.Color(0xffffff) }, shore: { value: 1.3 }, cover: { value: 0 }, lavaK: { value: 0 } };
  function useTexture(slot, n) {   // 필요한 무늬만 불러옴
    slot.name = n; if (texCache[n]) { slot.value = texCache[n]; return; }
    loadTexture(`./img/tex/tex_${n}.jpg`, t => { if (!t) return; t.premultiplyAlpha = false; t.wrapS = t.wrapT = THREE.RepeatWrapping; t.colorSpace = THREE.SRGBColorSpace; t.needsUpdate = true; texCache[n] = t; if (slot.name === n) slot.value = t; });
  }
  function dressRegion(R) {
    paintedMaterial(); const [rk, gd] = R.tex, g = GROUND_TEX[gd]; useTexture(TEX.rock, rk); useTexture(TEX.grass, g[0]);
    PU.rockK.value.set(...ROCK_TEX[rk]); PU.groundK.value.set(g[1], g[2], g[3]); PU.turf.value.setHex(R.turf); PU.shore.value = R.shore; PU.cover.value = R.cover || 0; PU.lavaK.value = rk === 'lava' ? 1 : 0;
  }
  let paintedMat = null;
  function paintedMaterial() {
    if (paintedMat) return paintedMat;
    for (const n of ['rock', 'grass', 'leaf', 'wood', 'ruin']) TEX[n] = { value: blank }; for (const n of ['leaf', 'wood', 'ruin']) useTexture(TEX[n], n);
    paintedMat = new THREE.MeshLambertMaterial({ vertexColors: true, side: THREE.DoubleSide });
    paintedMat.onBeforeCompile = sh => {
      Object.assign(sh.uniforms, { tRock: TEX.rock, tGrass: TEX.grass, tLeaf: TEX.leaf, tWood: TEX.wood, tRuin: TEX.ruin, dayTint: U.tint, uT: U.t, ...PU });
      sh.vertexShader = sh.vertexShader.replace('#include <common>', '#include <common>\nvarying vec3 vW, vWN, vL, vLN;')
        .replace('#include <begin_vertex>', `#include <begin_vertex>
          vec4 pw = vec4(transformed, 1.); vec3 pn = objectNormal; vL = transformed; vLN = objectNormal;
          #ifdef USE_INSTANCING
            pw = instanceMatrix*pw; pn = mat3(instanceMatrix)*pn;
          #endif
          vW = (modelMatrix*pw).xyz; vWN = normalize(mat3(modelMatrix)*pn);`);
      sh.fragmentShader = sh.fragmentShader.replace('#include <common>', `#include <common>
          varying vec3 vW, vWN, vL, vLN; uniform sampler2D tRock, tGrass, tLeaf, tWood, tRuin; uniform vec3 turf, dayTint, rockK, groundK; uniform float shore, cover, lavaK, uT;
          vec3 tri(sampler2D m, vec3 p, vec3 n, float s){ vec3 a = pow(abs(n), vec3(5.)); a /= a.x+a.y+a.z; p *= s; return texture2D(m, vec2(p.z,p.y)).rgb*a.x + texture2D(m, vec2(p.x,p.y)).rgb*a.z + texture2D(m, p.xz).rgb*a.y; }`)
        .replace('#include <color_fragment>', `
          vec3 base = vColor.rgb, N = normalize(vWN); float kd = vColor.a, flatK = 0.; vec3 glowV = vec3(0.);
          if (kd < .17) {                       // 바위: 옆은 절벽 결, 위는 풀
            vec3 r1 = tri(tRock, vW, N, .052), r2 = tri(tRock, vW.zyx+7.3, N.zyx, .021);
            vec3 rk = mix(r1, r2*(.5+r1*rockK*1.55), .35)*rockK; rk = rk/(1.+rk*.35);
            glowV = lavaK*vec3(1.5,.40,.07)*smoothstep(.012,.10, r1.r-r1.g*2.1)*(.8+.2*sin(uT*1.4+vW.x*.4));
            float l = dot(rk, vec3(.33))*.62; vec3 g0 = texture2D(tGrass, vW.xz*.085).rgb; g0 = mix(vec3(dot(g0, vec3(.3,.6,.1))), g0, groundK.y)*groundK.x; vec3 gr = g0*mix(.72, 1.18, texture2D(tGrass, vW.zx*.021+.4).g/groundK.z)*turf;
            float g = kd > .05 ? .82 + .18*smoothstep(.02,.2,l) : smoothstep(.62-cover, .82-cover*.8, N.y + (l-.20)*.55 + (texture2D(tLeaf, vW.xz*.06).g-.09)*1.6) ;
            if (kd < .05) g *= smoothstep(shore, shore+1., vW.y + (l-.2)*3.);
            float wet = 1.-smoothstep(.1, 1.5, vW.y + (l-.2)*2.2);
            rk = mix(rk, rk*vec3(.42,.50,.47), wet);
            diffuseColor.rgb = mix(rk*base*1.25, gr*(.55+.45*base), g); flatK = .42;
          } else if (kd < .3) { vec3 lf = mix(tri(tLeaf, vL, normalize(vLN), .34), tri(tLeaf, vL.yzx+3., normalize(vLN.yzx), .15), .4); diffuseColor.rgb = base*(lf/vec3(.107,.094,.05))*vec3(.80,.74,.70); flatK = .35; }
          else if (kd < .87) {                  // 나무: 결 방향을 따라
            vec2 q = kd > .7 ? vec2(vL.x, vL.z+vL.y) : kd > .5 ? vec2(vL.y, vL.x+vL.z) : vec2(vL.z, vL.x+vL.y);
            vec3 wd = texture2D(tWood, q*vec2(.27,.55)).rgb/vec3(.095,.042,.022); diffuseColor.rgb = base*mix(vec3(.80), wd, .62)*vec3(.95,.90,.84); flatK = .30; }
          else if (kd < .95) { vec3 rn = tri(tRuin, vL, normalize(vLN), .15); diffuseColor.rgb = base*rn*3.3; flatK = .40; }
          else if (kd < .985) {                // 수정: 세로로 흐르는 결 + 위로 갈수록 밝은 속빛
            float st = dot(tri(tWood, vL.yxz, normalize(vLN.yxz), .22), vec3(6.4)), hi = clamp(vL.y/5., 0., 1.); vec3 cc = base*mix(.55, 1.25, hi)*mix(.62, 1.30, clamp(st*.55, 0., 1.)); float rim = pow(1.-abs(dot(normalize(vWN), normalize(cameraPosition-vW))), 2.);
            diffuseColor.rgb = cc; glowV = cc*(.22+.25*hi) + vec3(.55,.85,1.)*rim*.28; flatK = .45; }
          else { float d1 = dot(tri(tWood, vL.zxy, normalize(vLN.zxy), .13), vec3(6.4)); diffuseColor.rgb = base*mix(1., d1, .30-.18*smoothstep(.5,1.,base.g)); flatK = .30; }`)
        // 그림처럼: 그늘을 너무 어둡게 하지 않고 푸른 기를 섞음
        .replace('#include <opaque_fragment>', `outgoingLight = mix(outgoingLight, diffuseColor.rgb*dayTint*vec3(.62,.70,.82), flatK) + glowV;\n#include <opaque_fragment>`);
    };
    return paintedMat;
  }
  const near = new THREE.Group(); scene.add(near); let models = null, buildId = 0, movers = [], foamList = [], beams = [];
  let ready = null; const loadModels = () => ready ||= getGLB('./model/world.glb').then(g => { models = {}; if (g) g.scene.traverse(o => { if (o.isMesh) models[o.name] = o.geometry; });
    else console.warn('model/world.glb를 찾지 못해 단순한 모양으로 대신합니다.'); });
  // 모델 파일이 없을 때 쓰는 단순한 모양 (섬과 부두는 꼭 보여야 하므로)
  const shelfGeo = () => new THREE.CylinderGeometry(0.9, 1.02, 0.4, 14).translate(0, 0.1, 0), coneGeo = (r, h) => () => new THREE.ConeGeometry(r, h, 7).translate(0, h / 2 - 1, 0);
  const plain = { shelf_a: shelfGeo, shelf_b: shelfGeo, shelf_harbor: shelfGeo, cliff_a: coneGeo(3, 12), cliff_b: coneGeo(3.3, 9), cliff_c: coneGeo(3.4, 3.4), basalt: coneGeo(3, 9), pillar: () => new THREE.CylinderGeometry(1.2, 1.5, 13, 12).translate(0, 6.5, 0), lobby: () => new THREE.BoxGeometry(17, 0.3, 8.2).translate(0, 1.47, 1.45), tree: coneGeo(2.6, 8), pine: coneGeo(2.2, 9), snowpine: coneGeo(2.2, 9), palm: coneGeo(1.6, 8), coral: coneGeo(1.2, 2.6),
    pier: () => new THREE.BoxGeometry(6.6, 0.3, 15).translate(0, 1.4, -14),
    lighthouse: () => new THREE.CylinderGeometry(1.6, 2.6, 12, 10).translate(0, 6, 0), hut: () => new THREE.BoxGeometry(4.6, 4, 3.8).translate(0, 2, 0), buoy: () => new THREE.ConeGeometry(1.4, 4, 8).translate(0, 1.5, 0), ship: () => new THREE.BoxGeometry(16, 3, 4.6).translate(0, 1.4, 0), wreck: () => new THREE.BoxGeometry(15, 3, 5).translate(0, 1, 0) };
  const geoOf = name => { if (models[name]) return models[name]; if (!plain[name]) return null; const p0 = plain[name](), g = p0.index ? p0.toNonIndexed() : p0; g.computeVertexNormals(); g.setAttribute('color', new THREE.BufferAttribute(new Float32Array(g.attributes.position.count * 4).map((_, i) => i % 4 === 3 ? (ROCKY.test(name) ? 0 : 1) : /tree|pine|palm/.test(name) ? [0.10, 0.17, 0.07][i % 4] : name === 'coral' ? [0.7, 0.25, 0.2][i % 4] : 0.8), 4)); return models[name] = g; };
  const _o = new THREE.Object3D(), _c = new THREE.Color();
  function place(items) {
    const by = {}; for (const it of items) (by[it.name] ||= []).push(it);
    for (const [name, list] of Object.entries(by)) placeMesh(name, list);
  }
  // 그림이 입혀진 모델(EXTRA): 처음 쓸 때 한 번만 불러와 크기를 맞춰 둠. 파일이 없으면 단순한 모양으로 대신
  const extra = {}, texLoads = {};
  const HUE = 'vec3 hue(vec3 c, float a){ vec3 k = vec3(.57735); float s = sin(a), o = cos(a); return max(c*o + cross(k,c)*s + k*dot(k,c)*(1.-o), 0.); }';
  function loadExtra(name) {
    const D = EXTRA[name]; if (extra[name]) return extra[name];
    const pic = D.tex ? texLoads[D.tex] ||= new Promise(ok => loadTexture('./' + D.tex, t => { if (t) { t.premultiplyAlpha = false; t.flipY = false; t.colorSpace = THREE.SRGBColorSpace; t.needsUpdate = true; } ok(t); })) : null;
    return extra[name] = Promise.all([getGLB(`./model/${name}.glb`), pic]).then(([g, t]) => {
      let src = null; g?.scene.traverse(o => { if (o.isMesh) src = o; }); const map = t || src?.material.map; if (!src || !map) return null;
      const geo = src.geometry.clone(), p = geo.attributes.position; for (let i = 0; i < p.count; i++) p.setXYZ(i, p.getX(i) * D.k, p.getY(i) * D.k + D.y, p.getZ(i) * D.k); p.needsUpdate = true; geo.boundingBox = geo.boundingSphere = null;
      map.anisotropy = 4; const mat = new THREE.MeshLambertMaterial({ map, vertexColors: !!geo.attributes.color, side: THREE.DoubleSide, alphaTest: D.leaf ? 0.36 : 0 }); mat.defines = { GLOWAT: D.glow || 0, LEAF: D.leaf || 0, HUES: D.hues || 0 };
      mat.onBeforeCompile = sh => { Object.assign(sh.uniforms, { dayTint: U.tint, lampK: U.lampK, uT: U.t, uChop: U.chop, sway: { value: D.sway || 0 } });
        sh.vertexShader = sh.vertexShader.replace('#include <common>', `#include <common>
          varying vec3 vL; uniform float uT, uChop, sway; varying float vHue;
          #if HUES
            attribute float aHue;
          #endif`).replace('#include <begin_vertex>', `#include <begin_vertex>
          vL = transformed; vHue = 0.;
          #if HUES
            vHue = aHue;
          #endif
          if (sway > 0.) { float hg = max(transformed.y, 0.), ph = 0.;     // 바람: 위로 갈수록 크게, 잎끝은 잘게
            #ifdef USE_INSTANCING
              ph = instanceMatrix[3].x*.21 + instanceMatrix[3].z*.17;
            #endif
            float g = 1.+1.7*min(uChop,1.6); transformed.xz += sway*g*hg*hg*.00062*vec2(sin(uT*1.25+ph)+.45*min(uChop,1.6), cos(uT*1.05+ph*1.3));
            transformed += sway*g*.010*min(hg*.4,1.)*vec3(sin(uT*3.1+position.x*2.3+position.z*3.1+ph), sin(uT*2.6+position.z*2.7+ph)*.7, cos(uT*2.9+position.y*2.1+ph)); }`);
        sh.fragmentShader = sh.fragmentShader.replace('#include <common>', `#include <common>\nvarying vec3 vL; varying float vHue; uniform vec3 dayTint; uniform float lampK, uT; ${HUE}`)
          .replace('#include <normal_fragment_begin>', '#if LEAF\nvec3 normal = normalize(vNormal); vec3 nonPerturbedNormal = normal;\n#else\n#include <normal_fragment_begin>\n#endif')
          .replace('#include <map_fragment>', `#include <map_fragment>
            vec3 glowV = vec3(0.); float lm = dot(sampledDiffuseColor.rgb, vec3(.3,.6,.1));
            #if GLOWAT == 1                        // 등대: 유리칸
              if (vL.y > ${(0.47 * 7.4 + 7.0).toFixed(2)} && vL.y < ${(0.705 * 7.4 + 7.0).toFixed(2)} && length(vL.xz) < 1.5) glowV = vec3(1.25,.92,.46)*smoothstep(.16,.42,lm)*lampK*1.15;
            #elif GLOWAT == 3                      // 돌기둥: 새겨진 룬만 청록색으로 숨 쉬듯 빛남
              float cy = min(sampledDiffuseColor.g, sampledDiffuseColor.b) - sampledDiffuseColor.r; glowV = vec3(.22,1.05,.98)*smoothstep(.13,.36,cy)*(.72+.28*sin(uT*1.3+vL.y*.7));
            #elif GLOWAT == 2                      // 오두막: 창유리
              if (vMapUv.x > .308 && vMapUv.x < .381 && vMapUv.y > .055 && vMapUv.y < .170) glowV = vec3(1.2,.70,.26)*smoothstep(1.0,1.35,sampledDiffuseColor.b/max(sampledDiffuseColor.r,.002))*lampK*1.2;
            #endif
            #if HUES
              diffuseColor.rgb = hue(diffuseColor.rgb, vHue); diffuseColor.rgb = mix(diffuseColor.rgb, vec3(dot(diffuseColor.rgb, vec3(.3,.5,.2))), .55*min(abs(vHue)*1.6, 1.));
            #endif`)
          .replace('#include <opaque_fragment>', 'outgoingLight = mix(outgoingLight, diffuseColor.rgb*dayTint*vec3(.60,.67,.78), .38) + glowV;\n#include <opaque_fragment>'); };
      return { geo, mat };
    });
  }
  let lobbyOn = true; // 로비 갑판은 로비에서만 보임
  function calmPier(z, on) { U.calm.value.set(0, z, on ? Math.max(0, 1 - 0.46 / Math.max(0.01, U.amp.value)) : 0); }
  function showLobby(on) { lobbyOn = on; near.children.forEach(m => { if (/^lobby/.test(m.userData.kind)) m.visible = on; }); }
  function placeMesh(name, list) {
    if (!EXTRA[name]) return addMesh(name, list, geoOf(name));
    const token = buildId; loadExtra(name).then(e => { if (token === buildId) addMesh(name, list, e ? e.geo : geoOf(name), e?.mat); });
  }
  function addMesh(name, list, geo, own) {
      if (!geo) return;
      if (own && EXTRA[name].hues) { geo = geo.clone(); geo.setAttribute('aHue', new THREE.InstancedBufferAttribute(Float32Array.from(list, it => it.hue || 0), 1)); }
      const m = new THREE.InstancedMesh(geo, own || (GLOW[name] ? paintOf(name) : paintedMaterial()), list.length); m.castShadow = m.receiveShadow = !GLOW[name];
      list.forEach((it, i) => { setMatrix(m, i, it, 0); m.setColorAt(i, _c.set(GLOW[name] ? 0xffffff : it.tint ?? 0xffffff).multiplyScalar(GLOW[name] ? 1 : ROCKY.test(name) || name === 'crystal' ? 1 : (own ? EXTRA[name].gain : 1.6) * (it.lit || 1))); if (it.float) movers.push([m, i, it]); });
      if (list.some(it => it.float)) m.frustumCulled = false;
      m.userData.kind = name; if (/^lobby/.test(name)) m.visible = lobbyOn; m.instanceColor.needsUpdate = true; reflect(m); near.add(m);
  }
  function setMatrix(m, i, it, t) {
    _o.position.set(it.x, it.y || 0, it.z); _o.rotation.set(it.rx || 0, it.ry || 0, it.rz || 0, 'YXZ'); _o.scale.set(it.s || 1, it.sy || it.s || 1, it.s || 1);
    if (it.float) { const f = it.float, h = wave(it.x, it.z, t), sx = (wave(it.x + 3, it.z, t) - wave(it.x - 3, it.z, t)) / 6, sz = (wave(it.x, it.z + 3, t) - wave(it.x, it.z - 3, t)) / 6;
      _o.position.y += h; _o.rotation.x += sz * f + Math.sin(t * 1.5 + it.x) * 0.035 * f * (1 + U.chop.value); _o.rotation.z -= sx * f + Math.sin(t * 1.8 + it.z) * 0.045 * f * (1 + U.chop.value); }
    _o.updateMatrix(); m.setMatrixAt(i, _o.matrix);
  }

  // 해역 하나를 통째로 꾸밈. 부딪히는 바위 목록(solids)과 시야를 가리는 것들(blocks)을 돌려줌
  function build(cfg, bounds, islands, spots, spotR) {
    snap = true; const token = ++buildId, R = REGIONS[cfg.id] || REGIONS.lake, hw = cfg.width / 2, hh = cfg.height / 2, rnd = seeded(R.no * 17 + 3), items = [], solids = [], blocks = []; // blocks: 시야를 가리는 원기둥 { x, z, r, h, small }. 섬은 땅과 그 위의 나무·바위가 따로 들어 있어 높이가 실제와 가까움
    near.children.forEach(m => m.isInstancedMesh && m.dispose()); near.clear(); movers = []; foamList = []; beams = [];
    buildBackdrop(cfg.id, R, hw, hh, token); dressRegion(R);
    if (!fishAsked) { fishAsked = true; loadTexture('./img/fish/fish_shadow.png', t => { fishTex.value = t; }); }
    const put = (name, x, z, o = {}) => { items.push({ name, x, z, ...o }); const T = TALL[name], s = o.s || 1; if (T) blocks.push({ x, z, r: T[1] * s, h: (o.y || 0) + T[0] * (o.sy || s), small: !!T[2] }); const w = { buoy: 'buoy_lamp', pier_props: 'pier_lamp', lobby: 'lobby_lamp' }[name]; if (w) items.push({ name: w, x, z, ...o, tint: undefined }); };
    const R2 = (a, b) => a + rnd() * (b - a);
    // 비어 있는 자리인지: 포인트 · 섬 · 부두 앞 · 가운데 뱃길은 비워 둠
    const free = (x, z, r) => Math.abs(x) > r + 7 && Math.abs(x) < hw + 40 && spots.every(s => Math.hypot(s.x - x, s.z - z) > spotR + r + 2) && islands.every(s => Math.hypot(s.x - x, s.z - z) > s.radius + r + 6) && solids.every(s => Math.hypot(s.x - x, s.z - z) > s.radius + r + 6) && Math.hypot(x, z - bounds.southZ + 14) > r + 26;
    const solid = (x, z, r) => { solids.push({ x, z, radius: r }); foamList.push([x, z, r]); };
    const rockTint = () => _c.set(R.stone).multiplyScalar(R2(0.86, 1.06)).getHex(), pick = (...a) => a[Math.floor(rnd() * a.length)];
    const isle = (x, z, r, h) => { const o = { s: r * 0.98, sy: h * 0.95, ry: R2(0, 6.28), y: -0.1 }; put(pick('shelf_a', 'shelf_b'), x, z, { ...o, tint: rockTint() }); put('isle_top', x, z, { ...o, tint: 0xffffff }); foamList.push([x, z, r]); blocks.push({ x, z, r: r * 1.05, h: h * 0.38 }); };
    const topY = h => h * 0.95 * 0.33;
    const grow = (x, z, r, h, n) => {   // 섬 위에 해역에 맞는 것들을 심음
      for (let i = 0; i < n; i++) {
        const a = R2(0, 6.28), q = Math.sqrt(rnd()) * r * 0.56, px = x + Math.cos(a) * q, pz = z + Math.sin(a) * q, y = topY(h) - 0.35, ry = R2(0, 6.28), s = R2(0.8, 1.25);
        const spire = (names, k) => put(pick(...names), px, pz, { y: y - 1, ry, s: s * r * k, tint: rockTint() }), lit = R2(0.86, 1.12);
        if (cfg.id === 'lake' || cfg.id === 'farm') rnd() < 0.65 ? put('tree', px, pz, { y, ry, s: s * 0.95, lit }) : put('pine', px, pz, { y, ry, s, lit });
        else if (cfg.id === 'river') i % 4 === 3 ? spire(['cliff_a', 'cliff_b'], 0.06) : put('pine', px, pz, { y, ry, s: s * 1.2, lit });
        else if (cfg.id === 'coral') put('palm', px, pz, { y, ry, s: s * 1.05, lit });
        else if (cfg.id === 'cobalt') rnd() < 0.62 ? spire(['cliff_a', 'cliff_b', 'cliff_c'], 0.075) : put('tree', px, pz, { y, ry, s: s * 0.72, lit });
        else if (cfg.id === 'tempest') spire(['cliff_a', 'cliff_a', 'cliff_b'], 0.08);
        else if (cfg.id === 'volcano') spire(['basalt', 'cliff_b', 'cliff_c'], 0.075);
        else i % 3 === 0 ? put('crystal', px, pz, { y: y - 0.3, ry, s: s * r * 0.075, tint: pick(0x7fe0ff, 0xa79bff, 0x8fffe6) }) : i % 3 === 1 ? spire(['cliff_a', 'cliff_b'], 0.06) : put('snowpine', px, pz, { y, ry, s, lit });
      }
    };

    // 부두가 있는 항구 (남쪽)
    { const z = bounds.harborZ; put('shelf_harbor', 0, z, { s: 17.5, sy: 6.6, tint: rockTint(), y: -0.3 }); put('isle_top', 0, z, { s: 17.5, sy: 6.6, tint: 0xffffff, y: -0.3 }); foamList.push([0, z, 17.5]);
      put('pier', 0, z, { tint: { volcano: 0x9c8478, tempest: 0xa9a196, aurora: 0xbcc6dc }[cfg.id] }); put('pier_props', 0, z); blocks.push({ x: 0, z, r: 18, h: 2.4 }, ...[-16, -20].map(d => ({ x: 0, z: z + d, r: 3.9, h: 5.4 })));
      put('lobby', 0, bounds.southZ - LOBBY_Z, { tint: { volcano: 0xb79c90, tempest: 0xb9b1a6, aurora: 0xc6cfe2 }[cfg.id] });
      put('lighthouse', -7.2, z + 1, { y: 1.6, ry: 2.6 }); put('hut', 6.2, z - 0.5, { y: 1.9, ry: Math.PI - 0.25 }); beams.push([-7.2, 13.0, z + 1]);
      const deco = { lake: 'tree', farm: 'tree', river: 'pine', coral: 'palm', cobalt: 'tree', tempest: 'cliff_c', volcano: 'cliff_c', aurora: 'snowpine' }[cfg.id], stone = deco === 'cliff_c';
      [[1.5, 8, 0.8], [-12, -3, 0.62], [11.5, 5, 0.75], [-4, 9.5, 0.7]].forEach(([x, dz, s], i) => put(deco, x, z + dz, { y: stone ? 1.4 : 1.7, s: stone ? s * 0.62 : s, ry: i * 1.7, tint: stone ? rockTint() : undefined, lit: 0.95 + i * 0.04 })); }

    // 항로의 섬들
    islands.slice(1).forEach((s, i) => { const r = s.radius - 2, h = Math.max(6.4, r * R2(0.42, 0.62) * R.hill); /* 작은 섬도 파도에 잠기지 않게 */ isle(s.x, s.z, r, h); grow(s.x, s.z, r, h, r > 12 ? 6 : 3);
      for (let k = 0; k < 2; k++) { const a = R2(0, 6.28); put('cliff_c', s.x + Math.cos(a) * r * 0.97, s.z + Math.sin(a) * r * 0.97, { s: r * R2(0.09, 0.15), ry: a, y: 0.2, tint: rockTint() }); } });

    // 물 위의 소품과 암초
    const scatter = (n, r, fn, inner = 0) => { for (let i = 0, tries = 0; i < n && tries < n * 14; tries++) { const x = R2(-hw - 10, hw + 10), z = R2(-hh, bounds.southZ - 26), side = Math.sign(x) || 1; if (Math.abs(x) < inner || !free(x, z, r)) continue; fn(x, z, side, i); i++; } };
    const area = hw * hh / 1000, reef = (n, lo, hi, ...names) => scatter(n, hi * 3.2, (x, z) => { const s = R2(lo, hi); put(names.length ? pick(...names) : pick('cliff_a', 'cliff_b'), x, z, { s, ry: R2(0, 6.28), rz: R2(-0.08, 0.08), y: -0.8 * s, tint: rockTint() }); solid(x, z, s * 3.1); });
    if (cfg.id === 'farm') [[-11, -32], [11, -32], [-22, -40], [22, -40]].forEach(([x, z], i) => put('buoy', x, bounds.southZ + z, { float: 1, s: 0.8, tint: i % 2 ? 0xe04a38 : 0xffc130 }));
    if (cfg.id === 'lake') { scatter(16, 3, (x, z) => put('lily', x, z, { s: R2(0.8, 1.25), ry: R2(0, 6), float: 0.35 })); scatter(12, 2, (x, z) => put('reed', x, z, { y: -0.25, ry: R2(0, 6), s: R2(0.8, 1.35), lit: R2(0.9, 1.1) }), hw * 0.55); reef(4, 0.7, 1.1, 'cliff_c'); }
    if (cfg.id === 'river') { reef(9, 1.0, 1.9); reef(6, 0.8, 1.3, 'cliff_c'); scatter(8, 2, (x, z) => put('reed', x, z, { y: -0.25, ry: R2(0, 6), s: R2(0.8, 1.35), lit: R2(0.9, 1.1) }), hw * 0.6); }
    if (cfg.id === 'coral') { scatter(26, 4, (x, z, sd, i) => put('coral', x, z, { y: -1.0, s: R2(0.8, 1.3), ry: R2(0, 6), hue: [0, -0.62, 0.62, -0.28][i % 4], lit: R2(0.95, 1.15) })); reef(5, 0.8, 1.2, 'cliff_c'); scatter(4, 3, (x, z, sd, i) => put('buoy', x, z, { float: 1, s: 0.9, tint: i % 2 ? 0xffc23d : 0xe0523f })); }
    if (cfg.id === 'cobalt') { for (let i = 0; i < 12; i++) { const sd = i % 2 ? 1 : -1, z = bounds.southZ - 40 - Math.floor(i / 2) * (hh * 0.30), x = sd * (15 + (i % 3) * 3); if (free(x, z, 2)) put('buoy', x, z, { float: 1, s: 1.15, tint: sd > 0 ? 0xe04a38 : 0xffc130 }); }
      scatter(4, 14, (x, z, sd, i) => { put('ship', x, z, { float: 0.6, s: R2(1.15, 1.6), ry: R2(-0.6, 0.6) + (i % 2 ? Math.PI : 0) }); solids.push({ x, z, radius: 9 }); }); reef(8, 1.0, 2.1); reef(5, 0.9, 1.4, 'cliff_c'); }
    if (cfg.id === 'tempest') { reef(20, 1.2, 2.7); scatter(4, 12, (x, z) => { put('wreck', x, z, { s: R2(1.1, 1.6), ry: R2(0, 6.28), rx: R2(-0.35, 0.35), rz: R2(-0.2, 0.2), y: 0.3 }); solid(x, z, 9); }); scatter(7, 3, (x, z) => put('buoy', x, z, { float: 1.6, s: 1.15, tint: 0xffb52e })); }
    if (cfg.id === 'volcano') { reef(16, 1.0, 1.9, 'basalt', 'cliff_b'); reef(14, 1.0, 2.0); scatter(3, 20, (x, z) => { put('ribs', x, z, { s: R2(1.0, 1.35), ry: R2(-0.5, 0.5), y: -1.6 }); }); }
    if (cfg.id === 'aurora') { reef(9, 1.0, 1.9, 'crystal'); reef(8, 1.0, 1.8); for (let i = 0; i < 10; i++) { const sd = i % 2 ? 1 : -1, z = bounds.southZ - 46 - Math.floor(i / 2) * (hh * 0.36), x = sd * 25; if (free(x, z, 4)) { put(i % 4 === 3 ? 'pillar_b' : 'pillar', x, z, { s: 1.15, y: -0.35, ry: sd * 0.12 + R2(-0.1, 0.1) }); solid(x, z, 3.6); } } scatter(5, 5, (x, z) => { put('pillar_b', x, z, { s: 1.05, y: -0.5 - 1.2 * rnd(), ry: rnd() * 6, rz: R2(-0.12, 0.12), rx: R2(-0.1, 0.1) }); solid(x, z, 3.6); }); }
    items.forEach(it => { if (it.name === 'crystal') it.tint = pick(0x7fe0ff, 0xa79bff, 0x8fffe6); });

    loadModels().then(() => { if (token !== buildId) return; place(items);
      const fm = new THREE.InstancedMesh(ringGeo, foamMat, foamList.length); foamList.forEach(([x, z, r], i) => { _o.position.set(x, 0, z); _o.rotation.set(0, 0, 0); _o.scale.set(r * 1.55, 1, r * 1.55); _o.updateMatrix(); fm.setMatrixAt(i, _o.matrix); });
      fm.frustumCulled = false; fm.renderOrder = 1; near.add(fm); });
    return { solids, blocks };
  }

  // ---------------- 등대 불빛 ----------------
  const beam = new THREE.Mesh(new THREE.ConeGeometry(4, 58, 28, 1, true).translate(0, -29, 0).rotateX(Math.PI / 2), new THREE.ShaderMaterial({ transparent: true, depthWrite: false, side: THREE.DoubleSide, blending: THREE.AdditiveBlending, uniforms: { k: { value: 0 } },
    vertexShader: 'varying float v; varying vec3 n, e; void main(){ v = abs(position.z)/58.; vec4 q = modelViewMatrix*vec4(position,1.); n = normalMatrix*normal; e = -q.xyz; gl_Position = projectionMatrix*q; }', fragmentShader: 'uniform float k; varying float v; varying vec3 n, e; void main(){ float s = abs(dot(normalize(n), normalize(e))); gl_FragColor = vec4(1.,.9,.62, k*pow(1.-v,1.8)*s*s*.24*smoothstep(8.,30.,length(e))); }' }));
  beam.frustumCulled = false; beam.renderOrder = 3; scene.add(beam);
  // 뱃머리에서 앞으로 뻗는 두 줄기 빛. 좌우 경계와 끝단에 자연스러운 알파 페이드 적용
  const beamMat = beam.material.clone(); beamMat.vertexShader = beam.material.vertexShader.replace('/58.', '/44.'); beamMat.fragmentShader = beam.material.fragmentShader.replace('1.-v,1.8', '1.-v,2.15').replace('s*s*.24', 'pow(s,3.0)*.26*smoothstep(1.,.68,v)').replace('smoothstep(8.,30.,length(e))', 'smoothstep(3.,16.,length(e))').replace('1.,.9,.62', '1.,.91,.70').replace('k*pow', 'k*smoothstep(.04,.34,v)*pow');
  const boatBeams = [-1, 1].map(side => { const m = new THREE.Mesh(new THREE.ConeGeometry(5.6, 44, 24, 1, true).translate(0, -22, 0).rotateX(Math.PI / 2), beamMat); m.userData.side = side; m.frustumCulled = false; m.renderOrder = 3; m.visible = false; m.rotation.order = 'YXZ'; scene.add(m); return m; });
  // k: 세기 0~1, at: 빛이 시작되는 두 자리(왼쪽, 오른쪽), gap·front: 배 가운데에서 그 자리까지 옆으로, 앞으로 떨어진 거리
  function boatLight(k, boat, at, show, gap, front, yaw = boat.angle) { // yaw: 낚시 중에는 카메라가 보는 쪽
    U.boatL.value.set(boat.x, boat.z, k, boat.len || 6); U.boatD.value.set(Math.sin(yaw), -Math.cos(yaw)); U.boatH.value.set(gap, front); beamMat.uniforms.k.value = k * 0.62;
    boatBeams.forEach((m, i) => { m.visible = show && k > 0.02; if (m.visible) { m.position.copy(at[i]); m.rotation.set(-0.05, -boat.angle - m.userData.side * 0.085, 0); } });
  }

  // ---------------- 비 · 눈 · 재 · 불씨 · 물보라 ----------------
  const BOX = [80, 38, 80];
  const fall = (geo, mat) => { const m = geo.isLine ? new THREE.LineSegments(geo.g, mat) : new THREE.Points(geo.g, mat); m.frustumCulled = false; m.visible = false; m.renderOrder = 40; scene.add(m); return m; };
  const dropU = () => ({ t: U.t, off: { value: new THREE.Vector3() }, mid: { value: new THREE.Vector3() }, vel: { value: new THREE.Vector3() }, col: { value: new THREE.Color() }, alpha: { value: 0 }, size: { value: 1 }, sway: { value: 0 }, px: { value: 1 } });
  const WRAP = `uniform float t, size, sway, px; uniform vec3 off, mid, vel; vec3 spot(vec3 s){ vec3 b = vec3(${BOX.map(v => v + '.').join(',')}); vec3 p = mod(s*b + off - mid, b) - b*.5; p += mid; p.xz += sway*vec2(sin(t*1.3+s.x*40.), cos(t*1.1+s.z*40.)); return p; }`;
  const rainN = 3600, rg = new THREE.BufferGeometry(), rp = new Float32Array(rainN * 6), re = new Float32Array(rainN * 2);
  for (let i = 0; i < rainN; i++) { const a = [Math.random(), Math.random(), Math.random()]; rp.set(a, i * 6); rp.set(a, i * 6 + 3); re[i * 2 + 1] = 1; }
  rg.setAttribute('position', new THREE.BufferAttribute(rp, 3)); rg.setAttribute('end', new THREE.BufferAttribute(re, 1));
  const rain = fall({ isLine: true, g: rg }, new THREE.ShaderMaterial({ transparent: true, depthWrite: false, uniforms: dropU(),
    vertexShader: `${WRAP} attribute float end; varying float a; void main(){ vec3 p = spot(position) - vel*end*.045; a = 1.-end; gl_Position = projectionMatrix*viewMatrix*vec4(p,1.); }`,
    fragmentShader: 'uniform vec3 col; uniform float alpha; varying float a; void main(){ gl_FragColor = vec4(col, alpha*(.35+.65*a)); }' }));
  const flakeN = 5200, fg = new THREE.BufferGeometry(), fp = new Float32Array(flakeN * 3).map(() => Math.random()); fg.setAttribute('position', new THREE.BufferAttribute(fp, 3));
  const flake = fall({ g: fg }, new THREE.ShaderMaterial({ transparent: true, depthWrite: false, uniforms: { ...dropU(), low: { value: 0 } },
    vertexShader: `${WRAP} uniform float low; varying float a; void main(){ vec3 p = spot(position); if (low>.5) p.y = pow(position.y, 2.2)*7.; vec4 v = viewMatrix*vec4(p,1.); a = smoothstep(1.5,6.,-v.z)*(.45+.55*fract(position.x*91.7)); gl_PointSize = clamp(size*px*(.5+fract(position.z*57.3))*300./-v.z, 1., 26.*px); gl_Position = projectionMatrix*v; }`,
    fragmentShader: 'uniform vec3 col; uniform float alpha; varying float a; void main(){ float r = length(gl_PointCoord-.5); gl_FragColor = vec4(col, alpha*a*smoothstep(.5,.12,r)); }' }));
  // 종류별: 속도(x,y,z) 색 진하기 크기 흔들림
  const FALL = { rain: [-15, -64, 6, 0xd4e8f2, 0.55], spray: [-34, -1.5, 14, 0xf2fbff, 0.42, 0.34, 0.5, 1], ash: [-5, -3.2, 3, 0x2e2826, 0.92, 0.42, 1.4], ember: [-9, -9, 5, 0xff7a2a, 1, 0.36, 1.2], snow: [-6, -4.6, 3, 0xffffff, 0.95, 0.50, 1.3], blizzard: [-40, -10, 16, 0xf4faff, 0.95, 0.62, 0.8] };

  // ---------------- 번개 ----------------
  const boltGeo = new THREE.BufferGeometry(); boltGeo.setAttribute('position', new THREE.BufferAttribute(new Float32Array(90 * 9 * 2), 3));
  const bolt = new THREE.Mesh(boltGeo, new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, side: THREE.DoubleSide, fog: false, depthWrite: false, blending: THREE.AdditiveBlending })); bolt.frustumCulled = false; bolt.visible = false; bolt.renderOrder = 4; scene.add(bolt);
  let flash = 0, nextBolt = 4, boltLife = 0;
  function strike(yaw, tint, dim) {
    const a = yaw + (Math.random() - 0.5) * 1.1, D = 380, bx = camera.position.x + Math.sin(a) * D, bz = camera.position.z - Math.cos(a) * D, rx = Math.cos(a), rz = Math.sin(a), arr = boltGeo.attributes.position.array; let k = 0;
    const seg = (x0, y0, x1, y1, w0, w1) => { if (k + 18 > arr.length) return; const q = [[x0 - w0, y0], [x0 + w0, y0], [x1 + w1, y1], [x0 - w0, y0], [x1 + w1, y1], [x1 - w1, y1]]; for (const [u, y] of q) { arr[k++] = bx + rx * u; arr[k++] = y; arr[k++] = bz + rz * u; } };
    const run = (x, y, yEnd, w, n, drift, fork) => { const dy = (y - yEnd) / n; for (let i = 0; i < n; i++) { const nx = x + (Math.random() - 0.5) * dy * 1.5 + drift, ny = y - dy, nw = w * (1 - 0.6 / n); seg(x, y, nx, ny, w, nw); if (fork && Math.random() < 0.28) run(nx, ny, ny - 30 - Math.random() * 40, w * 0.45, 5, (Math.random() - 0.5) * 9, false); x = nx; y = ny; w = nw; } };
    run((Math.random() - 0.5) * 30, 175, 0, 1.25, 17, 0, true); arr.fill(0, k); boltGeo.attributes.position.needsUpdate = true;
    U.flashC.value.set(tint || 0xc8e4ff); bolt.material.color.set(tint || 0xe6f3ff); boltLife = 0.30; flash = dim ? 0 : 0.8 + Math.random() * 0.25;
    setTimeout(() => onThunder?.(0.55 + Math.random() * 0.45), 350 + Math.random() * 1100);
  }

  // ---------------- 매 프레임 ----------------
  const mixW = { cover: 0.4, chop: 0 }, drift = new THREE.Vector3(), driftR = new THREE.Vector3(), _v = new THREE.Vector3(); let fallNow = 0, fallKind = '', snap = false;
  function update(dt, elapsed, S) {   // S: { cfg, lv, blend, orbC, boat, yaw, noFlash, live }
    const R = REGIONS[S.cfg.id] || REGIONS.lake, lv = S.lv, B = S.blend, W = R.weather[lv] || CALM, k = snap ? 1 : Math.min(1, dt * 1.6); now = elapsed;
    // 파도와 구름은 서서히 바뀜
    mixW.cover += (Math.min(1.12, [R.cloud, Math.max(0.78, R.cloud + 0.2), 1.12][lv]) - mixW.cover) * k;
    mixW.chop += ((S.cfg.id === 'tempest' ? [0.45, 1.05, 1.7] : [0, 1, 1.6])[lv] - mixW.chop) * k;
    U.t.value = elapsed; U.amp.value += (S.amp - U.amp.value) * k; U.chop.value = mixW.chop; U.cover.value = mixW.cover; U.foamK.value += ((S.fishing ? 0.38 : 1) - U.foamK.value) * Math.min(1, dt * 3); // 낚시 중에는 물고기가 잘 보이게 거품을 줄임
    U.wind.value.x += dt * (0.0022 + 0.010 * mixW.chop); U.wind.value.y += dt * (0.0009 + 0.003 * mixW.chop);
    // 번개
    if (W.bolt && S.live) { nextBolt -= dt * W.bolt; if (nextBolt <= 0) { nextBolt = 4 + Math.random() * 7; strike(S.yaw, W.tint, S.noFlash); } }
    flash = Math.max(0, flash - dt * 3.4); boltLife -= dt; bolt.visible = boltLife > 0 && !S.noFlash; bolt.material.opacity = Math.min(1, boltLife * 6) * (Math.random() < 0.25 ? 0.5 : 1);

    U.hor.value.copy(B.fog); U.top.value.copy(B.sky); U.sunC.value.copy(B.sunC); U.dens.value = B.fogD; U.uVolcano.value = B.volcano; U.uAurora.value = B.aurora; U.uStorm.value = B.storm; U.uFlash.value = flash;
    U.cloudC.value.copy(B.cloudC); U.cloudEm.value.copy(B.cloudEm);
    // 원래 밤인 해역이 아니면 밤에는 물과 구름도 어둡게
    const dusk = 1 - 0.66 * Math.max(0, Math.min(1, (B.night - S.base.nightFloor) / 0.92)); U.cloudC.value.multiplyScalar(dusk * dusk + 0.04); U.cloudEm.value.multiplyScalar(dusk);
    const el = Math.max(0.10, Math.min(0.42, B.orbY / 330)); U.sun.value.set(0.52, el, -0.84).normalize();
    skyMat.uniforms.orbC.value.copy(S.orbC); skyMat.uniforms.orb.value = Math.max(0, 1 - B.storm * 1.5); skyMat.uniforms.night.value = B.night;
    const wl = Math.max(B.waterDeep.r, B.waterDeep.g, B.waterDeep.b), wk = Math.max(0, Math.min(1, (wl - 0.08) / 0.34)); // 밝은 바다일수록 골을 더 깊게 해서 물이 두꺼워 보이게 함
    waterMat.uniforms.deep.value.copy(B.waterDeep).multiplyScalar(0.90 - 0.36 * wk); waterMat.uniforms.surf.value.copy(B.waterSurf).multiplyScalar(0.97 - 0.09 * wk);
    U.dusk.value = 0.25 + 0.75 * dusk; waterMat.uniforms.deep.value.multiplyScalar(dusk); waterMat.uniforms.surf.value.multiplyScalar(dusk);
    // 배경 그림은 그 해역의 평소 밝기를 1로 두고 시간·날씨에 따라 물듦
    const vis = S.base, lum = (c1, i1, c2, i2, key) => c1[key] * i1 * 0.6 + c2[key] * i2 * 0.5; for (const ch of ['r', 'g', 'b']) {
      const a = lum(B.hSky, B.hI, B.sunC, B.sunI, ch), b = lum(_c.set(vis.hSky), vis.hI, _c2.set(vis.sunC), vis.sunI, ch); U.tint.value[ch] = Math.max(0.10, Math.min(1.35, a / Math.max(0.02, b))); }

    sky.position.copy(camera.position); water.position.set(Math.round(camera.position.x / 4) * 4, 0, Math.round(camera.position.z / 4) * 4);
    for (const m of farList) m.rotation.y = Math.atan2(camera.position.x - m.position.x, camera.position.z - m.position.z);
    const touched = new Set(); for (const [m, i, it] of movers) { setMatrix(m, i, it, elapsed); touched.add(m); } touched.forEach(m => { m.instanceMatrix.needsUpdate = true; });
    boatShade.position.set(S.boat.x, 0, S.boat.z); boatShade.rotation.y = -(S.fishing ? S.yaw : S.boat.angle); { const L = S.boat.len || 6; boatShade.scale.set(L * 0.42, 1, L * 0.74); } boatShade.visible = S.boatOn !== false; updateWake(dt, S.boat, !S.fishing);
    const lampOn = Math.min(1, Math.max(0, B.lamp - 0.6)); U.lampK.value = 0.12 + 0.88 * lampOn; beam.visible = lampOn > 0.02 && beams.length > 0; if (beam.visible) { beam.position.set(...beams[0]); beam.rotation.y = elapsed * 0.55; beam.material.uniforms.k.value = lampOn; }

    // 내리는 것들
    const kind = W.kind || ''; if (snap) { fallKind = kind; fallNow = W.n || 0; snap = false; } const want = kind && kind === fallKind ? W.n : 0; fallNow += (want - fallNow) * Math.min(1, dt * 2.2); if (kind !== fallKind && fallNow < 0.05) { fallKind = kind; drift.set(0, 0, 0); }
    const F = FALL[fallKind], isRain = fallKind === 'rain'; rain.visible = isRain && fallNow > 0.02; flake.visible = !!F && !isRain && fallNow > 0.02;
    _v.set(camera.position.x + Math.sin(S.yaw) * 30, 20, camera.position.z - Math.cos(S.yaw) * 30);
    const m = isRain ? rain : flake; if (F && m.visible) { const u = m.material.uniforms; drift.x += F[0] * dt; drift.y += F[1] * dt; drift.z += F[2] * dt; u.off.value.copy(drift); u.mid.value.copy(_v); u.vel.value.set(F[0], F[1], F[2]);
      u.col.value.set(F[3]); if (!/ember/.test(fallKind)) u.col.value.multiplyScalar(0.55 + 0.45 * Math.min(1, U.tint.value.g)); u.alpha.value = F[4] * Math.min(1, fallNow * 1.6); u.size.value = F[5] || 1; u.sway.value = F[6] || 0; u.px.value = renderer.getPixelRatio() * renderer.domElement.clientHeight / 1080; if (u.low) u.low.value = F[7] || 0;
      const n = Math.floor((isRain ? rainN : flakeN) * Math.min(1, fallNow) * quality.drops); m.geometry.setDrawRange(0, isRain ? n * 2 : n); m.material.blending = fallKind === 'ember' ? THREE.AdditiveBlending : THREE.NormalBlending; }
    return { flash, rain: isRain ? fallNow : 0, wind: Math.min(1, mixW.chop / 1.6) };
  }
  const _c2 = new THREE.Color();

  // ---------------- 갈매기: 위에서 본 그림을 입힌 판을 어깨와 손목에서 접어 날갯짓 ----------------
  const gullGeo = (() => { const X = [-1, -.8, -.62, -.44, -.28, -.15, -.07, 0, .07, .15, .28, .44, .62, .8, 1], Z = 9, p = [], uv = [], idx = [];
    for (const under of [0, 1]) { const o = p.length / 3; for (let i = 0; i <= Z; i++) for (const x of X) { const v = i / Z, body = Math.max(0, 1 - Math.abs(x) / .13), len = Math.sin(Math.min(1, v * 1.02) * Math.PI) ** .7; p.push(x, (under ? -.10 : .085) * Math.sqrt(body) * len - (under ? .006 : 0), (v - .5) * 1.09); uv.push(x / 2 + .5, v); }
      const n = X.length; for (let i = 0; i < Z; i++) for (let j = 0; j < n - 1; j++) { const a = o + i * n + j; under ? idx.push(a, a + 1, a + n + 1, a, a + n + 1, a + n) : idx.push(a, a + n + 1, a + 1, a, a + n, a + n + 1); } }
    const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.Float32BufferAttribute(p, 3)); g.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2)); g.setIndex(idx); g.computeVertexNormals(); return g; })();
  const gullTex = { value: null }; let gullAsked = false;
  function makeGull() {
    if (!gullAsked) { gullAsked = true; loadTexture('./img/plant/gull.png', t => { if (t) t.flipY = false; gullTex.value = t; }); }
    const m = new THREE.Mesh(gullGeo, new THREE.ShaderMaterial({ side: THREE.DoubleSide, alphaToCoverage: true, uniforms: { ...U, map: gullTex, flap: { value: 0 }, beat: { value: 1 } },
      vertexShader: `uniform float flap, beat; varying vec2 u; varying vec3 n, w; varying float low; void main(){ u = uv; vec3 p = position, nn = normal; float s = sign(p.x), x = abs(p.x), a = .16 + .62*beat*sin(flap), b = -.18 + .55*beat*sin(flap-1.05);   // 손목은 어깨보다 늦게 따라옴
          float x1 = clamp(x-.09, 0., .42), x2 = max(x-.51, 0.); vec2 q = vec2(min(x,.09), 0.) + x1*vec2(cos(a), sin(a)) + x2*vec2(cos(a+b), sin(a+b)); p.x = s*q.x; p.y += q.y; float an = x > .51 ? a+b : x > .09 ? a : 0.; nn = normalize(vec3(nn.x*cos(an)-s*sin(an)*nn.y, nn.y*cos(an)+s*sin(an)*nn.x, nn.z));
          low = normal.y < 0. ? 1. : 0.; vec4 g = modelMatrix*vec4(p,1.); w = g.xyz; n = normalize(mat3(modelMatrix)*nn); gl_Position = projectionMatrix*viewMatrix*g; }`,
      fragmentShader: `uniform sampler2D map; uniform vec3 hor, tint, sun; uniform float dens; varying vec2 u; varying vec3 n, w; varying float low; void main(){ vec4 k = texture2D(map, u); if (k.a < .1) discard; vec3 c = pow(k.rgb/k.a, vec3(2.2));
          float dark = 1.-smoothstep(.02,.10,dot(c,vec3(.33))); c = mix(c, mix(vec3(.80,.83,.86), c, dark), low*.85);              // 아랫면은 희고 날개 끝만 검음
          c *= tint*(low > .5 ? .74 : .98 + .16*n.y); vec3 q = cameraPosition-w; gl_FragColor = vec4(mix(hor, c, exp(-dens*dens*dot(q,q)*.6)), clamp((k.a-.45)/max(fwidth(k.a),.02)+.5, 0., 1.)); if (gl_FragColor.a < .05) discard;
          #include <colorspace_fragment>
        }` }));
    m.onBeforeRender = () => { m.material.uniforms.map.value = gullTex.value; }; m.scale.setScalar(1.5); return m;
  }
  const gullReady = () => !!gullTex.value;

  // ---------------- 그림자와 품질 ----------------
  function setQuality(key, sunLight) {
    quality = QUALITY[key] || QUALITY.high; skyMat.defines.Q = waterMat.defines.Q = quality.detail; U.noise.value.anisotropy = [1, 2, 4][quality.detail]; U.noise.value.needsUpdate = true; renderer.setPixelRatio(Math.min(window.devicePixelRatio, quality.px));
    const on = quality.shadow > 0; renderer.shadowMap.enabled = on; renderer.shadowMap.type = THREE.PCFSoftShadowMap; sunLight.castShadow = on;
    if (on) { const s = sunLight.shadow, c = s.camera; s.mapSize.set(quality.shadow, quality.shadow); c.left = c.bottom = -62; c.right = c.top = 62; c.near = 10; c.far = 330; c.updateProjectionMatrix(); sunNear = null; s.bias = -0.0006; s.normalBias = 0.12; s.map?.dispose(); s.map = null; }
    scene.traverse(o => { if (o.material) for (const mt of [].concat(o.material)) mt.needsUpdate = true; });
  }
  let sunNear = null;
  function aimSun(light, x, z, lobby = false) {
    if (sunNear !== lobby && light.shadow) { sunNear = lobby; const c = light.shadow.camera, r = lobby ? 15 : 62; c.left = c.bottom = -r; c.right = c.top = r; c.updateProjectionMatrix(); light.shadow.normalBias = lobby ? 0.02 : 0.12; light.shadow.radius = lobby ? 5 : 1; }
    if (lobby) { light.position.set(x - 62, 120, z + 66); light.target.position.set(x, 0, z); light.target.updateMatrixWorld(); return; } // 부두에서는 왼쪽 앞에서 비춰 그림의 빛 방향과 맞춤
    const q = 124 / 512, sx = Math.round(x / q) * q, sz = Math.round(z / q) * q; light.position.set(sx + 95, 128, sz + 40); light.target.position.set(sx, 0, sz); light.target.updateMatrixWorld(); }

  return { U, water: waterMat.uniforms, sea: water, wave, build, showLobby, calmPier, renderMirror, reflect, tint: U.tint, makeGull, gullReady, update, makeSpot, makeDrift, makeGiant, boatLight, setQuality, aimSun, strike, setDeep: (d, s) => { waterMat.uniforms.deep.value.setHex(d); waterMat.uniforms.surf.value.setHex(s); }, get ready() { return ready; } };
}
