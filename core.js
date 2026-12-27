export class AssetManager {
  constructor() {
    this.canFetch = /^(https?|file):$/.test(location.protocol);
    this.cache = new Map(); this.listeners = []; this.manifestByFile = null;
  }
  onLoad(fn) { this.listeners.push(fn); }
  notifyLoaded() {
    clearTimeout(this.timer);
    this.timer = setTimeout(() => this.listeners.forEach(fn => { try { fn(); } catch (e) {} }), 60);
  }
  async initManifest() {
    if (!this.canFetch || location.protocol === 'file:') return false;
    try {
      const res = await fetch('./asset-map.json', { cache: 'no-cache' });
      const data = res.ok && await res.json();
      if (data && data.byFile) { this.manifestByFile = data.byFile; return true; }
    } catch (e) {}
    return false;
  }
  expandAliases(name) {
    const f = name.toLowerCase(), out = [name];
    if (f.startsWith('char_sera.')) out.unshift(name.replace(/char_sera/i, 'char_female'));
    if (f.startsWith('char_kai.')) out.unshift(name.replace(/char_kai/i, 'char_male'));
    const m = f.match(/^fish_0?(\d+)\.(.+)$/);
    if (m) out.push(`fish_${m[1].padStart(2, '0')}.${m[2]}`, `fish_${+m[1]}.${m[2]}`);
    return [...new Set(out)];
  }
  getFallbackDirs(name) {
    const f = name.toLowerCase(), kind = f.split('_')[0];
    const d = (...a) => a.map(x => `./assets/${x}/`);
    const model = { boat: 'boats', char: 'characters', rod: 'rods' }[kind];
    if (/\.(glb|gltf)$/.test(f)) return model ? d(`models/${model}`, model) : d('models');
    if (/\.(mp3|wav|ogg)$/.test(f)) return d('audio');
    if (model) return d('thumbs', model);
    const base = d(...({ ui: ['ui/frames', 'ui'], icon: ['ui/icons', 'ui'], map: ['maps'], bait: ['baits'], fish: ['fish'], reel: ['reels'], line: ['lines'] }[kind] || []));
    return kind === 'fish' ? [...base, './fish/'] : base;
  }
  // 저장소의 실제 폴더 구조 (asset-map.json 없이 내 컴퓨터에서 열 때 사용)
  getRepoDirs(name) {
    const f = name.toLowerCase(), kind = f.split('_')[0], fish = f.match(/^fish_(\d+)_\d+\./);
    if (/\.(glb|gltf)$/.test(f)) return ['./', './char/', './boat/'];
    if (/\.(mp3|wav|ogg)$/.test(f)) return ['./audio/'];
    if (f.startsWith('line_')) return ['./line/'];
    if (fish) return [`./fish/${fish[1]}map/`];
    if (f.startsWith('reel_hud_')) return ['./reel_hud/'];
    return ['ui', 'icon', 'map', 'bait', 'reel', 'rod', 'boat', 'char', 'forge'].includes(kind) ? [`./${kind}/`] : [];
  }
  getCandidates(path, play = false) {
    if (!path) return [];
    // 배포판: 전체 파일 목록이 있으므로 목록에 있는 파일만 요청 (불필요한 404 요청 제거)
    if (this.manifestByFile) {
      const hits = [];
      for (const nm of this.expandAliases(path.split('/').pop())) {
        for (const n of play && nm.lastIndexOf('.') > 0 ? [nm.replace(/(\.[^.]+)$/, '_play$1'), nm] : [nm]) {
          const hit = this.manifestByFile[n.toLowerCase()];
          if (hit) hits.push(hit);
        }
      }
      return [...new Set(hits)];
    }
    const dir = path.includes('/') ? path.slice(0, path.lastIndexOf('/') + 1) : '';
    const list = [];
    for (const nm of this.expandAliases(path.split('/').pop())) {
      const names = play && nm.lastIndexOf('.') > 0 ? [nm.replace(/(\.[^.]+)$/, '_play$1'), nm] : [nm];
      for (const n of names) {
        list.push(...this.getRepoDirs(nm).map(x => x + n), ...this.getFallbackDirs(nm).map(x => x + n), ...(dir ? [dir + n] : []), `./assets/${n}`, `./${n}`);
      }
    }
    return [...new Set(list)];
  }
  prepareRodStrip(img) {
    try {
      const size = Math.max(img.naturalWidth, img.naturalHeight);
      const tmp = document.createElement('canvas');
      tmp.width = Math.round(size * 1.45); tmp.height = Math.round(size * 0.5);
      const ctx = tmp.getContext('2d');
      ctx.translate(tmp.width / 2, tmp.height / 2); ctx.rotate(Math.PI / 4);
      ctx.drawImage(img, -size / 2, -size / 2, size, size);
      const d = ctx.getImageData(0, 0, tmp.width, tmp.height).data;
      let x0 = tmp.width, x1 = 0, y0 = tmp.height, y1 = 0;
      for (let y = 0; y < tmp.height; y++) for (let x = 0; x < tmp.width; x++) {
        if (d[(y * tmp.width + x) * 4 + 3] > 20) { x0 = Math.min(x0, x); x1 = Math.max(x1, x); y0 = Math.min(y0, y); y1 = Math.max(y1, y); }
      }
      if (x1 > x0 && y1 > y0) {
        const c = document.createElement('canvas');
        c.width = x1 - x0 + 1; c.height = y1 - y0 + 1;
        c.getContext('2d').drawImage(tmp, x0, y0, c.width, c.height, 0, 0, c.width, c.height);
        img._horizStrip = c;
      } else img._horizStrip = tmp;
    } catch (e) {}
  }
  probe(path, play = false) {
    if (!this.canFetch || !path) return null;
    const key = `${play ? 'play:' : 'shop:'}${path}`, old = this.cache.get(key);
    if (old) return old.status === 'ok' ? old.img : null;
    const urls = this.getCandidates(path, play), rec = { status: 'loading', img: null, resolvedUrl: null };
    this.cache.set(key, rec);
    let i = 0;
    const next = () => {
      if (i >= urls.length) { rec.status = 'fail'; return; }
      const url = urls[i++], img = new Image();
      img.onload = () => {
        Object.assign(rec, { status: 'ok', img, resolvedUrl: url });
        if (path.includes('rod_')) this.prepareRodStrip(img);
        this.notifyLoaded();
      };
      img.onerror = next; img.src = url;
    };
    next();
    return null;
  }
  getImageIfReady(path) { return this.probe(path); }
  getPlayImage(path) { return this.probe(path, true) || this.probe(path); }
  getResolvedUrl(path) {
    const rec = this.cache.get(`shop:${path}`);
    if (rec?.status === 'ok') return rec.resolvedUrl;
    this.probe(path);
    return this.manifestByFile ? this.getCandidates(path)[0] || null : null;
  }
  renderImgOrFallback(path, fallback, cls = '') {
    if (!this.canFetch || !path) return fallback;
    const rec = this.cache.get(`shop:${path}`);
    if (rec?.status === 'ok') return `<img src="${rec.resolvedUrl}" class="${cls}" alt="" />`;
    if (!rec) this.probe(path);
    return fallback;
  }
}
export function drawBoatDeckForeground(ctx, w, h, tier, t) {
  const u = h / 1080, y = h * 0.885 + Math.sin(t * 1.4) * 3.5 * u;
  const [wood, dark, trim] = ['7a5230,3a2412,c9a566', '3a8f83,14403a,efe6d0', '9a4034,45161a,e0cda8', '2a87a5,0f4152,f4f8fa',
    '30588c,12253f,e0ad4c', '6b3030,2a1212,a3b1c2', '6b4629,2c1a0d,5cc4f5', 'e4dcc8,8f8268,f0d8a4'][Math.max(0, Math.min(7, (tier || 1) - 1))].split(',').map(c => '#' + c);
  const curve = (end, mid) => { ctx.beginPath(); ctx.moveTo(0, y + end * u); ctx.quadraticCurveTo(w * 0.5, y + mid * u, w, y + end * u); };
  ctx.save();
  // 갑판: 소실점으로 모이는 널빤지
  curve(14, -12); ctx.lineTo(w, h + 20); ctx.lineTo(0, h + 20); ctx.closePath();
  const g = ctx.createLinearGradient(0, y, 0, h); g.addColorStop(0, dark); g.addColorStop(0.35, wood); g.addColorStop(1, dark);
  ctx.fillStyle = g; ctx.fill();
  ctx.save(); ctx.clip();
  for (let i = -14; i <= 14; i++) {
    const a = w * 0.5 + i * w * 0.042, b = w * 0.5 + i * w * 0.075;
    ctx.beginPath(); ctx.moveTo(a, y - 20 * u); ctx.lineTo(b, h + 10); ctx.strokeStyle = 'rgba(0,0,0,.42)'; ctx.lineWidth = 3 * u; ctx.stroke();
    ctx.beginPath(); ctx.moveTo(a + 3 * u, y - 20 * u); ctx.lineTo(b + 4 * u, h + 10); ctx.strokeStyle = 'rgba(255,255,255,.09)'; ctx.lineWidth = 2 * u; ctx.stroke();
  }
  ctx.restore();
  // 뱃전 난간
  curve(20, -10); ctx.lineWidth = 40 * u; ctx.strokeStyle = 'rgba(0,0,0,.35)'; ctx.stroke();
  curve(8, -24); ctx.lineWidth = 34 * u; ctx.strokeStyle = dark; ctx.stroke();
  curve(5, -27); ctx.lineWidth = 24 * u; ctx.strokeStyle = wood; ctx.stroke();
  curve(-6, -38); ctx.lineWidth = 5 * u; ctx.strokeStyle = trim; ctx.stroke();
  ctx.restore();
}
