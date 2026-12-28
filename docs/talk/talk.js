// The scenes. drawTalk(g, scenes, i, t, captions) draws scene i at t seconds; nothing is stored between frames.
// Cue times (c.name) come from timing.js, which say.py makes from narration.txt.
'use strict';
const C = { bg: '#10151b', panel: '#1b242d', line: '#3a4652', fg: '#e8edf2', mute: '#a5b1bd', up: '#5fb0ee', lo: '#ff9a56', ok: '#74d492', bad: '#ff6f6f' };
const clamp = (x, a = 0, b = 1) => Math.max(a, Math.min(b, x)), lerp = (a, b, k) => a + (b - a) * k, ease = x => (x = clamp(x), x * x * (3 - 2 * x));
const A = (t, t0, d = .35) => ease((t - t0) / d);                       // 0 -> 1 from t0 on
const pix = window.IMG.map(s => Uint8Array.from(atob(s), x => x.charCodeAt(0))), HIST = pix.map(p => carveAll(p, 32));
let voice, g;                                                                  // the canvas context of this frame

function T(s, x, y, o = {}) {
  const { s: z = 34, w = 400, c = C.fg, a = 'left', al = 1, f = 0 } = o; if (al <= 0) return 0;
  g.save(); g.globalAlpha *= al; g.font = `${w} ${z}px Fira, sans-serif`; g.textAlign = a; g.textBaseline = 'alphabetic'; g.fontVariantNumeric = 'tabular-nums';
  if (f && g.measureText(s).width > f) g.font = `${w} ${z * f / g.measureText(s).width}px Fira, sans-serif`;
  g.fillStyle = c; g.fillText(s, x, y); const m = g.measureText(s).width; g.restore(); return m;
}
const L = (rows, x, y, o = {}) => rows.forEach((r, i) => T(r, x, y + i * (o.lh || (o.s || 34) * 1.35), o));
function box(x, y, w, h, o = {}) {
  const { f, s, lw = 3, r = 8, al = 1 } = o; if (al <= 0) return;
  g.save(); g.globalAlpha *= al; g.beginPath(); g.roundRect(x, y, w, h, Math.min(r, w / 2, h / 2)); if (f) { g.fillStyle = f; g.fill(); } if (s) { g.strokeStyle = s; g.lineWidth = lw; g.stroke(); } g.restore();
}
function line(p, c, lw = 4, o = {}) {                                   // o.k: share of the length drawn, o.head: arrow head
  const { k = 1, al = 1, head = 0, dash } = o; if (k <= 0 || al <= 0) return;
  const d = p.slice(1).map((q, i) => Math.hypot(q[0] - p[i][0], q[1] - p[i][1])); let left = d.reduce((a, b) => a + b, 0) * k, x = p[0], a = 0;
  g.save(); g.globalAlpha *= al; g.strokeStyle = g.fillStyle = c; g.lineWidth = lw; g.lineJoin = 'round'; g.lineCap = dash ? 'butt' : 'round'; if (dash) g.setLineDash(dash); g.beginPath(); g.moveTo(...x);
  for (let i = 0; i < d.length && left > 0; i++) { const u = Math.min(1, left / (d[i] || 1)), q = p[i + 1]; a = Math.atan2(q[1] - p[i][1], q[0] - p[i][0]); x = [lerp(p[i][0], q[0], u), lerp(p[i][1], q[1], u)]; g.lineTo(...x); left -= d[i]; }
  g.stroke(); g.setLineDash([]);
  if (head) { g.translate(...x); g.rotate(a); g.beginPath(); g.moveTo(head * .9, 0); g.lineTo(-head * .5, head * .6); g.lineTo(-head * .5, -head * .6); g.fill(); }
  g.restore();
}
const block = (s, x, y, w, h, o = {}) => { box(x, y, w, h, { f: o.f || C.panel, s: o.s, al: o.al }); [].concat(s).forEach((r, i, a) => T(r, x + w / 2, y + h / 2 + (i - (a.length - 1) / 2) * 36 + 11, { s: 30, a: 'center', al: o.al, w: i ? 400 : 600, c: o.c, f: w - 16 })); };
const point = (h, b, x, y, al, w) => { T(h, x, y, { s: 38, w: 600, al }); L([].concat(b), x, y + 46, { s: 31, c: C.mute, al, f: w }); };
const num = (x, d = 0) => x.toLocaleString('en-US', { minimumFractionDigits: d, maximumFractionDigits: d });

// ---- pictures made from the live algorithm, one canvas per key
const memo = new Map();
function pic(key, w, h, fn) {
  if (memo.has(key)) return memo.get(key);
  const c = document.createElement('canvas'); c.width = w; c.height = h; const x = c.getContext('2d'), d = x.createImageData(w, h);
  for (let i = 0; i < h; i++) for (let j = 0; j < w; j++) d.data.set(fn(i, j), (i * w + j) * 4);
  x.putImageData(d, 0, 0); memo.set(key, c); return c;
}
const image = (n, k) => pic(`i${n}/${k}`, HIST[n][k].w, H, (i, j) => { const v = HIST[n][k].img[i][j]; return [v, v, v, 255]; });
const RAMP = [[16, 24, 48], [32, 74, 132], [58, 142, 190], [150, 208, 214], [250, 246, 214]];
const ramp = x => { x = clamp(x) * 4; const i = Math.min(3, x | 0); return RAMP[i].map((v, q) => lerp(v, RAMP[i + 1][q], x - i)).concat(255); };
function costs(n, k, up) {                                              // up: G, the costs from the bottom
  const key = `c${n}/${k}/${up}`; if (memo.has(key)) return memo.get(key);
  const m = up ? HIST[n][k].G : HIST[n][k].M, rng = m.map(r => { const s = [...r].sort((a, b) => a - b); return [s[0], Math.max(1, s[s.length * .97 | 0] - s[0])]; });
  return pic(key, HIST[n][k].w, H, (i, j) => m[i] ? ramp((m[i][j] - rng[i][0]) / rng[i][1]) : [0, 0, 0, 0]);
}
const changed = (n, k, half) => pic(`d${n}/${k}/${half}`, HIST[n][k].w, H, (i, j) => { const h = HIST[n][k]; const v = h.chg && (half && i >= MID ? h.chgG[i - MID][j] : h.chg[i][j]); return v ? (half && i >= MID ? [255, 154, 86, 255] : [95, 176, 238, 255]) : [0, 0, 0, 0]; });
function put(c, x, y, z, o = {}) {                                      // o.r0, o.r1: rows shown
  const r0 = o.r0 || 0, r1 = o.r1 ?? c.height; if (r1 <= r0 || (o.al ?? 1) <= 0) return;
  g.save(); g.globalAlpha *= o.al ?? 1; g.imageSmoothingEnabled = false; g.drawImage(c, 0, r0, c.width, r1 - r0, x, y + r0 * z, c.width * z, (r1 - r0) * z); g.restore();
}
const seamPts = (s, x, y, z, a = 0, b = H) => Array.from({ length: b - a }, (_, i) => [x + (s[a + i] + .5) * z, y + (a + i + .5) * z]);
// image n with k seams removed; f in 0..1 shows seam k and then closes it
function carve(n, k, f, x, y, z) {
  const h = HIST[n][k]; put(image(n, k), x, y, z); if (f <= 0) return;
  const q = ease((f - .55) / .45); if (q > 0) { box(x, y, h.w * z + 1, H * z, { f: C.bg, r: 0 }); g.save(); g.imageSmoothingEnabled = false; const im = image(n, k);
    for (let i = 0; i < H; i++) { const s = h.s[i]; g.drawImage(im, 0, i, s, 1, x, y + i * z, s * z, z + .5); g.drawImage(im, s + 1, i, h.w - s - 1, 1, x + (s + 1 - q) * z, y + i * z, (h.w - s - 1) * z, z + .5); } g.restore(); }
  line(seamPts(h.s, x, y, z), C.lo, z * (1 - q), { k: ease(f / .4) });
}
const loop = (t, n, per) => { const u = clamp(t / per, 0, n); return [Math.min(n, u | 0), u >= n ? 0 : u % 1]; };

for (const n of [0, 1]) for (let k = 0; k <= 32; k++) { image(n, k); if (!n && k) changed(0, k); }      // made at load, so that no frame has to wait

// ---- larger pieces of the pictures
const seg = (t, a, b, u = 0, v = 1) => clamp((t - lerp(a, b, u)) / ((b - a) * (v - u)));     // 0 -> 1 while t runs through the part u..v of a..b
const Z = 6.6, PX = 340, PY = 128, PW = 188 * Z, PH = H * Z;                    // the usual place of the big image
const check = (x, y, r, c, al = 1, k = 1) => line([[x - r, y], [x - r * .25, y + r * .7], [x + r, y - r * .75]], c, r * .32, { al, k });
const cross = (x, y, r, c, al = 1, k = 1) => { line([[x - r, y - r], [x + r, y + r]], c, r * .32, { al, k: clamp(k * 2) }); line([[x + r, y - r], [x - r, y + r]], c, r * .32, { al, k: clamp(k * 2 - 1) }); };
function glow(c, x, y, z, al = 1) {                                     // cells that shine: the picture itself and a soft copy of it
  if (al <= 0) return; g.save(); g.globalCompositeOperation = 'lighter'; g.imageSmoothingEnabled = true; g.globalAlpha *= al * .75; for (const d of [z * .9, z * 2]) g.drawImage(c, x - d, y - d, c.width * z + 2 * d, c.height * z + 2 * d); g.restore(); put(c, x, y, z, { al });
}
const HGT = new Map();                                                      // rows of costs as heights 0..1
function heights(n, k, up) { const key = `${n}/${k}/${up}`; if (!HGT.has(key)) HGT.set(key, (up ? HIST[n][k].G : HIST[n][k].M).map(r => { const s = [...r].sort((a, b) => a - b), lo = s[0], rg = Math.max(1, s[s.length * .95 | 0] - lo); return Float32Array.from(r, v => Math.min(1.25, (v - lo) / rg)); })); return HGT.get(key); }
const LAYER = [];                                                            // finished ridges stay on a layer, so a frame draws only the new ones
function terrain(n, k, up, p, X, Y, h, col) {                                // one ridge per row, each hiding the ones behind it; up: they appear from the back row up
  let L = LAYER[up]; if (!L) { const c = document.createElement('canvas'); c.width = 1920; c.height = 1080; L = LAYER[up] = { c, x: c.getContext('2d'), n: 0 }; }
  const m = heights(n, k, up), x = L.x, want = Math.min(MID, Math.ceil(p)); if (want < L.n) { x.clearRect(0, 0, 1920, 1080); L.n = 0; }
  x.lineWidth = 2.2; x.lineJoin = 'round'; x.globalCompositeOperation = up ? 'destination-over' : 'source-over';
  for (; L.n < want; L.n++) {
    const r = up ? H - 1 - L.n : L.n, q = m[r], y = Y(r), e = new Path2D(); e.moveTo(X(0, r), y + 14); for (let j = 0; j < q.length; j++) e.lineTo(X(j, r), y - q[j] * h); e.lineTo(X(q.length - 1, r), y + 14);
    x.fillStyle = C.bg; x.strokeStyle = col(r); if (up) { x.stroke(e); x.fill(e); } else { x.fill(e); x.stroke(e); }
  }
  g.drawImage(L.c, 0, 0);
}
const mix = (a, b, k) => { const p = s => [1, 3, 5].map(i => parseInt(s.slice(i, i + 2), 16)), u = p(a), v = p(b); return `rgb(${u.map((x, i) => Math.round(lerp(x, v[i], k)))})`; };
const edgesOf = w => Array.from({ length: 9 }, (_, i) => Math.round(w * i / 8));

// The rivers: every best path of the lower half, drawn once
const RK = 24, RIV = rivers(HIST[0][RK].img, HIST[0][RK].G), RZ = 1720 / HIST[0][RK].w, RY = 12.6, RX = j => 100 + (j + .5) * RZ, RR = i => 142 + (i - MID) * RY;
const RIVER = (() => {
  const c = document.createElement('canvas'), w = HIST[0][RK].w; c.width = 1920; c.height = 1080; const x = c.getContext('2d'); x.lineCap = 'round'; let cnt = new Float32Array(w).fill(1);
  const last = Array.from({ length: w }, (_, j) => RIV.path(j).pop()), ids = [...new Set(last)], end = new Map(ids.map((e, q) => [e, q])), hue = Array.from({ length: w }, (_, j) => end.get(last[j]));
  let id = hue.slice(); for (let i = MID; i < H - 1; i++) { const n = new Float32Array(w), ni = []; for (let j = 0; j < w; j++) if (cnt[j]) { const k = RIV.child[i][j]; n[k] += cnt[j]; ni[k] = id[j]; x.strokeStyle = ['#5fb0ee', '#7fd0c8', '#ff9a56', '#f2cf63', '#b79bf0'][id[j] % 5]; x.lineWidth = 2 + 1.55 * Math.sqrt(cnt[j]); x.beginPath(); x.moveTo(RX(j), RR(i)); x.lineTo(RX(k), RR(i + 1)); x.stroke(); } cnt = n; id = ni; }
  return c;
})();
const river = (j, col, lw, k = 1, to = H) => line(RIV.path(j).slice(0, to - MID + (to < H ? 1 : 0)).map((c, i) => [RX(c), RR(MID + i)]), col, lw, { k });

// One of us on the knees in front of the chip. x: the knees, d: 1 looks right, -1 looks left, b: 0 arms up .. 1 forehead on the floor.
function bower(x, y, z, d, b, col) {
  const at = (p, a, r) => [p[0] + r * Math.cos(a), p[1] - r * Math.sin(a)], hip = [-92, lerp(-74, -84, b)], back = lerp(1.5, .06, b), sh = at(hip, back, 142), head = at(sh, lerp(1.45, -.2, b), 100), arm = lerp(.86, -.38, b), el = at(sh, arm - lerp(.25, -.12, b), 100), hand = at(el, arm + lerp(.25, -.12, b), 100);
  g.save(); g.translate(x, y); g.scale(d * z, z); line([[-4, -22], [-140, -22]], '#46525e', 44); line([[-8, -30], hip], '#56636f', 56); line([hip, sh], col, 72);
  line([sh, el, hand], mix(col, '#ffffff', .28), 30); box(hand[0] - 17, hand[1] - 17, 34, 34, { f: '#f1c9a5', r: 17 });
  g.translate(...head); g.rotate(lerp(-.08, 1.25, b)); box(-64, -72, 128, 144, { f: '#f1c9a5', r: 64 }); g.fillStyle = '#5d4334'; g.beginPath(); g.arc(0, -8, 70, Math.PI * .86, Math.PI * 1.98); g.quadraticCurveTo(24, -44, -10, -40); g.quadraticCurveTo(-44, -36, -62, 22); g.fill(); [4, 44].forEach(q => box(q - 5, -12, 10, 16, { f: '#2a211d', r: 5 })); line([[8, 36], [22, 42], [38, 36]], '#2a211d', 5);
  g.restore();
}
function miracle(t, end) {                                               // the chip comes down in a light, and we bow three times
  const bow = u => { const [n, f] = loop(u - 1.5, 3, (end - 1.9) / 3); return n > 2 ? 0 : ease(seg(f, 0, 1, .05, .36)) * (1 - ease(seg(f, 0, 1, .62, .95))); }, b1 = bow(t), b2 = bow(t - .13), lit = A(t, .5, .8), X = 960, Y = 625, F = 884;
  g.save(); g.globalAlpha *= lit; g.translate(X, Y); const q = g.createRadialGradient(0, 0, 60, 0, 0, 900); q.addColorStop(0, C.lo + 'cc'); q.addColorStop(.35, C.lo + '40'); q.addColorStop(1, C.lo + '00'); g.fillStyle = q; g.rotate(t * .12);
  for (let i = 0; i < 18; i++) { const a = i * Math.PI / 9, w = .07 + .035 * b1; g.beginPath(); g.moveTo(0, 0); g.lineTo(900 * Math.cos(a - w), 900 * Math.sin(a - w)); g.lineTo(900 * Math.cos(a + w), 900 * Math.sin(a + w)); g.fill(); } g.restore();
  box(0, F, 1920, 196, { f: C.bg, r: 0 }); line([[180, F], [1740, F]], C.line, 6); box(X - 120, F - 84, 240, 84, { f: '#46525e', r: 4 }); box(X - 150, F - 100, 300, 24, { f: '#66727f', r: 4 });
  const w = 300, h = w * CHIP.height / CHIP.width, k = ease((t - .5) / 1); g.save(); g.globalAlpha *= k; g.translate(X, lerp(Y - 60, Y, k) + 8 * Math.sin(t * 2.4)); g.scale(lerp(.3, 1, k), lerp(.3, 1, k)); box(-w / 2 - 8, -h / 2 - 8, w + 16, h + 16, { f: C.lo, r: 6 }); g.drawImage(CHIP, -w / 2, -h / 2, w, h); g.restore();
  T('Everything is a miracle of', X, 215, { s: 64, w: 600, a: 'center', al: A(t, .2) }); T('Claude Opus 5.6', X, 375, { s: 170, w: 600, a: 'center', c: C.lo, al: A(t, .5, .6) });
  const inn = 1 - A(t, .1, .7); [[490 - 500 * inn, 1, b1, C.up, 'Ssu-Wei Huang'], [1430 + 500 * inn, -1, b2, C.ok, 'Wei-Lin Chen']].forEach(r => { bower(r[0], F, 1.22, r[1], r[2], r[3]); T(r[4], r[0] - r[1] * 60, F + 62, { s: 40, w: 600, a: 'center' }); });
}

const SECOND = runnerUp(HIST[1][9]);                                          // the best path of pass 9 of IMG01 that does not touch the seam

// ---- measured data (real.js)
const REAL = window.REAL;
const sheet = (src, w, h) => { const c = document.createElement('canvas'), m = new Image(); c.width = w; c.height = h; m.onload = () => c.getContext('2d').drawImage(m, 0, 0); m.src = src; return c; };      // decoded at load, so that no frame has to wait
const PHOTO = sheet(window.PHOTOS, 16 * 94, 8 * 64), HARD = sheet(window.HARD, 6 * 188, 4 * 128);
const reads = s => { const b = atob(s), c = [], r = [], k = []; let t = 0; for (let i = 0; i < b.length; i += 2) { const v = b.charCodeAt(i) | b.charCodeAt(i + 1) << 8, d = v >> 10; if (d === 63) { t += 62; continue; } t += d; c.push(t); r.push(v >> 3 & 127); k.push(v & 7); } return { c, r, k }; };
const before_ = (a, v) => { let l = 0, h = a.length; while (l < h) { const m = l + h >> 1; a[m] <= v ? l = m + 1 : h = m; } return l; };      // how many entries are <= v
const SLABS = REAL.passes.map(p => { const w = [24, 24, 24, 24, 24, 24, 24, 20], e = () => w.reduce((a, x) => [...a, a[a.length - 1] + x], [0]); return [e(), ...p.map(q => { w[q[0]]--; return e(); })]; });      // the slab borders after k seams
const MASK = (n, k) => REAL.passes[n][k - 1].slice(1).map(m => [0, 1, 2, 3, 4, 5, 6, 7].filter(i => m >> i & 1));                                // the slabs computed for the image with k seams removed: [F, G]
const RACE = [['old', 'version 6', C.mute, 37895], ['new', 'our chip', C.lo, 23124]].map(([id, name, col, out]) => ({ id, name, col, out, ...reads(REAL.race[id]), seams: REAL.race[id + 'Seams'], end: REAL.race[id + 'End'] }));
function chipRun(q, now, x, y, z) {                                        // one chip at cycle `now` on IMG00: every image read of the last cycles shines
  const k = before_(q.seams, now), w = 188 * z, h = H * z, fin = now >= q.end, load = clamp(now / 6016), o = clamp((now - q.out) / (q.end - q.out));
  box(x - 6, y - 6, w + 12, h + 12, { f: '#0a0e13', s: fin ? C.ok : C.line, lw: fin ? 10 : 4, r: 4 }); put(image(0, k), x, y, z, { al: .42, r1: Math.ceil(load * H) }); if (o > 0) put(image(0, k), x, y, z, { r1: Math.ceil(o * H) });
  if (load < 1) box(x, y + load * h - 3, w, 6, { f: '#fff', r: 0 }); if (o > 0 && !fin) box(x, y + o * h - 3, (188 - 32) * z, 6, { f: C.ok, r: 0 });
  if (o === 0) { const W = 420, e = q.id === 'new' ? SLABS[0][k] : [0, 1, 2, 3, 4, 5, 6, 7, 8].map(i => Math.min(24 * i, 188 - k)), a = before_(q.c, now - W), b = before_(q.c, now), al = g.globalAlpha; g.save(); g.globalCompositeOperation = 'lighter'; for (let i = a; i < b; i++) { g.globalAlpha = al * .9 * (1 - (now - q.c[i]) / W) ** 1.6; g.fillStyle = q.id === 'old' ? '#9fb4c8' : q.r[i] < MID ? C.up : C.lo; const l = e[q.k[i]]; g.fillRect(x + l * z, y + q.r[i] * z, (e[q.k[i] + 1] - l) * z, z + .5); } g.restore(); }
  if (k && o === 0) line(seamPts(HIST[0][k - 1].s, x, y, z), '#fff', 5, { al: clamp(1 - (now - q.seams[k - 1]) / 380) }); return k;
}
const DIE = REAL.die[0], LOGIC = (() => { const [w, h, d] = REAL.logic, rgb = [[95, 176, 238], [116, 212, 146], [190, 200, 212]]; return pic('logic', w, h, (i, j) => { const v = d.charCodeAt((h - 1 - i) * w + j) - 48; return v < 0 ? [0, 0, 0, 0] : [...rgb[v >> 3], 40 + (v & 7) * 24]; }); })();
const KIND = { IMG: C.up, PTR: C.ok, WAL: C.lo }, SR = REAL.size;                                 // the SRAMs: 24 image, 5 directions, 3 borders
const SHEET = (() => {                                                       // the real windows of all 62 updates, drawn once
  const c = document.createElement('canvas'), z = 1, w = 156, h = 116; c.width = 11 * w; c.height = 6 * h; const x = c.getContext('2d');
  [0, 1].forEach(n => { for (let k = 1; k <= 31; k++) { const i = k - 1, X = (i % 11) * w, Y = (n * 3 + (i / 11 | 0)) * h, e = SLABS[n][k], s = 146 / 188; x.globalAlpha = .4; x.drawImage(image(n, k), X, Y, HIST[n][k].w * s, 100); x.globalAlpha = .62; MASK(n, k).forEach((m, lo) => m.forEach(q => { x.fillStyle = lo ? C.lo : C.up; x.fillRect(X + e[q] * s, Y + lo * 50, (e[q + 1] - e[q]) * s, 50); })); } }); return c;
})();

const S = {
  title(t, c) {
    const z = 8.5, [k, f] = loop(t - .5, 32, .36), w = HIST[0][k].w - ease((f - .55) / .45); carve(0, k, f, 1920 - w * z, -4, z);
    const x0 = 1920 - w * z, q = g.createLinearGradient(x0, 0, x0 + 760, 0); q.addColorStop(0, C.bg); q.addColorStop(1, C.bg + '00'); g.fillStyle = q; g.fillRect(x0 - 4, 0, 1924 - x0, 1080);
    const b = A(t, c.base, .6); T('Seam Carving', 100, lerp(420, 250, b), { s: lerp(120, 84, b), w: 600 }); T('Engine', 100, lerp(550, 340, b), { s: lerp(120, 84, b), w: 600 });
    T('Ssu-Wei Huang, Wei-Lin Chen', 100, 660, { s: 40, al: 1 - b }); T('Team 055', 100, 714, { s: 40, c: C.mute, al: 1 - b });
    if (b > 0) { const m = ease(seg(t, c.base, c.end, .3, .75)); T(lerp(3.857, 3.112, m).toFixed(2), 88, 700, { s: 300, w: 600, c: mix('#e8edf2', '#ff9a56', m), al: b }); T('area × time', 104, 780, { s: 44, c: C.mute, al: b }); T('29 hours', 104, 870, { s: 84, w: 600, c: C.lo, al: A(t, lerp(c.base, c.end, .55)) }); }
    if (voice) T('AI voice', 100, 940, { s: 26, c: C.mute, al: 1 - b });
  },

  waste(t, c) {
    const v = 1 - A(t, c.diff - .3, .3);
    if (v > 0) { g.save(); g.globalAlpha = v; const k = Math.min(31, seg(t, 0, c.diff, 0, .92) * 32 | 0), r = (t / .5 % 1) * (H + 10); put(image(0, k), PX, PY, Z, { al: .55 }); put(costs(0, k), PX, PY, Z, { r1: Math.min(H, r) | 0 }); if (r < H) { box(PX - 20, PY + r * Z - 5, HIST[0][k].w * Z + 40, 10, { f: '#fff', r: 5 }); } T(k + 1, 1880, 900, { s: 230, w: 600, a: 'right', c: C.up }); g.restore(); }
    const d = A(t, c.diff, .3); if (d <= 0) return; const b = A(t, c.bars, .6), go = A(t, c.goal, .5), z = lerp(Z, 5.6, b), x = lerp(PX, 90, b), y = lerp(PY, 170, b), uu = clamp((t - c.diff) / Math.max(1, c.goal - c.diff)) * 30.9, k = 1 + (uu | 0), f = uu % 1; g.save(); g.globalAlpha = d;
    box(x, y, HIST[0][k].w * z, H * z, { f: '#0a0e13', r: 0 }); if (go > 0) put(pic('ice' + k, HIST[0][k].w, H, (i, j) => { const e = HIST[0][k].chg[i][j], s = (i * 7 + j * 13) % 23; return e ? [0, 0, 0, 0] : [58 + s * 2, 104 + s * 2, 140 + s * 2, 255]; }), x, y, z, { al: go });
    if (k > 1) glow(changed(0, k - 1), x, y, z, .35 * (1 - f) * (1 - go)); glow(changed(0, k), x, y, z); line(seamPts(HIST[0][k - 1].s, x, y, z), '#fff', 4, { al: 1 - go, k: ease(f * 3) });
    if (b > 0) { for (let i = 0; i < 9; i++) { const on = i === 4, a = A(t, c.bars + .1 + i * .05), s = 170; box(1310 + (i % 3) * (s + 16), 176 + (i / 3 | 0) * (s + 16), s, s, { f: on ? C.up : go > 0 ? mix('#1b242d', '#4a7ea3', go) : C.panel, r: 6, al: a }); } T('1 in 9', 1582, 870, { s: 130, w: 600, a: 'center', c: C.up, al: A(t, c.bars + .5) * (1 - go) }); }
    if (go > 0) { box(x + 50, y + 290, HIST[0][k].w * z - 100, 150, { f: '#0a0e13e8', al: go }); T('still correct?', x + HIST[0][k].w * z / 2, y + 392, { s: 96, w: 600, a: 'center', al: go }); T('8 in 9', 1582, 870, { s: 130, w: 600, a: 'center', c: '#8fc3e6', al: go }); } g.restore();
  },

  meet(t, c) {
    const o1 = 1 - A(t, c.sum - .3, .3), cx = PX + PW / 2, ym = PY + PH / 2;
    if (o1 > 0) {
      g.save(); g.globalAlpha = o1; put(image(0, 0), PX, PY, Z, { al: .3 }); g.save(); g.beginPath(); g.rect(PX, PY, PW, PH); g.clip();
      const tri = (y0, dir, n, col, al) => { if (n <= 0 || al <= 0) return; const q = g.createLinearGradient(0, y0, 0, y0 + dir * n * Z); q.addColorStop(0, col); q.addColorStop(1, col + '88'); g.save(); g.globalAlpha *= al; g.fillStyle = q; g.beginPath(); g.moveTo(cx, y0); g.lineTo(cx - n * Z, y0 + dir * n * Z); g.lineTo(cx + n * Z, y0 + dir * n * Z); g.fill(); g.restore(); };
      const a = seg(t, c.cone, c.two, .22, .85) * 128, s = A(t, c.two + .2, .5), b = seg(t, c.two, c.sum, .3, .72) * 64; tri(PY, 1, a, C.bad, 1 - .85 * s); if (s > 0) { tri(PY, 1, b, C.up, s); tri(PY + PH, -1, b, C.lo, s); } g.restore();
      line([[PX - 40, ym], [PX + PW + 40, ym]], '#fff', 5, { k: s, dash: [18, 12] }); box(cx - 14, PY - 14, 28, 28, { f: '#fff', r: 14 }); box(cx - 14, PY + PH - 14, 28, 28, { f: '#fff', r: 14, al: s }); T('F', PX - 110, PY + 150, { s: 120, w: 600, c: C.up, al: s }); T('G', PX - 110, PY + PH - 70, { s: 120, w: 600, c: C.lo, al: s }); T('row 64', PX + PW + 56, ym + 12, { s: 38, al: s }); g.restore();
    }
    const o2 = A(t, c.sum, .4) * (1 - A(t, c.pipe - .3, .3));
    if (o2 > 0) {
      g.save(); g.globalAlpha = o2; const n = 0, k = 20, h = HIST[n][k], w = h.w, X = (j, r) => 960 + (j - w / 2) * (6.4 + r * .023), Y = r => 212 + r * 5.6 + (r >= MID ? 26 : 0), p = ease(seg(t, c.sum - .3, c.pipe, 0, .42)) * MID, hh = 92;
      const gl = seg(t, c.sum, c.pipe, .45, .5), m = seg(t, c.sum, c.pipe, .5, .85), hf = heights(n, k), hg = heights(n, k, 1), pt = r => [X(h.s[r], r), Y(r) - (r < MID ? hf : hg)[r][h.s[r]] * hh];
      terrain(n, k, 0, p, X, Y, hh, r => mix('#1f4766', '#7cc4f7', r / 63)); const up = [], dn = []; for (let r = MID - 1; r >= 0; r--) up.push(pt(r)); for (let r = MID; r < H; r++) dn.push(pt(r)); line(up, '#fff', 8, { k: m });
      terrain(n, k, 1, p, X, Y, hh, r => mix('#ffb27d', '#8a4a22', (r - 64) / 63)); line(dn, '#fff', 8, { k: m }); const y0 = Y(MID) - 6; line([[X(0, 64) - 60, y0], [X(w, 64) + 60, y0]], '#fff', 4, { al: gl, dash: [18, 12] }); const e = pt(MID); box(e[0] - 18, e[1] - 18, 36, 36, { f: C.ok, r: 18, al: gl }); T('F', 90, 330, { s: 120, w: 600, c: C.up }); T('G', 90, 900, { s: 120, w: 600, c: C.lo }); g.restore();
    }
    const o3 = A(t, c.pipe);
    if (o3 > 0) {
      g.save(); g.globalAlpha = o3; const x = 210, u = 66, y = 250, h = 210, e = c.end, f = seg(t, c.pipe, e, .08, .4) * 4, q = seg(t, c.pipe, e, .55, .9) * 4; T('F', 110, y + 145, { s: 110, w: 600, c: C.up, a: 'center' }); T('G', 110, y + 395, { s: 110, w: 600, c: C.lo, a: 'center', al: A(t, lerp(c.pipe, e, .5)) });
      for (let r = 0; r < 4; r++) { const a = clamp(f - r), b = ease(clamp(q - r)), xx = x + r * 6 * u; if (a > 0) for (let i = 0; i < 3; i++) box(xx + i * u + 4, y, u - 8, h, { f: C.up, r: 4, al: clamp(a * 4 - i) }); const gap = clamp(a * 2 - 1); for (let i = 3; i < 6; i++) box(xx + i * u + 6, y + 4, u - 12, h - 8, { s: C.bad, lw: 4, al: gap * (1 - b) * (.8 + .2 * Math.sin(t * 7)) }); if (b > 0) for (let i = 3; i < 6; i++) box(xx + i * u + 4, y + 250 + (1 - b) * 260, u - 8, h, { f: C.lo, r: 4, al: b }); }
      line([[x, y + 500], [x + 24.6 * u, y + 500]], C.mute, 5, { head: 18 }); T('time', x + 24 * u, y + 556, { s: 36, c: C.mute, a: 'right' }); const w6 = seg(t, c.pipe, e, .2, .35); line([[x + 4, y - 40], [x + 6 * u - 10, y - 40]], '#fff', 5, { k: w6, head: 16 }); T('6 cycles', x + 3 * u, y - 66, { s: 42, w: 600, a: 'center', al: w6 });
      const l = A(t, lerp(c.pipe, e, .85)); for (let i = 0; i < 24; i++) box(x + i * u + 8, 830, u - 16, 70, { f: (Math.floor(t * 5 + 0) % 2) ? C.up : C.lo, r: 4, al: l }); T('one set of 24 lanes', 960, 950, { s: 40, w: 600, a: 'center', al: l }); g.restore();
    }
  },

  tie(t, c) {
    const o1 = 1 - A(t, c.geom - .3, .3);
    if (o1 > 0) {
      g.save(); g.globalAlpha = o1; const P = (d, amp) => Array.from({ length: 61 }, (_, i) => { const u = i / 60; return [960 + d * amp * Math.sin(Math.PI * u) + 40 * Math.sin(u * 7), 250 + u * 640]; }), k = ease(seg(t, 0, c.geom, .02, .3)), q = A(t, c.geom * .35);
      line(P(-1, 330), C.up, 22, { k }); line(P(1, 330), C.lo, 22, { k }); box(935, 225, 50, 50, { f: '#fff', r: 25 }); box(960 + 40 * Math.sin(7) - 25, 865, 50, 50, { f: '#fff', r: 25, al: q }); T('=', 975, 620, { s: 260, w: 600, a: 'center', al: q });
      const fog = A(t, c.geom * .5, .8); const gr = g.createLinearGradient(0, 130, 0, 560); gr.addColorStop(0, C.bg); gr.addColorStop(.75, C.bg + 'f0'); gr.addColorStop(1, C.bg + '00'); g.save(); g.globalAlpha *= fog; g.fillStyle = gr; g.fillRect(0, 130, 1920, 430); g.restore(); T('?', 960, 330, { s: 200, w: 600, a: 'center', c: C.bad, al: fog }); line([[1500, 900], [1500, 560]], C.lo, 14, { k: fog, head: 34 }); T('G', 1560, 780, { s: 130, w: 600, c: C.lo, al: fog }); g.restore();
    }
    const o2 = A(t, c.geom, .3); if (o2 <= 0) return; const dim = 1 - .8 * A(t, c.key - .1), show = seg(t, c.geom, c.key, 0, .75), yy = 130 + show * 830; g.save(); g.globalAlpha = o2;
    g.save(); g.globalAlpha *= dim; g.beginPath(); g.rect(0, 120, 1920, yy - 120); g.clip(); g.drawImage(RIVER, 0, 0); g.restore(); if (show < 1) box(90, yy - 3, 1740, 6, { f: '#fff', r: 3, al: .7 });
    const M = RIV.merge, cand = M.map((m, j) => [m, j]).filter(q => q[0] > 88 && q[0] < 104 && q[1] > 50 && q[1] < 130), pr = (cand.sort((a, b) => b[0] - a[0])[0] || [M[80], 80])[1], kk = A(t, c.key, .3) * (1 - A(t, c.cmp - .3, .3));
    if (kk > 0) { g.save(); g.globalAlpha *= kk; const m = M[pr], p = RIV.path(pr)[m - MID], e = ease(seg(t, c.key, c.cmp, .02, .4)), on = seg(t, c.key, c.cmp, .42, .48); river(pr, C.up, 14, Math.min(1, e), m); river(pr + 1, C.lo, 14, Math.min(1, e), m); river(pr, '#fff', 14 * on, on); river(pr, C.up, 14, 1, e > 0 ? m : MID); river(pr + 1, C.lo, 14, 1, e > 0 ? m : MID); const r = 24 + 10 * Math.sin(t * 6); box(RX(p) - r, RR(m) - r, 2 * r, 2 * r, { f: '#fff', r, al: on }); const lx = RX(p) > 960 ? 160 : 1180, a1 = seg(t, c.key, c.cmp, .5, .56), a2 = seg(t, c.key, c.cmp, .66, .72); box(lx, 380, 580, 300, { f: '#1b242df4', s: C.ok, lw: 5, al: a1 }); T('row ' + m, lx + 50, 500, { s: 96, w: 600, al: a1 }); T(RIV.left[pr] ? 'left wins' : 'right wins', lx + 50, 620, { s: 96, w: 600, c: RIV.left[pr] ? C.up : C.lo, al: a2 }); T('7 bits', lx + 560, 756, { s: 64, w: 600, a: 'right', c: C.ok, al: seg(t, c.key, c.cmp, .82, .88) }); g.restore(); }
    const q = A(t, c.cmp, .3);
    if (q > 0) {
      const w = M.length, fin = (a, b) => { const m = Math.max(...M.slice(a, b)); return m < 122 && m > 100 ? m : 0; }; let best = [0, 60, 80]; for (let a = 8; a < w - 20; a++) for (let b = a + 18; b < Math.min(w, a + 60); b++) if (fin(a, b) && b - a > best[0]) best = [b - a, a, b]; const [, a, b] = best, m = Math.max(...M.slice(a, b)), jm = M.lastIndexOf(m, b - 1), p = RIV.path(a)[m - MID]; g.save(); g.globalAlpha *= q;
      const s1 = seg(t, c.cmp, c.end, .1, .16), up = seg(t, c.cmp, c.end, .22, .5), hit = seg(t, c.cmp, c.end, .55, .6), run = ease(seg(t, c.cmp, c.end, .58, .85)); box(RX(a) - 16, RR(MID) - 16, 32, 32, { f: C.up, r: 16, al: s1 }); box(RX(b) - 16, RR(MID) - 16, 32, 32, { f: C.lo, r: 16, al: s1 });
      for (let j = a; j < b; j++) { const u = clamp(up * (b - a + 6) - (j - a)) , big = j === jm; box(RX(j) + RZ / 2 - 3, RR(MID), 6, (M[j] - MID) * RY * ease(u), { f: big && hit > 0 ? C.ok : '#dfe7ee', r: 3, al: big ? 1 : .6 - .35 * hit }); }
      river(a, C.up, 14, run, m); river(b, C.lo, 14, run, m); line([[RX(a) - 60, RR(m)], [RX(b) + 60, RR(m)]], C.ok, 4, { al: hit, dash: [16, 10] }); const e = A(t, lerp(c.cmp, c.end, .84)), r = 26 + 8 * Math.sin(t * 6); box(RX(p) - r, RR(m) - r, 2 * r, 2 * r, { f: C.ok, r, al: e }); g.restore();
    }
    g.restore();
  },

  window(t, c) {
    const second = t >= c.fail - .15, k = second ? REAL.again[0][0] : 24, h = HIST[0][k], W = h.w * Z, E = SLABS[0][k], x = 960 - W / 2, y = PY, al = 1 - A(t, c.pred - .3, .3);
    if (al > 0) {
      g.save(); g.globalAlpha = al; const wide = second && t > lerp(c.fail, c.pred, .5), ends = m => [m[0], m[m.length - 1] + 1], [U, L1] = MASK(0, k).map(ends), Lw = wide ? [2, 6] : L1, on = second ? 1 : A(t, c.win, .5), wx = q => x + E[q] * Z, bd = second ? 1 : A(t, c.why, .4); put(image(0, k), x, y, Z, { al: 1 - .86 * on });
      const part = (q, r0) => { const z = Z, a = E[q[0]], w = E[q[1]] - a; g.save(); g.globalAlpha *= on; g.imageSmoothingEnabled = false; g.drawImage(image(0, k), a, r0, w, MID, x + a * z, y + r0 * z, w * z, MID * z); box(x + a * z, y + r0 * z, w * z, MID * z, { f: (r0 ? C.lo : C.up) + '3a', r: 0 }); g.restore(); }; part(U, 0); part(Lw, MID);
      E.forEach((e, i) => line([[x + e * Z, y], [x + e * Z, y + PH]], '#fff', 5, { k: second ? 1 : clamp(seg(t, 0, c.win, .3, .75) * 3 - i * .22), al: second || on ? .35 : 1 }));
      line(seamPts(HIST[0][k - 1].s, x, y, Z), '#fff', 7, { al: on }); if (second) glow(changed(0, k, 1), x, y, Z, .8);
      if (!second && t > c.why) {                                            // the room: walls above and below, a door on each side, and the real change of this update, which grows from both ends as the two DPs run
        const n = seg(t, c.why, c.check, .25, .8) * MID * Z, wl = seg(t, c.why, c.check, .1, .3); g.save(); g.beginPath(); g.rect(x, y, W, n); g.rect(x, y + PH - n, W, n); g.clip(); glow(changed(0, k, 1), x, y, Z, .8); g.restore();
        [[U, y], [Lw, y + PH]].forEach(([q, yy]) => line([[wx(q[0]), yy], [wx(q[1]), yy]], '#fff', 14, { k: wl })); line([[wx(Lw[0]), y + MID * Z], [wx(U[0]), y + MID * Z]], '#fff', 14, { k: wl }); line([[wx(U[1]), y + MID * Z], [wx(Lw[1]), y + MID * Z]], '#fff', 14, { k: wl });
        const dr = wl * (1 - A(t, c.check - .2, .3)); T('door', wx(Lw[0]) - 24, y + MID * Z * 1.55, { s: 50, w: 600, a: 'right', al: dr }); T('door', wx(Lw[1]) + 24, y + MID * Z * 1.55, { s: 50, w: 600, al: dr });
      }
      const fu = A(t, c.full, .3) * (1 - seg(t, c.why - .5, c.why + .5)); if (t > c.full && t < c.why + .6) { g.save(); const fall = ease(seg(t, c.why - .5, c.why + .6)) * 1000; for (let i = 0; i < 44; i++) { const a = clamp((t - c.full) / Math.max(1, c.why - c.full) * 1.5 * 44 - i), q = i % 11, r = i / 11 | 0; box(150 + q * 148, 760 - r * 185 - (1 - ease(a)) * 500 + fall * (1 + (i * 7 % 5) * .1), 134, 168, { f: '#56636f', s: '#8c9aa8', lw: 3, r: 6, al: a * clamp(fu * 3) }); } g.restore(); }
      const F = second ? c.fail + .2 : c.check + .4, dur = second ? (c.pred - c.fail) * .22 : (c.fail - c.check) * .55; [[U, 0], [Lw, 1]].forEach(([q, lo]) => q.forEach(e => { if (e > 0 && e < 8) box(wx(e) - 7, y + (lo ? MID * Z : 0), 14, MID * Z, { f: '#fff', r: 0, al: bd * (.7 + .3 * Math.sin(t * 6)) * (t > F ? .35 : 1) }); }));
      let okk = 0; if (t > F) {
        const edge = (q, r0, side, st, up) => { if (q === 0 || q === 8) return; const col = side < 0 ? E[q] : E[q] - 1, n = clamp((t - st) / dur) * MID; let hit = -1; for (let i = 0; i < n; i++) { const r = up ? r0 + i : r0 + MID - 1 - i; if ((r < MID ? h.chg[r] : h.chgG[r - MID])[col]) { hit = i; break; } }
          const m = hit < 0 ? n : hit, a = up ? r0 : r0 + MID - m, yy = y + (up ? r0 + m : r0 + MID - m) * Z; box(x + E[q] * Z - 9, y + a * Z, 18, m * Z, { f: C.ok, r: 0 }); if (hit < 0 && n < MID) { box(x + E[q] * Z - 44, yy - 8, 88, 16, { f: '#fff', r: 8 }); } if (hit >= 0) { const rr = 44 + 8 * Math.sin(t * 9); box(x + E[q] * Z - rr, yy - rr, 2 * rr, 2 * rr, { f: C.bad, r: rr }); T('≠', x + E[q] * Z, yy + 22, { s: 64, w: 600, a: 'center', c: C.bg }); } };
        const st = wide ? lerp(c.fail, c.pred, .56) : F; [-1, 1].forEach((s, i) => { edge(U[i], 0, s, F, 1); edge(Lw[i], MID, s, st, 0); }); okk = second ? A(t, lerp(c.fail, c.pred, .82)) : A(t, F + dur + .1);
      }
      if (okk > 0) { box(x, y, E[2] * Z, PH, { f: C.ok + '44', r: 0, al: okk }); box(wx(6), y, W - E[6] * Z, PH, { f: C.ok + '44', r: 0, al: okk });  check(x + E[1] * Z, y + PH / 2, 90, C.ok, okk, okk); check((wx(6) + x + W) / 2, y + PH / 2, 70, C.ok, okk, okk); }
      g.restore();
    }
    const pr = A(t, c.pred, .3);
    if (pr > 0) {
      g.save(); g.globalAlpha = pr; const wr = A(t, c.wrong, .4), n = 25, u = 68, x0 = 110, yy = 480, s0 = 5, stop = 17, fire = s0 + seg(t, c.pred, c.wrong, .3, .62) * (stop - s0), mv = ease(seg(t, c.pred, c.wrong, .7, .82)), b = lerp(12, 20, mv); g.save(); g.globalAlpha *= 1 - wr;
      for (let i = 0; i < n; i++) { const inn = i <= b + .2 && i >= 1, burn = i > s0 && i <= fire; box(x0 + i * u, yy - 190, u - 8, 330, { f: i === s0 ? '#fff' : burn ? '#b9632f' : inn ? '#2c5a7c' : '#1a222a', r: 4 }); }
      for (let i = 0; i < n - 1; i++) { const m = i !== stop && i !== 1, lit = i >= s0 && i < fire; if (m) { line([[x0 + i * u + 30, yy + 220], [x0 + (i + 1) * u + 30, yy + 220]], lit ? C.lo : '#5b6a78', lit ? 24 : 12); } } if (fire > s0 && fire < stop) { const r = 34 + 8 * Math.sin(t * 20); box(x0 + fire * u + 30 - r, yy + 220 - r, 2 * r, 2 * r, { f: '#ffd9a8', r }); }
      const bx = x0 + (b + 1) * u - 4; box(bx - 8, yy - 260, 16, 560, { f: mv > .95 ? C.ok : fire > 12 ? C.bad : '#fff', r: 8 }); T('border', bx + 26, yy - 226, { s: 44, w: 600 }); T('seam', x0 + s0 * u + 30, yy - 216, { s: 44, w: 600, a: 'center' }); T('paths merged', x0 + 5 * u, yy + 310, { s: 44, w: 600, c: C.lo, al: seg(t, c.pred, c.wrong, .2, .25) }); g.restore();
      if (wr > 0) { const w = 156, h = 116, x0 = 102, y0 = 122, n = seg(t, c.wrong, c.end, .04, .62) * 62; g.save(); g.globalAlpha *= wr; for (let i = 0; i < 62; i++) { const m = i / 31 | 0, q = i % 31, X = q % 11, Y = m * 3 + (q / 11 | 0), a = clamp(n - i), f = REAL.again[m].includes(q + 1); if (a <= 0) continue; g.globalAlpha = wr * a; g.drawImage(SHEET, X * w, Y * h, w - 8, 101, x0 + X * w, y0 + Y * h, w - 8, 101); if (f) { const p = 5 + 4 * Math.sin(t * 7); box(x0 + X * w - p, y0 + Y * h - p, 146 + 2 * p, 100 + 2 * p, { s: C.bad, lw: 10, r: 6 }); } } g.restore(); const z = A(t, lerp(c.wrong, c.end, .74)); T('2', 880, 940, { s: 150, w: 600, a: 'right', c: C.bad, al: z }); T('of 62 repeated', 912, 940, { s: 60, w: 600, al: z }); } g.restore();
    }
  },

  hole(t, c) {
    const k = 24, h = HIST[0][k], R0 = 70, NR = 36, J0 = 76, NC = 84, u = 21.4, X = 60, Y = 170, hole = 112 - J0, box2 = (v, x, y, w, col, a = 1) => { box(x, y, w, w, { f: `rgb(${v},${v},${v})`, r: 3, al: a }); if (col) box(x, y, w, w, { f: col, r: 3, al: a }); };
    const crop = (st, en, near, al) => {                                    // real pixels around the seam
      if (al <= 0) return; g.save(); g.globalAlpha = al; const a = seg(t, st, en, .12, .24), m = ease(seg(t, st, en, .36, .72)); for (let i = 0; i < NR; i++) { const s = h.s[R0 + i] - J0; for (let j = 0; j < NC + 1; j++) { if (j === s) continue; const mv = j > s && (!near || j < hole), v = h.img[R0 + i][J0 + j] ?? 128, xx = X + (j - (mv ? m : 0)) * u; if (xx > X + NC * u - 1) continue; box2(v, xx + 1, Y + i * u + 1, u - 2, mv && a > 0 ? (near ? C.up : C.lo) + (m > 0 && m < 1 ? 'c0' : '80') : null); } if (s >= 0 && s < NC) box(X + s * u + 1, Y + i * u + 1, u - 2, u - 2, { f: '#fff', r: 3, al: 1 - m }); if (near) box(X + (hole - 1) * u + 3, Y + i * u + 3, u - 6, u - 6, { s: C.up, lw: 3, r: 3, al: seg(m, 0, 1, .7, 1) }); }
      if (near) for (const e of [16, 40]) line([[X + (e === 40 ? hole : hole - 24) * u, Y - 22], [X + (e === 40 ? hole : hole - 24) * u, Y + NR * u + 22]], '#fff', 6, { al: seg(t, st, en, 0, .1) }); if (near) T('one slab', X + (hole - 12) * u, Y - 14, { s: 38, w: 600, a: 'center', al: seg(t, st, en, 0, .1) }); g.restore(); };
    crop(0, c.ours, false, 1 - A(t, c.ours - .3, .3)); crop(c.ours, c.read, true, A(t, c.ours, .3) * (1 - A(t, c.read - .3, .3)));
    const rd = A(t, c.read, .3) * (1 - A(t, c.mirror - .3, .3));
    if (rd > 0) {
      g.save(); g.globalAlpha = rd; for (let i = 0; i < 24; i++) { box(120 + i * 70, 170, 60, 100, { f: '#2c5a7c', r: 5 }); box(120 + i * 70, 840, 60, 90, { f: '#24303b', s: C.up, r: 5 }); } T('SRAM', 1812, 232, { s: 36, w: 600 }); T('DP', 1812, 900, { s: 48, w: 600 });
      for (let q = Math.floor((t - c.read) * 1.6) - 3, e = q + 5; q < e; q++) { const p = (t - c.read) * .55 - q * .34 + .1; if (p < 0 || p > 1) continue; const r = R0 + ((q + 4) * 3) % 50, s = clamp(h.s[r] - 88, 4, 19) | 0, m = ease((p - .25) / .4), y = lerp(290, 780, p); for (let j = 0; j < 25; j++) { if (j === s) { box2(255, 120 + j * 70 + 4, y, 52, C.lo, 1 - ease(p / .3)); continue; } const xx = 120 + (j - (j > s ? m : 0)) * 70 + 4; if (j === 24 && m < .5) continue; box2(h.img[r][88 + j] ?? 128, xx, y, 52, j > s ? C.up + '70' : null); } } g.restore();
    }
    const mi = A(t, c.mirror, .3);
    if (mi > 0) {
      g.save(); g.globalAlpha = mi; const e = c.end, fl = ease(seg(t, c.mirror, e, .5, .66)), bank = i => 120 + i * 70, hit = seg(t, c.mirror, e, .22, .3) * (1 - fl), go = seg(t, c.mirror, e, .05, .25), low = lerp(6, 17, fl), pulse = .6 + .4 * Math.sin(t * 9); for (let i = 0; i < 24; i++) { const f = i === 6 ? (hit > 0 ? C.bad : C.up) : i === 17 && fl > .97 ? C.lo : '#2c3a47'; box(bank(i), 490, 60, 110, { f, r: 5 }); }
      const row = (y, col, m) => { for (let i = 0; i < 24; i++) { const j = lerp(i, 23 - i, m); box(bank(0) + j * 70, y, 60, 60, { f: mix('#1b242d', col, .25 + .7 * i / 23), r: 4, al: .95 }); } }; row(190, C.up, 0); row(840, C.lo, fl);
      line([[bank(6) + 30, 266], [bank(6) + 30, 470]], C.up, 18, { k: go, head: 34 }); line([[bank(0) + low * 70 + 30, 824], [bank(0) + low * 70 + 30, 620]], C.lo, 18, { k: go, head: 34 }); if (hit > 0) { cross(bank(6) + 30, 545, 46, '#fff', hit * pulse); } T('upper half', 120, 168, { s: 38, w: 600, c: C.up }); T('lower half', 1800, 950, { s: 38, w: 600, c: C.lo, a: 'right' }); const ok = seg(t, c.mirror, e, .7, .76); check(bank(6) + 30, 545, 30, C.bg, ok, 1); check(bank(17) + 30, 545, 30, C.bg, ok, 1); g.restore();
    }
  },

  mem(t, c) {
    const p1 = seg(t, 0, c.ptr, .05, .45), q = A(t, c.ptr, .4), b = A(t, c.bor, .4), u = 1130 / DIE[0], X0 = 80, Y0 = 158, Q = REAL.sram, pos = i => [X0 + Q[i][1] * u, Y0 + (DIE[1] - Q[i][2] - SR[1]) * u], sw = SR[0] * u, sh = SR[1] * u, cn = { IMG: 0, PTR: 0, WAL: 0 }, IMGS = Q.map((r, i) => i).filter(i => Q[i][0] === 'IMG');
    box(X0 - 12, Y0 - 12, DIE[0] * u + 24, DIE[1] * u + 24, { f: '#0a0e13', s: C.line, lw: 4, r: 4 }); g.save(); g.globalAlpha *= .8 * A(t, .3, .8); g.imageSmoothingEnabled = true; g.drawImage(LOGIC, X0, Y0, DIE[0] * u, DIE[1] * u); g.restore();
    for (let i = 0; i < 32; i++) { const [x, y] = pos(i), kd = Q[i][0], n = cn[kd]++, lv = kd === 'IMG' ? ease(clamp(p1 * 30 - n)) : kd === 'PTR' ? ease(seg(t, c.ptr, c.bor, 0, .2)) : ease(seg(t, c.bor, c.end, .1, .6)), foc = b > 0 ? kd === 'WAL' : q > 0 ? kd === 'PTR' : kd === 'IMG', pu = foc && kd !== 'IMG' ? 5 + 3 * Math.sin(t * 5) : 0; box(x - pu, y - pu, sw + 2 * pu, sh + 2 * pu, { f: '#1b242d', s: foc ? KIND[kd] : '#46525e', lw: foc ? 5 : 3, r: 4 }); box(x + 7, y + 7 + (sh - 14) * (1 - lv), sw - 14, (sh - 14) * lv, { f: KIND[kd], r: 2, al: foc ? .85 : .22 }); }
    T(b > .5 ? '3' : q > .5 ? '5' : '24', 1560, 330, { s: 230, w: 600, a: 'center', c: b > .5 ? C.lo : q > .5 ? C.ok : C.up }); T(b > .5 ? 'borders' : q > .5 ? 'directions' : 'image', 1560, 410, { s: 60, w: 600, a: 'center' });
    const s = (1 - q) * seg(t, 0, c.ptr, .45, .5); if (s > 0) { for (let i = 0; i < 24; i++) box(1290 + i * 23, 850, 18, 80, { f: C.up, r: 3, al: s * .5 }); T('24 lanes', 1560, 985, { s: 40, w: 600, a: 'center', al: s }); for (let w = 0; w < 4; w++) { const p = ((t * .8 + w / 4) % 1); for (let i = 0; i < 24; i++) { const [x, y] = pos(IMGS[i]), e = ease(p); box(lerp(x + sw / 2, 1299 + i * 23, e) - 9, lerp(y + sh / 2, 880, e * e) - 9, 18, 18, { f: '#fff', r: 3, al: s * (1 - Math.abs(p - .5)) }); } } }
    const d = q * (1 - b); if (d > 0) { const u = 74, X = 1375, Y = 470, st = Math.floor((t - c.ptr) * 1.4) % 5; g.save(); g.globalAlpha = d; for (let r = 0; r < 5; r++) for (let j = 0; j < 5; j++) { const on = j === 2; box(X + j * u, Y + r * u, u - 8, u - 8, { f: on ? C.ok : '#22303a', r: 5 }); T((j + r) % 5 + 1, X + j * u + 33, Y + r * u + 47, { s: 38, w: 600, a: 'center', c: on ? C.bg : C.mute }); } line([[X + 2 * u + 33, Y + 5 * u + 26], [X + 2 * u + 33, Y - 26]], '#fff', 12, { k: ease(((t - c.ptr) * .7) % 1 * 1.6), head: 26 }); T('5 rows, 1 read', 1560, 920, { s: 54, w: 600, a: 'center' }); g.restore(); }
    T('full', 1560, 640, { s: 150, w: 600, a: 'center', c: C.lo, al: seg(t, c.bor, c.end, .6, .66) });
  },

  gain(t, c) {
    const o1 = 1 - A(t, c.chip - .3, .3), V = window.VERSIONS; if (o1 > 0) {
      g.save(); g.globalAlpha = o1; const R = REAL.race, now = seg(t, .3, c.win + .5) * R.newEnd, z = 4.52; RACE.forEach((q, i) => { const x = 70 + i * 930, k = chipRun(q, now, x, 214, z), fin = now >= q.end; T(q.name, x, 184, { s: 56, w: 600, c: i ? C.lo : C.fg }); T(num(Math.floor(Math.min(now, q.end))), x + 188 * z, 184, { s: 56, w: 600, a: 'right', c: fin ? C.ok : C.fg }); T(k, x + 128, 916, { s: 118, w: 600, a: 'right' }); T('seams', x + 146, 916, { s: 46, c: C.mute }); const left = !i && now >= R.newEnd && now < q.out; T(fin ? 'done' : left ? 32 - k + ' to go' : now < 6016 ? 'image in' : now > q.out ? 'image out' : '', x + 188 * z, 916, { s: fin || left ? 90 : 56, w: 600, a: 'right', c: left ? C.bad : C.ok }); });
      T('cycles, simulation of both chips', 960, 974, { s: 30, a: 'center', c: C.mute }); g.restore(); }
    const o2 = A(t, c.chip, .3); if (o2 <= 0) return; g.save(); g.globalAlpha = o2; const time = v => v[2] * v[3] / 1000, dim = v => [v[4] * 285, time(v) * 5], n = V.length - 1, ch = seg(t, c.chip, c.small, .25, .6), at0 = j => j < 3 ? lerp(c.small, c.final, [.24, .62, .82][j]) : lerp(c.final, c.end, .02 + (j - 3) * .07), i = 1 + Math.max(0, V.slice(2).findLastIndex((_, j) => t >= at0(j))), f = ease((t - at0(i - 1)) / .45), last = at0(n - 1), v6 = dim(V[0]), v7 = dim(V[1]);
    let W, HH, at; if (t < c.small) { const kh = ease(clamp(ch * 2)), kw = ease(clamp(ch * 2 - 1)); W = lerp(v6[0], v7[0], kw); HH = lerp(v6[1], v7[1], kh); } else { const a = dim(V[i]), b = dim(V[i + 1]); W = lerp(a[0], b[0], f); HH = lerp(a[1], b[1], f); } at = W / 285 * HH / 5 / 100;
    const X = 170, Y = 890; box(X, Y - v6[1], ...v6, { s: '#8a98a6', lw: 5, r: 0 }); const g2 = A(t, c.small); box(X, Y - v7[1], ...v7, { s: C.lo, lw: 3, r: 0, al: g2 * .5 }); box(X, Y - HH, W, HH, { f: t < c.small ? C.lo : C.up, r: 0, al: .85 }); line([[X, Y + 30], [X + 1060, Y + 30]], C.mute, 4, { head: 16 }); T('area', X + 1060, Y + 76, { s: 38, c: C.mute, a: 'right' }); g.save(); g.translate(X - 40, Y); g.rotate(-Math.PI / 2); line([[0, 0], [740, 0]], C.mute, 4, { head: 16 }); T('time', 720, -20, { s: 38, c: C.mute, a: 'right' }); g.restore();
    T(at.toFixed(2), 1840, 420, { s: 260, w: 600, a: 'right' }); T('area × time', 1840, 490, { s: 42, c: C.mute, a: 'right' }); T('−6%', 1840, 690, { s: 150, w: 600, a: 'right', c: C.lo, al: seg(t, c.chip, c.small, .75, .8) * (1 - g2) }); if (t > at0(0) && t < last) { const s = window.STEPS[i]; T(s[1], 1840, 660, { s: 54, w: 600, a: 'right', c: C.up, f: 660 }); T(s[2], 1840, 780, { s: 110, w: 600, a: 'right', c: C.up }); } const fi = A(t, last); T('−19%', 1840, 720, { s: 200, w: 600, a: 'right', c: C.ok, al: fi }); g.restore();
  },

  choose(t, c) {
    const o1 = 1 - A(t, c.photo - .3, .3), lock = seg(t, 0, c.ex, .2, .26), a1 = seg(t, 0, c.ex, .45, .7), a2 = seg(t, 0, c.ex, .72, .95);
    if (o1 > 0) {
      g.save(); g.globalAlpha = o1; [0, 1].forEach(n => { put(image(n, 0), 100, 150 + n * 400, 2.75, { al: 1 - .7 * lock }); const y = 326 + n * 400; box(308, y - 12, 100, 84, { f: '#fff', r: 10, al: lock * (1 - A(t, c.ex, .3)) }); g.save(); g.globalAlpha *= lock * (1 - A(t, c.ex, .3)); g.strokeStyle = '#fff'; g.lineWidth = 14; g.beginPath(); g.arc(358, y - 12, 32, Math.PI, 0); g.stroke(); g.restore(); });
      const ex = A(t, c.ex, .3), dots = (x, n, k, col) => { for (let i = 0; i < n; i++) box(x + (i % 9) * 60, 170 + (i / 9 | 0) * 60, 44, 44, { f: col, r: 22, al: clamp(k * n - i) * (1 - .8 * ex) }); }; dots(740, 75, a1, C.up); dots(1310, 74, a2, C.lo); T('75 choose', 740, 780, { s: 60, w: 600, c: C.up, al: a1 }); T('74 check', 1310, 780, { s: 60, w: 600, c: C.lo, al: a2 });
      if (ex > 0) { const p = [.32, .68, .74], bin = ease(seg(t, c.ex, c.photo, .86, .97)); T('−73', 358, 575, { s: 170, w: 600, a: 'center', c: C.ok, al: seg(t, c.ex, c.photo, p[0], p[0] + .05) }); [[980, p[1]], [1550, p[2]]].forEach(([x, q]) => { const a = seg(t, c.ex, c.photo, q, q + .05); T('slower', x, 460, { s: 130, w: 600, a: 'center', c: C.bad, al: a }); }); if (bin > 0) { box(0, 120, 1920, 860, { f: C.bg, r: 0, al: Math.min(1, bin * 2) * .85 }); cross(960, 520, 230, C.bad, 1, bin); } } g.restore();
    }
    const ph = A(t, c.photo, .3) * (1 - A(t, c.dead - .3, .3)); if (ph > 0) {
      g.save(); g.globalAlpha = ph; const w = 108, h = 73.5, a0 = seg(t, c.photo, c.avg, 0, .4) * 24, a1 = seg(t, c.photo, c.avg, .45, .95) * 24, k = ease(seg(t, c.avg, c.dead, .05, .45)), big = ease(seg(t, c.avg, c.dead, 0, .2)); g.save(); g.globalAlpha *= 1 - .8 * big;
      for (let i = 0; i < 128; i++) { const q = i % 16, r = i / 16 | 0, a = clamp(a0 - q - r), f = clamp((a1 - q - r) * 1.2), X = 96 + q * w, Y = 124 + r * h * 1.17; if (a <= 0) continue; g.save(); g.globalAlpha *= a; g.drawImage(PHOTO, q * 94, r * 64, 94, 64, X, Y, w - 5, h * 1.17 - 5); if (f > 0) { box(X, Y, w - 5, h * 1.17 - 5, { f: '#0b2415', r: 0, al: .66 * f }); T('−' + REAL.photo[i] + '%', X + w / 2 - 2, Y + 54, { s: 38, w: 600, a: 'center', c: C.ok, al: f }); } g.restore(); }
      g.restore(); T('−' + Math.round(100 * REAL.gain.mean * k) + '%', 960, 600, { s: 380, w: 600, a: 'center', c: C.ok, al: big }); T('128 of the 149 test photos: BSDS500, Kodak. Cycles against version 6.', 960, 936, { s: 30, a: 'center', c: C.mute }); g.restore(); }
    const de = A(t, c.dead, .3) * (1 - A(t, c.left - .3, .3)); if (de > 0) { g.save(); g.globalAlpha = de; [['Two seams', 'per pass', .22], ['A row every', '5 cycles', .46], ['Fewer', 'SRAMs', .72]].forEach((r, i) => { const a = seg(t, c.dead, c.left, r[2], r[2] + .05), x = 100 + i * 590; box(x, 250, 540, 560, { f: C.panel, r: 12, al: a }); const m = x + 270; g.save(); g.globalAlpha *= a; if (i === 0) [-60, 60].forEach(d => line(Array.from({ length: 21 }, (_, q) => [m + d + 24 * Math.sin(q * .6 + d), 310 + q * 13]), C.lo, 12)); if (i === 1) for (let q = 0; q < 5; q++) box(m - 190 + q * 78, 330, 66, 200, { f: C.up, r: 5, al: .9 - .1 * q }); if (i === 2) for (let q = 0; q < 8; q++) box(m - 186 + (q % 4) * 96, 310 + (q / 4 | 0) * 130, 82, 114, { f: q > 5 ? null : '#56636f', s: '#8c9aa8', r: 6 }); T(r[0], m, 660, { s: 60, w: 600, a: 'center' }); T(r[1], m, 736, { s: 60, w: 600, a: 'center' }); g.restore(); cross(m, 435, 120, C.bad, .9, seg(t, c.dead, c.left, r[2] + .1, r[2] + .18)); }); g.restore(); }
    const le = A(t, c.left, .3); if (le > 0) { g.save(); g.globalAlpha = le; const k = ease(seg(t, c.left, c.end, .1, .5)), R = 320, a0 = -Math.PI / 2, full = 2 * Math.PI; g.lineWidth = 90; g.strokeStyle = C.up; g.beginPath(); g.arc(960, 540, R, a0, a0 + full * .982 * k); g.stroke(); const e = seg(t, c.left, c.end, .6, .66); g.globalAlpha *= e; g.strokeStyle = C.lo; g.beginPath(); g.arc(960, 540, R, a0 - full * .018, a0 - .004); g.stroke(); T('1.8%', 960, 590, { s: 170, w: 600, a: 'center', c: C.lo }); g.restore(); }
  },

  verify(t, c) {
    const o = 1 - A(t, c.elev - .3, .3); if (o > 0) { g.save(); g.globalAlpha = o; const n = ease(seg(t, 0, c.elev, .4, .65)), m = ease(seg(t, 0, c.elev, .62, .92)); const bad = m > 0 ? 1 : 0, tl = (im, i, cols, rows, w, h, W, H0, al) => { if (al > 0) { g.save(); g.globalAlpha *= al; g.drawImage(im, (i % cols) * w, (i / cols | 0) * h, w, h, 60 + (i % cols) * W, 124 + (i / cols | 0) * H0, W - 6, H0 - 6); g.restore(); } }; for (let i = 0; i < 128; i++) tl(PHOTO, i, 16, 8, 94, 64, 112.5, 106, clamp(seg(t, 0, c.elev, .1, .55) * 140 - (i * 53) % 128) * .5 * (1 - clamp(m * 6))); g.imageSmoothingEnabled = false; for (let i = 0; i < 24; i++) tl(HARD, i, 6, 4, 188, 128, 300, 212, clamp(m * 30 - (i * 7) % 24) * .6 * bad); g.imageSmoothingEnabled = true; if (n > 0) box(600, 270, 720, 250, { f: C.bg + 'e6', r: 16, al: clamp(n * 8) }); if (m > 0) box(440, 560, 1040, 250, { f: C.bg + 'e6', r: 16, al: clamp(m * 8) }); T(num(Math.round(1453 * n)), 960, 485, { s: 250, w: 600, a: 'center', al: clamp(n * 8) }); T('+ ' + num(Math.round(20000 * m)), 960, 760, { s: 230, w: 600, a: 'center', al: clamp(m * 8), f: 980 }); g.restore(); }
    const b = A(t, c.elev, .3); if (b <= 0) return; g.save(); g.globalAlpha = b; const Y = 900, s = .245, cut = ease(seg(t, c.eq, c.never, .2, .42)), cy = lerp(130, Y - 2047 * s, cut), eq = seg(t, c.eq, c.never, .5, .55), red = seg(t, c.eq, c.never, .8, .86), nv = A(t, c.never, .3); box(0, 116, 1920, 860, { f: C.bad, r: 0, al: red * .35 * (1 - .6 * nv) });
    [[520, 2380, C.lo], [1080, 3010, C.up]].forEach(([x, v, col], i) => { const k = ease(seg(t, c.elev, c.eq, .1 + i * .08, .3 + i * .08)), top = Math.max(cut > 0 ? cy : 0, Y - v * s * k); if (cut > 0) box(x, Y - v * s, 320, v * s, { s: col, lw: 4, r: 0, al: .5 }); box(x, top, 320, Y - top, { f: col, r: 0 }); T(['old', 'new'][i], x + 160, Y - 40, { s: 70, w: 600, a: 'center', c: C.bg, al: k }); }); const ck = seg(t, c.elev, c.eq, .72, .8) * (1 - A(t, c.eq, .3)); check(1660, 500, 130, C.ok, ck, ck);
    if (t > c.eq) { box(300, cy - 22, 1300, 22, { f: '#fff', r: 0, al: A(t, c.eq, .3) }); T('2,047', 280, cy + 12, { s: 84, w: 600, a: 'right', al: seg(cut, 0, 1, .9, 1) }); T('=', 960, 730, { s: 220, w: 600, a: 'center', c: red > 0 ? C.bad : C.ok, al: eq }); cross(1740, 560, 110, C.bad, red, red); } if (nv > 0) { g.save(); g.translate(960, 520); g.rotate(-.12); g.scale(lerp(1.6, 1, nv), lerp(1.6, 1, nv)); box(-640, -130, 1280, 230, { f: C.bg + 'f0', s: C.bad, lw: 14, r: 16, al: nv }); T('never submitted', 0, 32, { s: 160, w: 600, a: 'center', c: C.bad, al: nv }); g.restore(); } g.restore();
  },

  grind(t, c) {                                                            // the die fills 1454 x 962 pixels of the picture; the first lists are real, the later ones a part of the third
    const D = window.ENDS, w = 1130, hh = w * CHIP.height / CHIP.width, x = 80, y = 150; let i; if (t < c.stop) i = [0, 1, 2, 3].filter(q => t >= lerp(0, c.stop, [.4, .62, .72, .82][q])).pop() ?? 0; else i = t < c.zero - .8 ? 3 : 3 + Math.round(ease(seg(t, c.zero - .8, c.floor, 0, .55)) * (D.length - 4)); const n = D[i], z = n === 0;
    g.save(); g.globalAlpha = .55 + .45 * (z ? 1 : 0); g.drawImage(CHIP, x, y, w, hh); g.restore(); for (let q = 0; q < n; q++) { const e = REAL.ends[Math.min(2, i)][q]; if (!e) continue; const px = x + w * (28 + 1454 * e[0] / DIE[0]) / 1495, py = y + hh * (978 - 962 * e[1] / DIE[1]) / 1009, r = 11 + 4 * Math.sin(t * 5 + q); box(px - r * 1.9, py - r * 1.9, 3.8 * r, 3.8 * r, { f: '#ff3b3b55', r: 2 * r }); box(px - r, py - r, 2 * r, 2 * r, { f: '#ff4d4d', s: '#fff', lw: 3, r }); }
    T(n, 1560, 480, { s: 340, w: 600, a: 'center', c: z ? C.ok : C.bad }); T('paths too slow', 1560, 550, { s: 46, a: 'center', al: 1 - A(t, c.floor) }); const s = A(t, c.stop) * (1 - A(t, c.floor - .2)), p = A(t, c.push) * (1 - A(t, c.floor - .2)); T('AI', 1270, 690, { s: 44, w: 600, c: C.lo, al: s }); T('“That’s it for today.”', 1370, 690, { s: 50, w: 600, al: s }); T('We', 1270, 800, { s: 44, w: 600, c: C.ok, al: p }); T('“Keep going.”', 1370, 800, { s: 72, w: 600, al: p });
    const f = A(t, c.floor); T('1.54 ns', 1560, 740, { s: 130, w: 600, a: 'center', al: f }); line([[1290, 800], [1830, 800]], C.bad, 14, { k: f }); T('SRAM limit 1.536', 1560, 866, { s: 52, w: 600, a: 'center', c: C.bad, al: f });
  },

  after(t, c) {                                                            // AFTER in data.js; moving the images takes 2 x (6,016 + 4,992) cycles in both designs
    const [, , cyc, ns] = window.AFTER.steps.at(-1), sp = window.AFTER.paths, io = 2 * (6016 + 4992), Y3 = '#f2cf63';
    const nq = ease((t - 4.1) / .9); T('experiment, not submitted', lerp(1500, 1820, nq), lerp(590, 96, nq), { s: lerp(110, 50, nq), w: 600, a: 'right', c: C.bad, al: A(t, 2.3) });
    const bu = 1700 / 88.8, bar = (y, a, b, k, name, col) => { T(name, 100, y - 24, { s: 44, w: 600, al: k, c: col }); [[0, a / 2, C.ok, 'in'], [a / 2, b, C.up, 'compute'], [a / 2 + b, a / 2, C.ok, 'out']].forEach(([x, w, f, s]) => { box(100 + x * bu, y, w * bu - 6, 150, { f, r: 4, al: k }); T(s, 100 + (x + w / 2) * bu, y + 96, { s: 60, w: 600, a: 'center', c: C.bg, al: k }); }); };
    const a1 = io * 1.54 / 1000, b1 = (57691 - io) * 1.54 / 1000, a2 = io * ns / 1000, b2 = (cyc - io) * ns / 1000;
    const o1 = 1 - A(t, c.two - .3, .3); if (o1 > 0) { g.save(); g.globalAlpha = o1; bar(400, a1, b1, seg(t, c.why, c.two, .42, .46), 'submitted: one clock', C.fg); T('38% in and out', 960, 760, { s: 110, w: 600, a: 'center', c: C.ok, al: seg(t, c.why, c.two, .66, .71) }); g.restore(); }
    const o4 = A(t, c.gain, .3) * (1 - A(t, c.ring - .3, .3)); if (o4 > 0) { const k = ease(seg(t, c.gain, c.ring, .12, .4)); g.save(); g.globalAlpha = o4; bar(230, a1, b1, 1, 'submitted: one clock', C.fg); bar(500, lerp(a1, a2, k), lerp(b1, b2, k), 1, 'two clocks', C.lo); T(`in and out: ${a1.toFixed(1)} → ${a2.toFixed(1)} µs`, 960, 840, { s: 100, w: 600, a: 'center', c: C.ok, al: seg(t, c.gain, c.ring, .4, .5) }); g.restore(); }
    const o3 = A(t, c.two, .3) * (1 - A(t, c.gain - .3, .3)); if (o3 > 0) {      // the clock maker: high half of tick 1, low half of tick 2, OR
      g.save(); g.globalAlpha = o3; const X = q => 420 + q * 150, N = 9, h = 80, yo = 250, yn = 335, ya = 520, yb = 660, yc = 830, on = A(t, c.count, .3), al3 = A(t, c.safe + 2.9, .4), name = (s, y, col, al, s2) => { T(s, 100, y - 26, { s: 44, w: 600, c: col, al }); if (s2) T(s2, 100, y + 18, { s: 38, c: C.mute, al }); };
      const wave = (hi, y, col, k, lw = 7) => { const p = [[X(0), y]]; hi.forEach(([a, b]) => p.push([X(a), y], [X(a), y - h], [X(b), y - h], [X(b), y])); p.push([X(N), y]); line(p, col, lw, { k }); };
      const now = t > c.count + 1.2 ? ((t - c.count - 1.2) * 1.5) % N : -1; if (now >= 0) line([[X(now), yo - h - 24], [X(now), t > c.both + 1 ? yc + 16 : t > c.high ? yb + 16 : yn + 34]], '#ffffff', 4, { al: .28 });
      wave(Array.from({ length: N }, (_, i) => [i, i + .5]), yo, C.ok, seg(t, c.two, c.count, .08, .4)); name('outside', yo, C.ok, 1, '1.10 ns');
      const lim = seg(t, c.two, c.count, .42, .47) * (1 - on); T('SRAMs need 1.54 ns', 1095, 480, { s: 100, w: 600, a: 'center', c: C.bad, al: lim }); T('core: a slower clock', 1095, 640, { s: 100, w: 600, a: 'center', c: C.up, al: seg(t, c.two, c.count, .68, .73) * (1 - on) });
      name('counter', yn + 30, mix('#e8edf2', C.ok, al3), on); for (let i = 0; i < N; i++) { const q = i % 3, me = now >= i && now < i + 1, r = me ? 40 : 32; box(X(i + .5) - r, yn - r + 4, 2 * r, 2 * r, { f: [Y3, C.lo, '#46525e'][q], r, al: A(t, c.count + .45 + i * .16, .2) * (me ? 1 : .8) }); T(q + 1, X(i + .5), yn + 20, { s: 46, w: 600, a: 'center', c: q < 2 ? C.bg : C.mute, al: A(t, c.count + .45 + i * .16, .2) }); }
      const fall = (i, off, y, c0, col) => { const k = ease((t - c0 - .55 - i * .05) / .75), m = ease((t - c.both - .35 - i * .05) / .8), x = X(i + off), w = X(.5) - X(0), a = clamp((t - c0 - .1) / .3); box(x, yo - h, w, h, { f: col, r: 0, al: a * .55 }); box(x, lerp(yo, y, k) - h, w, h, { f: col, r: 0, al: a * (1 - .55 * m) }); if (m > 0) box(x, lerp(y, yc, m) - h, w, h, { f: mix(col, C.up, m), r: 0 }); };
      const ka = A(t, c.high, .4), kb = A(t, c.low, .4), kc = A(t, c.both, .4); name('gate 1', ya, mix(Y3, C.ok, al3), ka, 'high half'); name('gate 2', yb, mix(C.lo, C.ok, al3), kb, 'low half'); name('core', yc, C.up, kc, ns ? (ns * 1.5).toFixed(2) + ' ns' : ''); line([[X(0), ya], [X(N), ya]], '#5b6a78', 4, { k: ka }); line([[X(0), yb], [X(N), yb]], '#5b6a78', 4, { k: kb });
      for (let i = 0; i < N; i++) { if (i % 3 === 0 && ka > 0) fall(i, 0, ya, c.high, Y3); if (i % 3 === 1 && kb > 0) fall(i, .5, yb, c.low, C.lo); }
      wave([0, 1.5, 3, 4.5, 6, 7.5].map(a => [a, a + .5]), yc, C.up, ease((t - c.both - 1) / 1.1)); T('OR', 330, yc - 26, { s: 44, w: 600, a: 'right', c: mix('#e8edf2', C.ok, al3), al: kc });
      for (let i = 0; i < 6; i++) { const k = A(t, c.safe + .2 + i * .12, .3), a = X(i * 1.5) + 6, b = X(i * 1.5 + 1.5) - 6; line([[a, yc + 26], [b, yc + 26]], C.fg, 5, { al: k }); line([[a, yc + 14], [a, yc + 38]], C.fg, 5, { al: k }); line([[b, yc + 14], [b, yc + 38]], C.fg, 5, { al: k }); T('1.65 ns', (a + b) / 2, yc + 82, { s: 44, w: 600, a: 'center', al: k }); }
      const sk = A(t, c.safe + 1.4, .35); T('SRAMs need 1.54 ns', 1720, yc + 132, { s: 44, w: 600, a: 'right', c: C.ok, al: sk }); check(1752, yc + 118, 18, C.ok, sk, sk); g.restore(); }
    const o2 = A(t, c.ring, .3); if (o2 <= 0) return; g.save(); g.globalAlpha = o2; const m = ease(seg(t, c.ring, c.end, .12, .5)), u = .92, w = lerp(DIE[0], REAL.die[1][0], m) * u, h = lerp(DIE[1], REAL.die[1][1], m) * u, X = 560 - w / 2, Y = 545 - h / 2; box(X - 10, Y - 10, w + 20, h + 20, { f: '#22303c', s: C.line, lw: 4, r: 4 });
    REAL.sram.forEach((q, i) => { const k = ease(clamp(seg(t, c.ring, c.end, .1, .52) * 1.6 - i * .018)), x = lerp(q[1], q[3], k), y = lerp(q[2], q[4], k), H0 = h / u; box(X + x * u, Y + (H0 - y - SR[1]) * u, SR[0] * u, SR[1] * u, { f: mix(KIND[q[0]], '#1b242d', .25), s: C.bg, lw: 3, r: 4 }); }); T('logic', X + w * .5, Y + h * .53, { s: 50, w: 600, a: 'center', c: C.fg, al: seg(t, c.ring, c.end, .42, .5) });
    const pa = seg(t, c.ring, c.end, .5, .56), n = Math.round(lerp(...sp, ease(seg(t, c.ring, c.end, .56, .8)))); T(sp[0], 1470, 330, { s: 110, w: 600, a: 'center', c: C.mute, al: pa }); line([[1470, 360], [1470, 440]], C.mute, 10, { k: seg(t, c.ring, c.end, .56, .66), head: 22 }); T(n, 1470, 720, { s: 300, w: 600, a: 'center', c: n === sp[1] ? C.fg : C.bad, al: pa }); T('paths too slow', 1470, 800, { s: 56, w: 600, a: 'center', al: pa }); g.restore();
  },

  tricks(t, c) {                                                           // the numbers are those of the slides
    T('experiment, not submitted', 1820, 96, { s: 50, w: 600, a: 'right', c: C.bad }); const Y3 = '#f2cf63';
    const p1 = 1 - A(t, c.bits - .3, .3); if (p1 > 0) {                      // 1: the gap between two rows, tried once and too slow, now with the slower core clock
      g.save(); g.globalAlpha = p1; const f = ease(seg(t, c.back, c.five, .4, .5)), red = seg(t, c.back, c.five, .52, .57) * (1 - seg(t, c.back, c.five, .74, .82)), ok = A(t, c.five - .2, .4), G = lerp(6, 5, f) * 27, col = ok > 0 ? mix(C.up, C.ok, ok) : mix(C.up, C.bad, red);
      for (let j = 0; j < 8; j++) { const a = A(t, .25 + j * .16, .25), x = 250 + j * G, y = 170 + j * 97; T('row ' + (j + 1), x - 20, y + 48, { s: 38, a: 'right', c: C.mute, al: a }); box(x, y, 215, 70, { f: col, r: 6, al: a }); if (j) { line([[x, y - 97 + 84], [x, y - 14]], C.mute, 4, { al: a }); } }
      const n = f < .5 ? 6 : 5; T(n, 1500, 390, { s: 300, w: 600, a: 'center', c: ok > 0 ? mix('#e8edf2', C.ok, ok) : mix('#e8edf2', C.bad, red), al: A(t, .7) }); T('cycles to the next row', 1500, 470, { s: 52, w: 600, a: 'center', al: A(t, .7) }); T('too slow', 1500, 580, { s: 72, w: 600, a: 'center', c: C.bad, al: red }); T('−1.2% cycles', 1500, 580, { s: 72, w: 600, a: 'center', c: C.ok, al: seg(t, c.five, c.bits, .35, .5) }); g.restore(); }
    const p2 = A(t, c.bits, .3) * (1 - A(t, c.early - .3, .3)); if (p2 > 0) {   // 2: a cost as 14 bits, then 11; one that does not fit runs again with 14
      g.save(); g.globalAlpha = p2; const small = [412, 873, 155, 1290, 640, 1811, 97, 1034], big = 2913, late = t >= c.slow, v = late ? big : small[Math.floor((t - c.bits) / .62) % 8], drop = ease((t - c.eleven - .1) / .8), sl = seg(t, c.slow, c.same, .5, .62), over = late && sl <= 0;
      T('one cost', 195, 270, { s: 56, w: 600, c: C.mute }); T(num(v), 1725, 290, { s: 130, w: 600, a: 'right', c: late ? (sl > 0 ? C.ok : C.bad) : C.fg });
      for (let i = 0; i < 14; i++) { const x = 195 + i * 110, bit = over ? 1 : v >> (13 - i) & 1, top = i < 3, y = 350 + (top && sl <= 0 ? drop * 330 : 0), al = top ? (sl > 0 ? sl : 1 - drop) : 1; box(x, y, 100, 150, { f: over ? C.bad : late ? C.ok : top ? '#46525e' : bit ? C.lo : '#5b4536', r: 8, al }); T(bit, x + 50, y + 106, { s: 90, w: 600, a: 'center', c: over || late || bit && !top ? C.bg : C.mute, al }); }
      T('14 bits', 960, 600, { s: 72, w: 600, a: 'center', al: 1 - A(t, c.eleven, .3) }); T('11 bits', 1125, 600, { s: 72, w: 600, a: 'center', c: C.lo, al: A(t, c.eleven + .3, .3) * (1 - A(t, c.slow, .2)) }); T('does not fit in 11 bits', 1125, 600, { s: 72, w: 600, a: 'center', c: C.bad, al: A(t, c.slow + .2, .2) * (1 - clamp(sl * 3)) }); T('again, slowly, with 14 bits', 960, 600, { s: 72, w: 600, a: 'center', c: C.ok, al: clamp(sl * 3 - 2) });
      T('same answer', 540, 820, { s: 120, w: 600, a: 'center', al: A(t, c.same + .1) }); T('−6% logic', 1380, 820, { s: 120, w: 600, a: 'center', c: C.ok, al: A(t, c.same + .9) }); g.restore(); }
    const p3 = A(t, c.early, .3); if (p3 > 0) {                              // 3: pass 9 of IMG01 and its runner-up, which wins pass 10 (test.js checks it)
      g.save(); g.globalAlpha = p3; const z = 5.4, X = 100, Y = 160, nx = t >= c.guess, h = HIST[1][nx ? 10 : 9], w = h.w * z, hh = H * z, dp = ease(seg(t, c.guess, c.hit, .1, 1)), win = A(t, c.hit + .3, .4), q = seg(t, c.guess, c.hit, .4, .85);
      put(image(1, nx ? 10 : 9), X, Y, z, { al: .55 }); if (nx) { box(X, Y, w, hh / 2 * dp, { f: C.up, r: 0, al: .34 * (1 - win) }); box(X, Y + hh - hh / 2 * dp, w, hh / 2 * dp, { f: C.lo, r: 0, al: .34 * (1 - win) }); line([[X, Y + hh / 2 * dp], [X + w, Y + hh / 2 * dp]], C.up, 5, { al: 1 - win }); line([[X, Y + hh - hh / 2 * dp], [X + w, Y + hh - hh / 2 * dp]], C.lo, 5, { al: 1 - win }); }
      const lab = (s, x, col, al) => T(s, Math.max(250, x), Y + hh + 56, { s: 48, w: 600, a: 'center', c: col, al });
      if (!nx) { const s = HIST[1][9].s; line(seamPts(s, X, Y, z), '#ffffff', 10, { k: seg(t, c.early, c.guess, .22, .42) }); lab('best path', X + s[127] * z, C.fg, seg(t, c.early, c.guess, .3, .4)); line(seamPts(SECOND, X, Y, z), Y3, 9, { k: seg(t, c.early, c.guess, .56, .78), dash: [16, 12] }); lab('runner-up', X + SECOND[127] * z, Y3, seg(t, c.early, c.guess, .6, .7)); }
      else { const s = h.s, up = seamPts(s, X, Y, z, 0, MID).reverse(), dn = seamPts(s, X, Y, z, MID - 1, H), col = win > 0 ? mix(Y3, C.ok, win) : Y3; line(seamPts(s, X, Y, z), Y3, 5, { dash: [16, 12], al: .8 * (1 - win) }); [up, dn].forEach(p => line(p, col, lerp(10, 16, win), { k: q })); lab(win > 0 ? 'it wins: ready' : 'traced early', X + s[127] * z, col, clamp(q * 4)); }
      const d = 235, r = 95, x0 = 1140, blk = (s, x, y, bw, f, al) => { box(x, y, bw - 6, 96, { f, r: 6, al }); T(s, x + bw / 2 - 3, y + 62, { s: 38, w: 600, a: 'center', c: C.bg, al }); }, o = A(t, c.early + .3), m = A(t, c.guess + .2), sv = A(t, c.hit + .9);
      T('before', x0, 210, { s: 48, w: 600, al: o }); [0, 1].forEach(i => { blk('DP', x0 + i * (d + r), 235, d, C.up, o); blk('trace', x0 + i * (d + r) + d, 235, r, C.fg, o); });
      T('now', x0, 430, { s: 48, w: 600, c: C.ok, al: m }); [0, 1].forEach(i => { blk('DP', x0 + i * d, 455, d, C.up, m); blk('trace', x0 + i * d + d - r - 30, 561, r, Y3, m); }); line([[x0 + 2 * d + 14, 503], [x0 + 2 * (d + r) - 10, 503]], C.ok, 8, { k: sv, head: 18 }); T('saved', x0 + 2 * d + r, 560, { s: 44, w: 600, a: 'center', c: C.ok, al: sv });
      T('wrong guess: trace again', x0, 740, { s: 48, w: 600, c: C.mute, al: seg(t, c.hit, c.end, .55, .62) }); T('−1.9% cycles', x0, 850, { s: 100, w: 600, c: C.ok, al: seg(t, c.hit, c.end, .62, .7) }); g.restore(); }
  },

  more(t, c) {                                                             // the scores are AFTER.steps in data.js
    T('experiment, not submitted', 1820, 96, { s: 50, w: 600, a: 'right', c: C.bad });
    const o2 = A(t, c.score, .3); if (o2 <= 0) return; g.save(); g.globalAlpha = o2;
    const V = window.VERSIONS.map(v => v[1]), P = [...V, ...window.AFTER.steps.map(v => v[1])], n = V.length - 1, fix = P.length - 1, last = fix - 1, X = i => 130 + i * 73, Y = v => 860 - (v - 2.6) * 510, k = seg(t, c.score, c.open, .08, .42) * n + seg(t, c.score, c.open, .5, .92) * (last - n) + ease(seg(t, c.total, c.allowed, .04, .3)), ru = A(t, c.rules, .4), i0 = Math.min(fix - 1, Math.floor(k)), v = lerp(P[i0], P[i0 + 1], ease(k - i0)), at = k >= fix ? P[fix] : v, pts = i => [X(i), Y(P[i])];
    const vb = ease(seg(t, c.rules, c.end, .5, .62)); line(Array.from({ length: n + 1 }, (_, i) => pts(i)).slice(0, Math.min(n, i0) + 1).concat(k < n ? [[X(k), Y(v)]] : []), '#8a98a6', 10); if (k > n) line(Array.from({ length: i0 - n + 1 }, (_, i) => pts(n + i)).concat([[X(k), Y(at)]]), mix(C.ok, C.mute, ru), 14);
    P.forEach((p, i) => { const a = clamp((k - i) * 4 + 1), r = i > n ? 17 : 12; box(X(i) - r, Y(p) - r, 2 * r, 2 * r, { f: i > n ? mix(C.ok, C.mute, ru) : '#8a98a6', r, al: a }); }); const dl = seg(t, c.score, c.open, .42, .5); line([[X(n) + 36, 900], [X(n) + 36, 200]], C.bad, 6, { dash: [18, 14], k: dl }); T('deadline', X(n) + 36, 176, { s: 50, w: 600, a: 'center', c: C.bad, al: dl });
    T('version 6', X(0) - 20, Y(P[0]) - 34, { s: 44, w: 600, c: C.mute }); T('submitted', X(n) + 14, Y(P[n]) + 66, { s: 44, w: 600, a: 'right', c: C.mute, al: seg(k, n - .5, n) * (1 - vb) }); if (vb > 0) { box(X(n) - 26 * vb, Y(P[n]) - 26 * vb, 52 * vb, 52 * vb, { f: C.ok, r: 26 * vb }); T('3.11 submitted', X(n) + 14, Y(P[n]) + 76, { s: 52, w: 600, a: 'right', c: C.ok, al: vb }); T('best valid', X(n) + 14, Y(P[n]) + 130, { s: 44, w: 600, a: 'right', c: C.ok, al: vb }); }
    const wr = seg(t, c.bug, c.gap, .66, .78), bad = n + 2, won = clamp(k - last), ok = A(t, c.ok, .4); if (wr > 0) { line(P.map((_, i) => pts(i)).slice(bad - 1, fix), C.bad, 14, { al: wr }); for (let i = bad; i <= last; i++) { box(X(i) - 24, Y(P[i]) - 24, 48, 48, { f: C.bg, r: 24, al: wr }); cross(X(i), Y(P[i]), 20, C.bad, wr); } box(X(bad - 1) - 17, Y(P[bad - 1]) - 17, 34, 34, { f: mix(C.ok, C.mute, ru), r: 17 }); T('known bug', X(bad + 1.5), 866, { s: 48, w: 600, a: 'center', c: C.bad, al: wr }); if (won > 0) { box(X(fix) - 26 * won, Y(P[fix]) - 26 * won, 52 * won, 52 * won, { f: mix(C.ok, C.mute, ru), r: 26 * won }); T('fixed', X(fix) + 36, Y(P[fix]) + 74, { s: 48, w: 600, a: 'center', c: C.ok, al: won * (1 - A(t, c.rules - .2, .2)) }); } }
    T(at.toFixed(2), 1840, 330, { s: 210, w: 600, a: 'right', c: k > n ? (ru > 0 ? mix(C.ok, C.mute, ru) : mix(C.ok, C.bad, wr * (1 - won))) : C.fg }); line([[1424, 262], [1850, 262]], C.bad, 16, { k: wr, al: 1 - won }); T(won > .5 ? 'area × time, on paper' : 'area × time', 1840, 392, { s: 42, a: 'right', c: C.mute }); T('−10%', 1840, 540, { s: 150, w: 600, a: 'right', c: mix(C.ok, C.mute, ru), al: seg(t, c.total, c.allowed, .5, .58) }); T('after layout, not signed off', 1840, 800, { s: 32, a: 'right', c: C.mute, al: won * (1 - A(t, c.allowed - .2, .2)) }); T('two clocks: allowed', 1840, 816, { s: 42, w: 600, a: 'right', c: C.ok, al: A(t, c.allowed) * (1 - A(t, c.rules - .2, .2)) });
    T('all six break 3 course rules', 1840, 816, { s: 42, w: 600, a: 'right', c: C.bad, al: ru }); ['outputs reset too late', 'hold fix in a second synthesis run', 'protected script lines changed'].forEach((r, i) => T(r, 1840, 866 + i * 42, { s: 34, a: 'right', al: A(t, c.rules + .5 + i * .35, .3) }));
    T('6 of 6 public images', 1840, 626, { s: 44, w: 600, a: 'right', al: A(t, c.open, .3) }); T('300 of 301 special images', 1840, 684, { s: 44, w: 600, a: 'right', c: C.bad, al: wr * (1 - A(t, c.ok, .2)) }); T('4,301 of 4,301 special images', 1840, 684, { s: 44, w: 600, a: 'right', c: C.ok, al: A(t, c.ok + .2, .3) }); T('in RTL simulation', 1840, 730, { s: 36, a: 'right', c: C.mute, al: ok });
    const q = A(t, c.gap, .4) * (1 - ok); if (q > 0) {                         // the write-back queue: two places, a third row falls out; after the fix it waits (simplified: the real rule is in data.js)
      const S = [1690, 1550], y = 810, w = 120, h = 74, row = (x, yy, col, al, r = 0) => { g.save(); g.translate(x + w / 2, yy + h / 2); g.rotate(r); box(-w / 2 + 8, -h / 2 + 8, w - 16, h - 16, { f: col, r: 6, al }); g.restore(); }; g.save(); g.globalAlpha *= q; S.forEach(x => box(x, y, w, h, { s: C.fg, lw: 6, r: 10 })); T('queue', 1840, y - 18, { s: 40, w: 600, a: 'right' });
      if (t < c.fix) { const d = clamp((t - lerp(c.gap, c.fix, .32)) / .45), f = clamp((t - lerp(c.gap, c.fix, .72)) / .8); S.forEach(x => row(x, y, C.lo, 1)); row(lerp(1250, 1440, ease(d)) + 40 * f, y - 60 * Math.sin(f * 3.14) * (1 - f) + 130 * f * f, mix(C.lo, C.bad, clamp(f * 5)), clamp(d * 4) * (1 - .3 * f), f * .7); }
      else { const w1 = A(t, c.fix, .3), m = ease(clamp((t - lerp(c.fix, c.ok, .5)) / .7)); row(1480, y + 130, C.bad, .7 * (1 - w1), .7); row(S[0] + 150 * m, y, C.lo, 1 - m); row(lerp(S[1], S[0], m), y, C.lo, 1); row(lerp(1400, S[1], m), y, mix(C.up, C.ok, m), w1); T('wait', 1390, y + 52, { s: 48, w: 600, a: 'right', c: C.up, al: w1 * (1 - m) }); }
      g.restore(); }
    g.restore();
  },

  models(t, c) {
    const o = 1 - A(t, c.o55 - .3, .3); if (o > 0) { g.save(); g.globalAlpha = o; miracle(t, c.o55); g.restore(); }
    const m = A(t, c.o55, .3) * (1 - A(t, c.lead - .3, .3)); if (m > 0) {
      g.save(); g.globalAlpha = m; const col = (x, a, name, cl) => { box(x, 150, 540, 800, { f: C.panel, r: 14, al: a }); T(name, x + 270, 240, { s: 64, w: 600, a: 'center', c: cl, al: a }); }, a1 = 1, a2 = A(t, c.opus), a3 = A(t, c.astra); col(100, a1, 'Opus 5.5', '#a9b8c6'); for (let i = 0; i < 32; i++) { const x = 150 + (i % 8) * 55, y = 320 + (i / 8 | 0) * 105, k = clamp(seg(t, c.o55, c.opus, .3, .65) * 32 - i); line([[x + 20, y], [x + 30, y + 26], [x + 14, y + 52], [x + 26, y + 80]], k > 0 ? C.bad : '#5b6a78', 8); } T('0 / 32', 370, 880, { s: 110, w: 600, a: 'center', c: C.bad, al: seg(t, c.o55, c.opus, .65, .7) });
      col(690, a2, 'Opus 5.6', C.lo); const k = seg(t, c.opus, c.astra, .35, .6), cx = 960, cy = 450; g.save(); g.globalAlpha *= a2; g.lineWidth = 16; g.strokeStyle = '#46525e'; g.beginPath(); g.arc(cx, cy, 140, 0, 7); g.stroke(); g.strokeStyle = C.lo; g.beginPath(); g.arc(cx, cy, 140, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * 11 / 60 * k); g.stroke(); T(Math.round(11 * k), cx, cy + 40, { s: 120, w: 600, a: 'center' }); T('min', cx, cy + 88, { s: 38, a: 'center', c: C.mute }); g.restore(); const e = seg(t, c.opus, c.astra, .7, .92); for (let i = 0; i < 394; i++) box(728 + (i % 33) * 14.2, 670 + (i / 33 | 0) * 14.2, 11, 11, { f: C.ok, r: 5, al: a2 * clamp(e * 394 - i) }); T('394 images', 960, 906, { s: 54, w: 600, a: 'center', c: C.ok, al: e });
      col(1280, a3, 'Astra', C.up); check(1550, 400, 90, C.ok, seg(t, c.astra, c.lead, .25, .3), 1); const s = seg(t, c.astra, c.lead, .55, .62), sw = ease(seg(t, c.astra, c.lead, .72, .85)); T('our limit: 29 SRAMs', 1550, 600, { s: 52, w: 600, a: 'center', al: s }); box(1550 - 110 * (1 + .55 * sw), 760 - 75 * (1 + .55 * sw), 220 * (1 + .55 * sw), 150 * (1 + .55 * sw), { f: C.up + '30', s: sw > 0 ? C.bad : C.up, lw: 8, r: 8, al: s }); T('chip', 1550, 780, { s: 54, w: 600, a: 'center', al: s }); g.restore(); }
    const l = A(t, c.lead, .3) * (1 - A(t, c.gdp - .3, .3)); if (l > 0) { const w = 1130, k = ease(seg(t, c.lead, c.gdp, 0, .35)); g.save(); g.globalAlpha = l; g.save(); g.beginPath(); g.rect(80, 150, w * k, 780); g.clip(); g.drawImage(CHIP, 80, 150, w, w * CHIP.height / CHIP.width); g.restore(); T('32', 1560, 420, { s: 260, w: 600, a: 'center', c: C.lo }); T('SRAMs', 1560, 490, { s: 60, w: 600, a: 'center' }); T('Opus 5.6', 1560, 680, { s: 84, w: 600, a: 'center', c: C.lo, al: seg(t, c.lead, c.gdp, .2, .25) }); T('+ Astra', 1560, 780, { s: 64, w: 600, a: 'center', c: C.up, al: seg(t, c.lead, c.gdp, .5, .55) }); g.restore(); }
    const d = A(t, c.gdp, .3); if (d > 0) { g.save(); g.globalAlpha = d; [['Opus 5.5', 4.8, '#8fa3b5', .3], ['Astra 6.3', 29.4, C.up, .42], ['Opus 5.6', 61.0, C.lo, .55]].forEach((r, i) => { const k = ease(seg(t, c.gdp, c.end, r[3], r[3] + .12)), x = 260 + i * 500, h = r[1] * 9.6 * k; box(x, 860 - h, 400, h, { f: r[2], r: 6 }); T((r[1] * k).toFixed(0) + '%', x + 200, 830 - h, { s: 120, w: 600, a: 'center', c: r[2], al: clamp(k * 9) }); T(r[0], x + 200, 920, { s: 54, w: 600, a: 'center' }); }); T('GDPx chip design, SemiAnalysis, Dec. 2026', 1840, 965, { s: 30, c: C.mute, a: 'right' }); g.restore(); }
  },

  ai(t, c) {
    const o = 1 - A(t, c.human - .3, .3), D = window.DAILY; if (o > 0) { g.save(); g.globalAlpha = o; const k = seg(t, 0, c.human, .05, .5) * 34, w = 52, h = 5.6; D.forEach((d, i) => { const q = ease(clamp(k - i)), b = d[2] * h * q, a = d[1] * h * q; box(102 + i * w, 900 - b, w - 8, b, { f: C.up, r: 0 }); box(102 + i * w, 900 - b - a, w - 8, a, { f: C.lo, r: 0 }); }); line([[96, 902], [1824, 902]], C.mute, 4); T('Nov. 21', 100, 950, { s: 36, c: C.mute }); T('Dec. 23', 1820, 950, { s: 36, c: C.mute, a: 'right' }); T(Math.round(810 * ease(k / 34)), 1120, 330, { s: 240, w: 600, a: 'right' }); T('agent hours', 1120, 400, { s: 50, c: C.mute, a: 'right' }); const m = seg(t, 0, c.human, .5, .56); T('Claude 60%', 1240, 230, { s: 64, w: 600, c: C.lo, al: m }); T('Codex 40%', 1240, 320, { s: 64, w: 600, c: C.up, al: m }); g.restore(); }
    const u = A(t, c.human, .3); if (u <= 0) return; g.save(); g.globalAlpha = u; const o1 = ease(seg(t, c.try, c.again, .72, .85)), o2 = ease(seg(t, c.again, c.end, .5, .62)), Y = 850; box(0, Y, 1920, 90, { f: '#1b242d', r: 0 }); for (let i = 0; i < 16; i++) box(((i * 130 - t * 60) % 2080 + 2080) % 2080 - 100, Y + 41, 70, 8, { f: '#5b6a78', r: 0 });
    const hm = A(t, lerp(c.human, c.try, .1)) * (1 - A(t, c.try - .3, .3)); T('We set the goals.', 960, 380, { s: 130, w: 600, a: 'center', al: hm }); T('And twice, we said no.', 960, 560, { s: 130, w: 600, a: 'center', c: C.ok, al: hm * A(t, lerp(c.human, c.try, .5)) });
    const car = 120 + 420 * ease(seg(t, c.human, c.try, 0, .8)) + 860 * ease(seg(t, c.try, c.again, .84, 1)) + 420 * ease(seg(t, c.again, c.end, .6, .8)); box(car - 70, Y - 22, 130, 62, { f: C.lo, r: 12 }); T('AI', car - 5, Y + 24, { s: 48, w: 600, a: 'center', c: C.bg });
    [[640, o1], [1500, o2]].forEach(([x, k], i) => { g.save(); g.translate(x, Y - 30); box(-16, -10, 32, 130, { f: '#8c9aa8', r: 4 }); g.rotate(-k * 1.35 ); for (let q = 0; q < 6; q++) box(-10 + q * 40, -14, 40, 28, { f: q % 2 ? '#fff' : k > .5 ? C.ok : C.bad, r: 0 }); g.restore(); });
    [[c.try, c.again, 100, '26 hours are', 'not enough.', 'Try it.', o1], [c.again, c.end, 1000, 'That’s it', 'for today.', 'Keep going.', o2]].forEach(r => { const a = A(t, r[0], .3), b = seg(t, r[0], r[1], r[0] === c.try ? .55 : .3, r[0] === c.try ? .6 : .36); T('AI', r[2], 250, { s: 48, w: 600, c: C.lo, al: a }); T('“' + r[3], r[2] + 90, 250, { s: 84, w: 600, al: a * (1 - .55 * b) }); T(r[4] + '”', r[2] + 124, 345, { s: 84, w: 600, al: a * (1 - .55 * b) }); T('We', r[2], 560, { s: 48, w: 600, c: C.ok, al: b }); T('“' + r[5] + '”', r[2] + 90, 560, { s: 120, w: 600, c: C.ok, al: b }); }); g.restore();
  },

  end(t, c) {
    const z = 8.5, [k, f] = loop(t, 32, .3), w = HIST[1][k].w - ease((f - .55) / .45); carve(1, k, f, 960 - w * z / 2, -4, z); box(0, 0, 1920, 1080, { f: C.bg, r: 0, al: .66 });
    [['Prove it didn’t change. Don’t recompute it.', c.a], ['Every image passed. It was still wrong.', c.b], ['When the AI stops, ask again.', c.c]].forEach((r, i) => T(r[0], 960, 230 + i * 155, { s: 88, w: 600, a: 'center', al: A(t, r[1], .4), f: 1760 })); const al = A(t, c.bye, .5); T('The chip we handed in', 960, 672, { s: 42, a: 'center', c: C.mute, al });
    [['−19%', 'area × time, against version 6'], ['−37%', 'cycles, 149 photos'], ['301 of 301', 'special images correct']].forEach((r, i) => { const X = 370 + i * 590; T(r[0], X, 782, { s: 100, w: 600, a: 'center', c: C.ok, al }); T(r[1], X, 838, { s: 38, a: 'center', al }); }); T('Team 055: Ssu-Wei Huang, Wei-Lin Chen', 960, 936, { s: 46, a: 'center', al });
  },
};
const CHIP = new Image(); CHIP.src = window.CHIP_SRC || 'chip.png';

function drawTalk(ctx, SC, i, t, caps, spoken = true) {
  g = ctx; voice = spoken; const s = SC[i]; g.globalAlpha = 1; g.fillStyle = C.bg; g.fillRect(0, 0, 1920, 1080); if (i && i < SC.length - 1) T(s.title, 96, 96, { s: 50, w: 600 });
  g.save(); S[s.id](t, { ...s.cues, end: s.dur }); g.restore();
  const last = i === SC.length - 1, dark = Math.max(i ? 1 - A(t, 0, .22) : 0, last ? 0 : A(t, s.dur - .22, .22)); if (dark > 0) { g.globalAlpha = dark; g.fillStyle = C.bg; g.fillRect(0, 0, 1920, 1080); g.globalAlpha = 1; }
  const cap = caps && s.caps.filter(q => t >= q[0] - .1 && t < q[1] + .45).pop(); if (cap) { g.font = '400 36px Fira'; const w = g.measureText(cap[2]).width; box(960 - w / 2 - 24, 984, w + 48, 60, { f: '#000000c0', r: 6 }); T(cap[2], 960, 1026, { s: 36, a: 'center' }); }
}
