// 손그림풍 재질. 칠해진 그림의 색을 그대로 살리고 부드러운 두 단계 명암 · 가장자리 빛 · 등불 빛 · 먹선을 더해 2D 그림과 어울리게 함
import * as THREE from 'three';

export const P = {   // 모든 손그림 재질이 함께 쓰는 값
  uTint: { value: new THREE.Color(1, 1, 1) }, uReg: { value: new THREE.Color(1, 1, 1) }, /* uTint: 시간·날씨 빛, uReg: 해역 고유의 빛 */ uKey: { value: new THREE.Vector3(-0.46, 0.56, 0.69).normalize() }, uRim: { value: 1 },
  uLampP: { value: [new THREE.Vector4(), new THREE.Vector4(), new THREE.Vector4()] }, uLampC: { value: [new THREE.Color(1.0, 0.56, 0.20), new THREE.Color(1.0, 0.56, 0.20), new THREE.Color(1, 1, 1)] },
  uRes: { value: new THREE.Vector2(1600, 900) }, uInk: { value: new THREE.Color(0x33231a) }
};
export function setPaintSize(w, h) { P.uRes.value.set(w, h); }
// 등불: [[x, y, z, 세기], ...]
export function setLamps(list) { P.uLampP.value.forEach((v, i) => list[i] ? v.set(...list[i]) : v.set(0, 0, 0, 0)); }

// 같은 자리에 겹친 점들의 법선을 모아 부드러운 방향을 만듦 (먹선이 모서리에서 끊기지 않게)
function smoothNormals(g) {
  if (g.attributes.sn) return;
  const p = g.attributes.position, n = g.attributes.normal, N = p.count, map = new Map(), sum = [], id = new Int32Array(N), bb = (g.boundingBox || (g.computeBoundingBox(), g.boundingBox)), d = Math.max(bb.max.x - bb.min.x, bb.max.y - bb.min.y, bb.max.z - bb.min.z) / 1500;
  for (let i = 0; i < N; i++) {
    const k = Math.round((p.getX(i) - bb.min.x) / d) + Math.round((p.getY(i) - bb.min.y) / d) * 2048 + Math.round((p.getZ(i) - bb.min.z) / d) * 4194304;
    let j = map.get(k); if (j === undefined) { j = sum.length / 3; map.set(k, j); sum.push(0, 0, 0); }
    id[i] = j; sum[j * 3] += n.getX(i); sum[j * 3 + 1] += n.getY(i); sum[j * 3 + 2] += n.getZ(i);
  }
  const o = new Float32Array(N * 3);
  for (let i = 0; i < N; i++) { const j = id[i] * 3, l = Math.hypot(sum[j], sum[j + 1], sum[j + 2]) || 1; o[i * 3] = sum[j] / l; o[i * 3 + 1] = sum[j + 1] / l; o[i * 3 + 2] = sum[j + 2] / l; }
  g.setAttribute('sn', new THREE.BufferAttribute(o, 3));
}

const FRAG_HEAD = 'uniform vec3 uTint, uReg, uKey, uLampC[3], uMul; uniform vec4 uLampP[3]; uniform float uRim, uRimK, uSoft, uLow, uGain; varying vec3 vWN, vPW;\n';
const FRAG = `
  { vec3 wn = normalize(vWN); if (!gl_FrontFacing) wn = -wn; vec3 vn = normalize((viewMatrix*vec4(wn,0.)).xyz), base = diffuseColor.rgb*uMul*uGain;
    #ifdef PAINT_NM
      { vec3 q0 = dFdx(vPW), q1 = dFdy(vPW); vec2 s0 = dFdx(vMapUv), s1 = dFdy(vMapUv); vec3 a = cross(q1, wn), b = cross(wn, q0), T = a*s0.x + b*s1.x, Q = a*s0.y + b*s1.y; float dd = max(dot(T,T), dot(Q,Q)); vec3 m = texture2D(uNM, vMapUv).xyz*2.-1.; wn = normalize(mat3(T*(dd == 0. ? 0. : inversesqrt(dd)), Q*(dd == 0. ? 0. : inversesqrt(dd)), wn)*m); vn = normalize((viewMatrix*vec4(wn,0.)).xyz); }
    #endif
    float lit = smoothstep(-.42, .22, dot(vn, uKey)), up = wn.y*.5+.5;
    vec3 T = uTint*uReg, c = base*T*mix(mix(vec3(.60,.60,.74), vec3(.80,.79,.88), uSoft), vec3(1.), lit)*mix(uLow, 1.04, smoothstep(0.,.75,up));
    float fr = pow(1.-clamp(vn.z,0.,1.), 2.6)*smoothstep(-.15,.7,dot(vn, normalize(vec3(-.75,.55,-.05))));
    c += (base*.75+.05)*T*fr*.62*uRim*uRimK;
    for (int i = 0; i < 3; i++) { vec3 L = uLampP[i].xyz - vPW; float q = dot(L,L); c += base*uLampC[i]*uLampP[i].w/(1.+q*.16)*smoothstep(-.45,.75,dot(wn, L/sqrt(q+.001))); }
    outgoingLight = c; }
`;
// o: { rig: {uniforms, head, body}, map, color, side, soft 0~1 명암의 부드러움, low 아래쪽 어두움, rim 가장자리 빛, mul 물들임, mapFrag: 그림을 읽는 방식, frag: 마지막에 더할 코드 }
export function paintMaterial(o = {}) {
  const m = new THREE.MeshBasicMaterial({ map: o.map || null, color: o.color ?? 0xffffff, side: o.side ?? THREE.FrontSide, vertexColors: !!o.vertexColors, alphaTest: o.alphaTest || 0, transparent: !!o.transparent, depthWrite: !o.transparent, fog: o.fog ?? true }), own = { uSoft: { value: o.soft ?? 1 }, uGain: { value: o.gain ?? 1 }, uNM: { value: o.nmap || null }, uLow: { value: o.low ?? 0.90 }, uRimK: { value: o.rim ?? 1 }, uMul: { value: new THREE.Color(o.mul ?? 0xffffff) } };
  m.userData.u = own;
  m.onBeforeCompile = sh => {
    Object.assign(sh.uniforms, P, own, o.rig?.uniforms, o.uniforms);
    sh.vertexShader = 'varying vec3 vWN, vPW;\n' + (o.rig?.head || '') + sh.vertexShader
      .replace('#include <begin_vertex>', `#include <begin_vertex>\n vec3 pN = normal; ${o.rig?.body || ''}`)
      .replace('#include <project_vertex>', `#include <project_vertex>\n vWN = normalize(mat3(modelMatrix)*pN); vPW = (modelMatrix*vec4(transformed,1.)).xyz;`);
    sh.fragmentShader = (o.nmap ? '#define PAINT_NM\nuniform sampler2D uNM;\n' : '') + FRAG_HEAD + (o.fragHead || '') + sh.fragmentShader.replace('#include <map_fragment>', o.mapFrag || '#include <map_fragment>').replace('#include <opaque_fragment>', `${FRAG}\n${o.frag || ''}\n#include <opaque_fragment>`);
  };
  m.customProgramCacheKey = () => `paint|${o.nmap ? 'n' : ''}|${o.rig ? o.rig.key || 'rig' : ''}|${o.fragKey || ''}`;
  return m;
}
// 먹선: 물체를 화면에서 px만큼 부풀린 뒷면만 그림
export function addInk(mesh, px = 1.6, rig = null, back = 0.03) {
  smoothNormals(mesh.geometry);
  const mat = new THREE.ShaderMaterial({
    side: THREE.BackSide, uniforms: { uRes: P.uRes, uInk: P.uInk, uTint: P.uTint, uReg: P.uReg, uW: { value: px }, uBack: { value: back }, ...rig?.uniforms },
    vertexShader: `attribute vec3 sn; uniform vec2 uRes; uniform float uW, uBack;\n${rig?.head || ''}
      void main(){ vec3 transformed = position, pN = sn; ${rig?.body || ''}
        vec4 mv = modelViewMatrix*vec4(transformed,1.); mv.z -= uBack; vec4 c = projectionMatrix*mv; vec2 d = (projectionMatrix*vec4(normalMatrix*pN,0.)).xy*uRes; float l = length(d);
        if (l > .0001) c.xy += d/l*uW*(uRes.y/1000.)*2./uRes*c.w; gl_Position = c; }`,
    fragmentShader: 'uniform vec3 uInk, uTint, uReg; void main(){ gl_FragColor = vec4(uInk*mix(vec3(1.), uTint*uReg, .8), 1.);\n#include <colorspace_fragment>\n}'
  });
  const k = new THREE.Mesh(mesh.geometry, mat); k.userData.ink = true; k.frustumCulled = mesh.frustumCulled; k.castShadow = false; mesh.add(k); return k;
}
