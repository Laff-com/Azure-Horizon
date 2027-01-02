// 낚시할 때 물속에 보이는 물고기(3D). 어종과 상관없이 모두 같은 모습이고 크기만 다름
// 물고기를 따로 그려 두고(RT), 바다 셰이더(world.js의 swimT)가 그것을 물결에 일렁이게 해서 물빛·반사·거품 아래에 섞음. 그래서 정말 물속에 있는 것처럼 보임
import * as THREE from 'three';
import { WAVE, RIPPLE, swim, QUALITY } from './world.js';

// ---------- 모양 ----------
// 몸: [코에서 떨어진 정도, 등 높이, 배 깊이, 반 폭]. 몸길이(꼬리 끝까지)를 1로 봄
const BODY = [[0, 0, 0, 0], [0.006, 0.011, 0.010, 0.010], [0.025, 0.027, 0.023, 0.022], [0.060, 0.049, 0.040, 0.036], [0.110, 0.077, 0.064, 0.052], [0.170, 0.103, 0.087, 0.064], [0.250, 0.125, 0.108, 0.073], [0.340, 0.133, 0.117, 0.074],
  [0.440, 0.125, 0.111, 0.069], [0.540, 0.104, 0.093, 0.058], [0.630, 0.077, 0.069, 0.044], [0.710, 0.052, 0.047, 0.030], [0.780, 0.034, 0.032, 0.018], [0.830, 0.029, 0.028, 0.011], [0.862, 0.031, 0.030, 0.005]];
const END = BODY.at(-1)[0];
// 점 사이를 매끄럽게 이음 (넘치지 않는 3차 곡선)
function curve(k) {
  const n = BODY.length, x = BODY.map(b => b[0]), y = BODY.map(b => b[k]), d = [], m = [];
  for (let i = 0; i < n - 1; i++) d.push((y[i + 1] - y[i]) / (x[i + 1] - x[i]));
  for (let i = 0; i < n; i++) m.push(i === 0 ? d[0] : i === n - 1 ? d[n - 2] : d[i - 1] * d[i] <= 0 ? 0 : 2 / (1 / d[i - 1] + 1 / d[i]));
  return (s) => { let i = 0; while (i < n - 2 && s > x[i + 1]) i++; const h = x[i + 1] - x[i], t = Math.max(0, Math.min(1, (s - x[i]) / h)), u = 1 - t; return u * u * (1 + 2 * t) * y[i] + t * u * u * h * m[i] + t * t * (3 - 2 * t) * y[i + 1] - t * t * u * h * m[i + 1]; };
}
// info: [코에서 떨어진 정도, 종류(0 몸, 1 지느러미, 2 가슴지느러미), 몸은 위아래(-1~1)·지느러미는 뿌리에서 끝(0~1)]
function buildFish() {
  const top = curve(1), low = curve(2), wide = curve(3), P = [], I = [], idx = [], put = (s, y, z, kind, v) => { P.push(0.5 - s, y, z); I.push(s, kind, v); return P.length / 3 - 1; };
  const N = 46, M = 26; // 몸통
  for (let i = 0; i < N; i++) { const s = END * Math.pow(i / (N - 1), 1.35); for (let j = 0; j < M; j++) { const a = j / M * Math.PI * 2, sn = Math.sin(a), cs = Math.cos(a), lens = 1 - 0.16 * Math.abs(sn) * sn * sn; put(s, sn * (sn > 0 ? top(s) : low(s)) - 0.004 * (1 - s), cs * wide(s) * lens, 0, sn); } }
  for (let i = 0; i < N - 1; i++) for (let j = 0; j < M; j++) { const a = i * M + j, b = i * M + (j + 1) % M, c = a + M, d = b + M; idx.push(a, c, b, b, c, d); }
  // 지느러미: 살(뿌리 → 끝)을 이어 붙인 막
  const fin = (rays, kind = 1, rows = 5, bulge = 0) => { const at = P.length / 3; rays.forEach(([a, b], i) => { const e = Math.sin(i / (rays.length - 1) * Math.PI); for (let k = 0; k <= rows; k++) { const v = k / rows, q = v * v * 0.35 + v * 0.65; put(a[0] + (b[0] - a[0]) * v, a[1] + (b[1] - a[1]) * q, a[2] + (b[2] - a[2]) * v + bulge * e * Math.sin(v * Math.PI), kind, v); } });
    for (let i = 0; i < rays.length - 1; i++) for (let k = 0; k < rows; k++) { const a = at + i * (rows + 1) + k, b = a + rows + 1; idx.push(a, b, a + 1, a + 1, b, b + 1); } };
  const dorsal = [0.022, 0.066, 0.088, 0.070, 0.082, 0.060, 0.070, 0.048, 0.056, 0.060, 0.056, 0.044, 0.020];
  fin(dorsal.map((h, i) => { const s = 0.285 + i * 0.0335, y = top(s) - 0.012; return [[s, y, 0], [s + 0.012 + h * 0.62, y + 0.008 + h, 0]]; }));
  fin([0.020, 0.052, 0.054, 0.044, 0.030, 0.016].map((h, i) => { const s = 0.615 + i * 0.026, y = -low(s) + 0.006; return [[s, y, 0], [s + 0.010 + h * 0.85, y - 0.006 - h, 0]]; }));
  fin(Array.from({ length: 17 }, (_, i) => { const t = i / 8 - 1, a = Math.abs(t); return [[END - 0.012, t * 0.027, 0], [0.922 + 0.078 * Math.pow(a, 1.5) - 0.012 * (a > 0.97 ? 1 : 0), t * (0.066 + 0.070 * a), 0]]; }), 1, 6);
  for (const z of [1, -1]) {
    fin([0, 1, 2, 3, 4, 5].map(i => { const t = i / 5, l = [0.118, 0.142, 0.138, 0.118, 0.090, 0.060][i]; return [[0.232 + t * 0.006, -0.018 - t * 0.030, z * (wide(0.235) * 0.95)], [0.240 + l * (0.94 - 0.10 * t), -0.030 - 0.020 * t - l * (0.18 + 0.62 * t), z * (wide(0.235) + l * (0.62 - 0.26 * t))]]; }), 2, 5, z * 0.008);
    fin([0, 1, 2, 3].map(i => { const t = i / 3, l = [0.088, 0.090, 0.070, 0.046][i]; return [[0.318 + t * 0.030, -low(0.33) + 0.012, z * 0.020], [0.330 + t * 0.026 + l * 0.78, -low(0.33) - l * (0.62 - 0.12 * t), z * (0.026 + l * 0.38)]]; }), 1, 4);
  }
  const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.Float32BufferAttribute(P, 3)); g.setAttribute('info', new THREE.Float32BufferAttribute(I, 3)); g.setIndex(idx); g.computeVertexNormals(); return g;
}

// ---------- 재질 ----------
// uPh: 꼬리를 흔드는 위상, uAmp: 흔드는 폭, uBend: 돌 때 몸이 휘는 정도, uTint: 분노·빙결의 빛깔과 세기, uA: 짙기
const VERT = `uniform float uPh, uAmp, uBend, uFlap; attribute vec3 info; varying vec3 vN, vW, vI;
  float lat(float s){ float q = s-.20; return uAmp*(.045*(1.-s) + pow(max(s,0.), 1.9))*sin(uPh - s*4.4) + uBend*q*abs(q); }
  void main(){ vec3 p = position; float s = info.x, d = lat(s), dd = (lat(s+.01)-d)/.01, l = inversesqrt(1.+dd*dd), c = l, k = -dd*l; // 몸의 단면을 휜 방향으로 돌림
    if (info.y > 1.5) { float w = info.z*info.z*uFlap; p.y += w*.055; p.x -= abs(w)*.02; }
    vec3 q = vec3(p.x - p.z*k, p.y, d + p.z*c), n = vec3(normal.x*c - normal.z*k, normal.y, normal.x*k + normal.z*c);
    vec4 w = modelMatrix*vec4(q, 1.); vW = w.xyz; vN = normalize(mat3(modelMatrix)*n); vI = info; gl_Position = projectionMatrix*viewMatrix*w; }`;
// 짙기: 깊이 잠길수록 옅어짐. 실루엣의 그림(SHAPE)도 같은 식을 써서 크기와 짙기가 똑같음
const ALPHA = `min(1., uA*(1.-.12*fin - .26*fin*cy)*(1.-.48*(1.-.6*uSee.y)*(1.-exp(-max(depth-1.8-uBig,0.)*.15)))*(1. + .12*uBossVis))`;
const SHAPE = `uniform float uA, uBig, uBossVis; uniform vec2 uSee; varying vec3 vN, vW, vI; void main(){ float fin = step(.5, vI.y), cy = vI.z, depth = max(-vW.y, 0.); gl_FragColor = vec4(${ALPHA}); }`;
const FRAG = `uniform vec3 deep, surf, hor, sun, sunC; uniform sampler2D noise; uniform float t, uStorm, dusk, uA, uSeed, uBig, uBossVis, uSoft; uniform vec2 uSee; uniform vec4 uTint; varying vec3 vN, vW, vI;
  void main(){
    vec3 n = normalize(vN); if (!gl_FrontFacing) n = -n; vec3 v = normalize(cameraPosition - vW); float s = vI.x, fin = step(.5, vI.y), cy = vI.z, up = n.y*.5+.5;
    vec2 b = vec2(s*5.2, cy*.9 + uSeed); float m1 = texture2D(noise, b*.31).a, m2 = texture2D(noise, b*vec2(.9,.5) + .37).b;
    // 몸빛: 등은 어둡고 배는 밝음. 어느 어종인지 알 수 없게 물빛에 가까운 검푸른 색
    vec3 back = vec3(.010,.026,.033), side = vec3(.040,.074,.080), belly = vec3(.17,.215,.205), c = mix(belly, side, smoothstep(-.95,-.30, cy + (m1-.5)*.35)); c = mix(c, back, smoothstep(-.22,.60, cy + (m1-.5)*.75));
    c *= .86 + .30*m2;
    float seen = smoothstep(.16,.30,s)*smoothstep(.86,.74,s); vec2 g = vec2(s*58., asin(clamp(cy,-1.,1.))*9.5); g.x += .5*mod(floor(g.y), 2.); vec2 f = fract(g)-.5; // 비늘
    c *= 1. - .34*seen*smoothstep(.20,.52, length(f*vec2(1.,.86) + vec2(.16,0.)));
    c *= 1. - .55*smoothstep(.010,.0, abs(s - .222 - .026*(1.-cy*cy)))*step(-.8,cy)*step(cy,.75); // 아가미
    float e = length(vec2((s-.083)*1., (cy-.30)*.062)); c = mix(c, vec3(.20,.21,.15), smoothstep(.0165,.0140,e)); c = mix(c, vec3(.002,.004,.006), smoothstep(.0112,.0090,e)); c += vec3(.25)*smoothstep(.0042,.0025,length(vec2(s-.079, (cy-.37)*.062))); // 눈
    if (fin > .5) { float ray = .5+.5*sin(s*330. + cy*18.); c = mix(back*1.5, side*1.15, .35+.35*ray) * (1.15 - .35*cy); }
    // 빛: 물 위에서 내려오는 빛과, 물결을 지나며 모여 등에 일렁이는 빛 그물
    vec2 q = vW.xz*.115; float w1 = 1.-smoothstep(.02,.30, texture2D(noise, q + t*vec2(.018,.012)).b), w2 = 1.-smoothstep(.02,.34, texture2D(noise, q.yx*1.37 - t*vec2(.014,.021)).b), net = (w1*.65 + w2*.55)*smoothstep(-.05,.75,n.y);
    float L = .26 + .62*up*up + .50*max(dot(n, normalize(sun+vec3(0.,.35,0.))), 0.)*(1.-.65*uStorm);
    vec3 amb = surf*1.05 + hor*.36, lit = sunC*.55*(1.-.7*uStorm)*dusk; vec3 col = c*(amb*L*1.9 + lit*L) + (surf*.9 + sunC*.30*dusk)*net*(.075+.70*c.g)*(1.-.6*uStorm);
    vec3 hv = normalize(v + normalize(sun+vec3(0.,.6,0.))); float sheen = pow(max(dot(n,hv),0.), 16.)*(1.-.5*fin)*(.55+.45*m2); col += (sunC*.16*dusk*(1.-.7*uStorm) + hor*.10)*sheen + surf*.10*smoothstep(.35,1.,up)*(1.-fin); // 젖은 비늘에 번지는 빛
    // 물속: 깊을수록, 비스듬히 볼수록 물빛에 잠김. 어두운 바다에서는 몸의 테두리가 물빛으로 옅게 빛나 알아볼 수 있음
    float ndv = abs(dot(n,v)), dim = 1.-smoothstep(.06,.34, dot(surf, vec3(.3,.5,.2))), depth = max(-vW.y, 0.), fog = 1.-exp(-depth*.085/(1.+.5*uBig)); vec3 wat = mix(deep, surf, .22);
    float top = max(wat.r, max(wat.g, wat.b)) + .002, blue = smoothstep(.10,.55, (wat.b-wat.g)/top)*(1.-dim); col *= mix(vec3(1.), wat/top, .30+.45*blue)*(1.-.38*blue); // 몸빛을 그 바다의 색으로 물들임. 푸른 바다에서는 더 어두운 실루엣이 되어 또렷해짐
    col = mix(col, wat, clamp(fog*.55*(1.-uSee.y) + pow(1.-ndv, 3.)*.16*(1.-fin), 0., .92)) * (1.-uSee.x); // uSee: 해역별 대비 (SWIM_SEE)
    // 일반 전투의 보스 실루엣 대비 보강 (잠수·시야 차단 시 uBossVis=0으로 위치 비노출 유지)
    if (uBossVis > .01) {
      float core = smoothstep(.18, .72, ndv) * (1. - .35*fin);
      float rim = pow(1. - ndv, 2.0) * (.55 + .45*fin);
      col *= 1. - .34 * core * uBossVis;
      col += (surf*1.35 + hor*.75 + vec3(.04,.07,.10)) * rim * (.34 + .32*dim) * uBossVis;
    }
    col += (surf*1.6 + hor*.55 + vec3(.010,.022,.030))*dim*(pow(1.-ndv, 2.2)*mix(.40,.55,uSoft) + mix(.05,.16,uSoft)*up*up); // 어두운 바다에서 몸을 살짝 밝힘. uSoft(0~1): 잠수한 보스처럼 덜 보여야 할 때
    col = mix(col, uTint.rgb*(.30+.85*L), uTint.a*.72) + uTint.rgb*pow(1.-ndv, 2.)*uTint.a*.9;
    float a = ${ALPHA};
    gl_FragColor = vec4(col*a, a);
  }`;

// 해역마다 다른 물빛에서 물고기가 잘 보이게 하는 대비. [몸을 누르는 정도, 물빛에 덜 잠기는 정도, 둘레 물에 번지는 빛, 어두울 때(밤·거친 바다 포함) 그 빛에 더하는 정도]
// 밝은 바다는 몸을 눌러 어둡게, 어두운 바다는 둘레 물을 옅게 밝혀 실루엣을 살림. 숫자만 바꾸면 됨
export const SWIM_SEE = {
  lake: [0.50, 0.60, 0.10, 0.60], river: [0.50, 0.62, 0.10, 0.60], coral: [0.50, 0.60, 0.07, 0.60], cobalt: [0.78, 0.78, 0.36, 0.75],
  tempest: [0.66, 0.78, 0.34, 1.30], volcano: [0.64, 0.78, 0.28, 1.15], aurora: [0.68, 0.78, 0.34, 1.10]
};
// 잠수한 보스는 자리를 숨겨야 하므로 깊이 내려갈수록 이 옅은 대비로 바뀜
export const SWIM_HIDE = {
  lake: [0.34, 0.50, 0.05, 0.30], river: [0.36, 0.55, 0.06, 0.30], coral: [0.36, 0.50, 0.03, 0.30], cobalt: [0.66, 0.72, 0.26, 0.40],
  tempest: [0.30, 0.60, 0.10, 0.80], volcano: [0.30, 0.60, 0.08, 0.60], aurora: [0.34, 0.60, 0.10, 0.55]
};

// 섬·바위·나무에 가려진 물고기의 실루엣. reach: 바다의 그물에서 실루엣이 쓰는 범위 (카메라에서 가장 먼 물고기까지 넉넉히)
// a: 짙기, min: 이펙트 투명도가 0%여도 남는 비율, col: 청백색
export const GHOST = { reach: 80, a: 0.55, min: 0.35, col: [0.45, 0.76, 1.0] };

// U: world.js의 공용 값(물빛, 해, 시간), water: 바다 셰이더의 값, sea: 바다의 그물 (실루엣이 같은 그물을 씀), hides(카메라, 자리 {x, z}, 반지름): 그 사이에 지형이 걸칠 만한지
export function createFish3D({ renderer, camera, U, water, sea, hides }) {
  const scene = new THREE.Scene(), pick = (o, k) => ({ [k]: o[k] }), uni = { ...pick(U, 't'), ...pick(U, 'noise'), ...pick(U, 'hor'), ...pick(U, 'sun'), ...pick(U, 'sunC'), ...pick(U, 'uStorm'), ...pick(U, 'dusk'), deep: water.deep, surf: water.surf,
    uPh: { value: 0 }, uAmp: { value: 0.1 }, uBend: { value: 0 }, uFlap: { value: 0 }, uSeed: { value: 0 }, uBig: { value: 0 }, uBossVis: { value: 0 }, uSoft: { value: 0 }, uSee: { value: new THREE.Vector2() }, uA: { value: 0.98 }, uTint: { value: new THREE.Vector4() } };
  const fish = new THREE.Mesh(buildFish(), new THREE.ShaderMaterial({ uniforms: uni, vertexShader: VERT, fragmentShader: FRAG, side: THREE.DoubleSide, blending: THREE.NoBlending })); fish.frustumCulled = false; fish.rotation.order = 'YZX'; scene.add(fish);
  // 실루엣: 물고기만 따로 그린 그림(mask, 물속 이펙트 없음)을 물결을 따라 출렁이는 면에 입히고, 그 면보다 앞에 무언가 있는 픽셀에만(GreaterDepth) 칠함.
  // 높은 파도는 뒤쪽 수면도 가리므로, 바다가 보이는 픽셀을 스텐실에 1로 적어 두고 그 자리는 건너뜀. 그래서 빈 바다에서는 나타나지 않음 (화면에 스텐실이 있어야 함)
  Object.assign(sea.material, { stencilWrite: true, stencilRef: 1, stencilZPass: THREE.ReplaceStencilOp });
  const alone = new THREE.Scene(), twin = new THREE.Mesh(fish.geometry, new THREE.ShaderMaterial({ uniforms: uni, vertexShader: VERT, fragmentShader: SHAPE, side: THREE.DoubleSide, blending: THREE.NoBlending })); twin.frustumCulled = alone.matrixWorldAutoUpdate = false; alone.add(twin); // 자리는 fish의 것을 그대로 씀
  const gu = { ...pick(U, 't'), ...pick(U, 'amp'), ...pick(U, 'chop'), ...pick(U, 'calm'), ...pick(U, 'noise'), ...pick(U, 'dusk'), swimB: water.swimB, mask: { value: null }, crop: { value: new THREE.Vector4() }, gA: { value: 0 }, tint: { value: new THREE.Color(...GHOST.col) } };
  const net = new THREE.BufferGeometry(), at = sea.geometry.attributes.position, ix = sea.geometry.index.array, near = (i) => Math.max(Math.abs(at.getX(i)), Math.abs(at.getZ(i))) < GHOST.reach, tri = []; // 바다 그물의 가운데만
  for (let i = 0; i < ix.length; i += 3) if (near(ix[i]) && near(ix[i + 1]) && near(ix[i + 2])) tri.push(ix[i], ix[i + 1], ix[i + 2]);
  net.setAttribute('position', at); net.setIndex(tri);
  const ghost = new THREE.Mesh(net, new THREE.ShaderMaterial({ defines: { Q: 2 }, uniforms: gu, depthTest: true, depthFunc: THREE.GreaterDepth, depthWrite: false, transparent: true, fog: false, stencilWrite: true, stencilRef: 1, stencilFunc: THREE.NotEqualStencilFunc, stencilZPass: THREE.ReplaceStencilOp,
    vertexShader: `${WAVE} varying vec3 w; varying vec4 cp; void main(){ vec4 p = modelMatrix*vec4(position, 1.); w = vec3(p.x, p.y + wave(p.xz), p.z); gl_Position = cp = projectionMatrix*viewMatrix*vec4(w, 1.); }`,
    fragmentShader: `uniform sampler2D noise, mask; uniform float swimB, gA, dusk; uniform vec3 tint; uniform vec4 crop; varying vec3 w; varying vec4 cp; ${WAVE}
      void main(){
        vec2 o = (cp.xy/cp.w*.5+.5 - crop.xy)/crop.zw; if (min(o.x,o.y) < 0. || max(o.x,o.y) > 1.) discard; // 물고기 둘레만
        vec2 p = w.xz; ${RIPPLE}
        ${swim('mask', (q) => `(${q}-crop.xy)/crop.zw`)} if (F.a < .02) discard; // 짙기도 물속에서와 같은 F.a라 크기가 똑같음
        gl_FragColor = vec4(tint*(.30+.70*dusk), F.a*gA);
        #include <colorspace_fragment>
      }` })); ghost.frustumCulled = false; ghost.visible = false; ghost.renderOrder = 6; sea.add(ghost); // 불투명한 것(바다 4 포함)과 하늘(5)을 모두 그린 뒤
  let maskRT = null, ghostK = 1; const setAlpha = (v) => { ghostK = Math.max(GHOST.min, Math.min(1, v)); }; // 이펙트 투명도(0~1)를 따라가되 위치는 알아볼 수 있게
  const st = { face: 1, lean: 0, bend: 0, deep: 0, tilt: 0, len: 0, was: 1 }, mouth = { x: 0, y: 0 }, size = new THREE.Vector2(), dir = new THREE.Vector3(), fwd = new THREE.Vector3(), right = new THREE.Vector3(), nose = new THREE.Vector3(), cc = new THREE.Color();
  let rt = null, want = null, res = 0.62, cut = 640, flap = 0, see = SWIM_SEE.lake, dim0 = SWIM_HIDE.lake;
  const setSea = (id) => { see = SWIM_SEE[id] || SWIM_SEE.lake; dim0 = SWIM_HIDE[id] || SWIM_HIDE.lake; };
  const reset = () => { Object.assign(st, { face: 1, lean: 0, bend: 0, deep: 0, tilt: 0, len: 0, was: 1 }); mouth.x = mouth.y = 0; };
  // s: { x, y 화면 자리(0~1, 왼쪽 위가 0), len 길이(화면 높이에 대한 비율), dir 헤엄치는 쪽(1 오른쪽, -1 왼쪽), pull 끌려오면 -1·달아나면 1, dive 잠수(0~1), air 뛰어오름(0~1), ph 꼬리 위상, amp 꼬리 폭, tint [색, 세기], glow 둘레 빛 색, dt }
  const set = (s) => { want = s; };
  // 항해 중의 거대한 그림자: 바다의 그 자리에 그대로 헤엄침. g: { x, z, yaw, len 실제 길이, show 나타난 정도(0~1), ph 꼬리, bend 휨 } 또는 null
  let big = null; const roam = (g) => { big = g; };
  function drawBig() {
    camera.updateMatrixWorld(); fish.position.set(big.x, -(1.0 + big.len * 0.13), big.z); fish.rotation.set(0, big.yaw, 0); fish.scale.setScalar(big.len); fish.updateMatrixWorld();
    uni.uPh.value = big.ph; uni.uAmp.value = 0.12; uni.uBend.value = big.bend; uni.uBig.value = big.len * 0.26; uni.uBossVis.value = 0; uni.uFlap.value = Math.sin(big.ph * 0.5) * 0.7 + 0.15; uni.uTint.value.w = 0; uni.uA.value = 0.98 * big.show;
    water.swimG.value.set(0); water.swimB.value = 0.0012; water.swimL.value = water.swimC.value = 0; uni.uSoft.value = 1; uni.uSee.value.set(0, 0); water.swimK.value = 1; draw(); uni.uA.value = 0.98;
  }
  // on: 싸우는 중인지. 화면이 잠깐 멈추는 동안에는 마지막 모습을 그대로 보여 줌
  function render(on) {
    ghost.visible = false; const s = want; if (!on || !s) { want = null; if (st.len) reset(); if (big && !on) drawBig(); else water.swimK.value = 0; return; }
    const k = (r) => 1 - Math.exp(-s.dt * r), h = Math.tan(camera.fov * Math.PI / 360);
    camera.updateMatrixWorld(); const C = camera.position; dir.set(s.x * 2 - 1, 1 - s.y * 2, 0.5).unproject(camera).sub(C).normalize(); camera.getWorldDirection(fwd);
    const down = Math.max(0.06, -dir.y), at = C.y / down, z = at * dir.dot(fwd), L = s.len * 2 * z * h; // 화면에서의 길이가 len이 되는 실제 길이
    if (!st.len) { st.face = s.dir; st.len = L; } st.len += (L - st.len) * k(6);
    st.was = st.face; st.face += (s.dir - st.face) * k(7.5 / Math.sqrt(Math.max(1, s.len * 4.5))); st.lean += (s.pull * 0.46 - st.lean) * k(2.6); st.deep += (s.dive - st.deep) * k(3.2);
    const turn = s.dt > 0 ? (st.face - st.was) / s.dt : 0; st.bend += (Math.max(-0.5, Math.min(0.5, turn * 0.075)) - st.bend) * k(9);
    const tilt = (s.dive - st.deep) * -0.85 + Math.cos(Math.min(1, s.air) * Math.PI) * (s.air > 0 ? 0.5 : 0); st.tilt += (tilt - st.tilt) * k(8);
    const D = 0.45 + st.len * 0.165 + st.deep * (2.6 + st.len * 0.22) - Math.sin(Math.min(1, s.air) * Math.PI) * st.len * 0.05; // 등이 수면 바로 아래에 오는 깊이
    fish.position.copy(C).addScaledVector(dir, (C.y + D) / down); fish.scale.setScalar(st.len);
    // 도는 동안에는 배에서 먼 쪽으로 머리를 돌림. 끌려오면 배 쪽을, 달아나면 먼 쪽을 봄
    const yaw = (1 - st.face) * Math.PI / 2 + st.lean * st.face + Math.sin(U.t.value * 0.9) * 0.06; fwd.y = 0; fwd.normalize(); right.set(-fwd.z, 0, fwd.x);
    nose.copy(right).multiplyScalar(Math.cos(yaw)).addScaledVector(fwd, Math.sin(yaw)); fish.rotation.set(-st.bend * 0.55 + Math.sin(U.t.value * 1.7) * 0.03, Math.atan2(-nose.z, nose.x), st.tilt);
    flap += s.dt * 3.1; uni.uPh.value = s.ph; uni.uAmp.value = s.amp; uni.uBend.value = st.bend; uni.uBig.value = Math.max(0, st.len * 0.11 - 0.7); uni.uFlap.value = Math.sin(flap) * 0.7 + 0.15;
    // 잠수·시야 차단(dive/deep) 시 보스 대비 강조 비활성화하여 위치 비노출 유지
    const subVis = 1 - Math.max(0, Math.min(1, (Math.max(s.dive || 0, st.deep) - 0.05) / 0.45));
    uni.uBossVis.value = s.boss ? subVis : 0;
    if (s.tint) { cc.set(s.tint[0]); uni.uTint.value.set(cc.r, cc.g, cc.b, s.tint[1]); } else uni.uTint.value.w = 0;
    water.swimG.value.set(s.glow || 0); water.swimB.value = 0.0008 + 0.0040 * st.deep; water.swimK.value = 1;
    // 지금 물빛이 어두울수록(0~1) 둘레 물을 더 밝힘
    const q = water.surf.value, b = Math.max(0, Math.min(1, (q.r * 0.3 + q.g * 0.5 + q.b * 0.2 - 0.06) / 0.28)), dim = 1 - b * b * (3 - 2 * b);
    const u = s.boss ? Math.max(0, Math.min(1, st.deep / 0.6)) : 0, soft = u * u * (3 - 2 * u), mix = (i) => see[i] + (dim0[i] - see[i]) * soft; // 실제로 내려간 깊이를 따라 부드럽게
    uni.uSoft.value = soft; water.swimC.value = 1 - soft; uni.uSee.value.set(mix(0), mix(1)); water.swimL.value = mix(2) + mix(3) * dim; water.swimP.value.set(s.x, 1 - s.y, s.len * 0.62 / camera.aspect, s.len * 0.36);
    // 낚싯줄이 걸리는 입의 자리: 물고기 가운데에서 떨어진 정도(화면 비율)
    s.dt = 0; fish.updateMatrixWorld(); nose.set(0.49, -0.008, 0).applyMatrix4(fish.matrixWorld).project(camera); mouth.x = (nose.x + 1) / 2 - s.x; mouth.y = (1 - nose.y) / 2 - s.y;
    // 보스는 잠수하면 대비와 같은 비율로 실루엣도 사라져 자리를 숨김. 다른 물고기는 물속에서 옅어지는 만큼만(F.a) 옅어짐
    gu.gA.value = GHOST.a * ghostK * (s.boss ? subVis : 1);
    spot.x = C.x + dir.x * C.y / down; spot.z = C.z + dir.z * C.y / down; ghost.visible = gu.gA.value > 0.004 && hides(C, spot, st.len * 0.6 + 2); // 가릴 것이 없으면 그리지 않음
    draw(); if (ghost.visible) drawMask(s);
  }
  // 물고기 둘레만 잘라 작은 그림에 그림. crop: 화면에서 잘라 낸 자리 (왼쪽 아래 xy, 크기)
  const spot = { x: 0, z: 0 };
  function drawMask(s) {
    const w = s.len * 1.44 / camera.aspect + 0.04, h = s.len * 0.84 + 0.05, x = s.x - w / 2, y = s.y - h / 2; gu.crop.value.set(x, 1 - y - h, w, h);
    if (!maskRT) { maskRT = new THREE.WebGLRenderTarget(cut, cut / 2); gu.mask.value = maskRT.texture; }
    const A = camera.aspect; camera.setViewOffset(A, 1, x * A, y, w * A, h); twin.matrixWorld.copy(fish.matrixWorld); paint(maskRT, alone); camera.clearViewOffset();
  }
  function draw() {
    const cv = renderer.domElement, W = Math.max(320, Math.round(cv.width * res)), H = Math.max(180, Math.round(cv.height * res));
    if (!rt) { rt = new THREE.WebGLRenderTarget(W, H, { type: THREE.HalfFloatType, samples: 4 }); water.swimT.value = rt.texture; } else if (rt.width !== W || rt.height !== H) rt.setSize(W, H);
    paint(rt, scene);
  }
  function paint(to, what) {
    const old = renderer.getRenderTarget(), al = renderer.getClearAlpha(), au = renderer.shadowMap.autoUpdate; renderer.getClearColor(cc); renderer.shadowMap.autoUpdate = false; renderer.setClearColor(0x000000, 0); renderer.setRenderTarget(to); renderer.clear(); renderer.render(what, camera); renderer.setRenderTarget(old); renderer.setClearColor(cc, al); renderer.shadowMap.autoUpdate = au;
  }
  return { scene, set, setSea, roam, render, mouth, setAlpha, setQuality: (q) => { res = { high: 0.62, mid: 0.5 }[q] || 0.4; cut = q === 'low' ? 320 : 640; maskRT?.setSize(cut, cut / 2); ghost.material.defines.Q = (QUALITY[q] || QUALITY.high).detail; ghost.material.needsUpdate = true; } };
}
