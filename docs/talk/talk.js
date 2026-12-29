// The scenes. drawTalk(g, scenes, i, t, captions) draws scene i at t seconds; nothing is stored between frames.
// Cue times (c.name) come from timing.js, which say.py makes from narration.txt.
'use strict';
const C = { bg: '#10151b', panel: '#1b242d', line: '#3a4652', fg: '#e8edf2', mute: '#a5b1bd', up: '#5fb0ee', lo: '#ff9a56', ok: '#74d492', bad: '#ff6f6f' };
const LATE = '#ffd45e';                                                         // the boxes from after the deadline
const clamp = (x, a = 0, b = 1) => Math.max(a, Math.min(b, x)), lerp = (a, b, k) => a + (b - a) * k, ease = x => (x = clamp(x), x * x * x * (10 + x * (6 * x - 15)));
const A = (t, t0, d = .35) => ease((t - t0) / d);                       // 0 -> 1 from t0 on
const pix = window.IMG.map(s => Uint8Array.from(atob(s), x => x.charCodeAt(0))), HIST = pix.map(p => carveAll(p, 32));
let voice, g;                                                                  // the canvas context of this frame

function T(s, x, y, o = {}) {
  const { s: z = 34, w = 400, c = C.fg, a = 'left', al = 1, f = 0 } = o; if (al <= 0) return 0;
  g.save(); g.globalAlpha *= al; g.font = `${w} ${z}px Fira, sans-serif`; g.textAlign = a; g.textBaseline = 'alphabetic'; g.fontVariantNumeric = 'tabular-nums';
  if (f && g.measureText(s).width > f) g.font = `${w} ${z * f / g.measureText(s).width}px Fira, sans-serif`;
  g.fillStyle = c; g.fillText(s, x, y); const m = g.measureText(s).width; g.restore(); return m;
}
// The grid: 12 columns of 122 px, 24 px between them, 96 px at both sides. Pictures stand on columns 1 to 8, words and numbers start at column 9.
// Four sizes of text: title 50, label 40, statement 72, number 200. Blue: upper half F. Orange: lower half G. Green: right or better.
// Red: wrong or too slow. White: look here. Grey: everything to compare with. Only in the scenes about the models, orange is Claude and blue is Codex.
const col = i => 96 + (i - 1) * 146, C9 = col(9), R = 1824;
const big = (s, x, y, o) => T(s, x - 200 * .045, y, { s: 200, w: 600, ...o }), say = (s, x, y, o) => T(s, x - (o && o.a ? 0 : 3), y, { s: 72, w: 600, ...o }), lab = (s, x, y, o) => T(s, x, y, { s: 40, c: C.mute, ...o });
const tag = al => say('experiment, not submitted', R, 96, { s: 50, a: 'right', c: C.bad, al });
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
const EDGES = pic('edges', HIST[0][0].w, H, (i, j) => { const [l, r] = nb(HIST[0][0].img[i], j); return ramp(Math.abs(l - r) / 90); });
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
const Z = 1144 / 188, PX = 96, PY = 150, PW = 188 * Z, PH = H * Z;                    // the usual place of the big image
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
const RK = 24, RIV = rivers(HIST[0][RK].img, HIST[0][RK].G), RZ = 1728 / HIST[0][RK].w, RY = 12.6, RX = j => 96 + (j + .5) * RZ, RR = i => 142 + (i - MID) * RY;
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
const RACE = [['old', 'version 6', C.mute, 37895], ['new', 'our chip', C.fg, 23124]].map(([id, name, col, out]) => ({ id, name, col, out, ...reads(REAL.race[id]), seams: REAL.race[id + 'Seams'], end: REAL.race[id + 'End'] }));
function chipRun(q, now, x, y, z) {                                        // one chip at cycle `now` on IMG00: every image read of the last cycles shines
  const k = before_(q.seams, now), w = 188 * z, h = H * z, fin = now >= q.end, load = clamp(now / 6016), o = clamp((now - q.out) / (q.end - q.out));
  box(x, y, w, h, { f: '#0a0e13', r: 0 }); put(image(0, k), x, y, z, { al: .42, r1: Math.ceil(load * H) }); if (o > 0) put(image(0, k), x, y, z, { r1: Math.ceil(o * H) });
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
    const z = 7.5, [k, f] = loop(t - .5, 32, .36), w = HIST[0][k].w - ease((f - .55) / .45); g.save(); g.beginPath(); g.rect(col(7), 0, 1920, 960); g.clip(); carve(0, k, f, 1920 - w * z, 0, z); g.restore();
    const b = A(t, c.base, .9), y = lerp(330, 210, b), s = lerp(128, 72, b), n = 1 - A(t, c.base, .4); T('Seam Carving', 96, y, { s, w: 600 }); T('Engine', 96, y + s * 1.1, { s, w: 600 });
    ['Ssu-Wei Huang', 'Wei-Lin Chen', 'Team 055', voice ? 'AI voice' : ''].forEach((r, i) => T(r, 96, 590 + i * 58, { s: 40, c: i < 2 ? C.fg : C.mute, al: n }));
    if (b > 0) { const m = ease(seg(t, c.base, c.end, .3, .75)); T(lerp(3.857, 3.112, m).toFixed(2), 96, 640, { s: 300, w: 600, c: mix('#e8edf2', C.ok, m), al: A(t, c.base + .5, .4) }); lab('area × time', 96, 710, { al: A(t, c.base + .5, .4) }); say('29 hours', 96, 880, { al: A(t, lerp(c.base, c.end, .55)) }); }
  },

  problem(t, c) {                                                          // all live on IMG00: the photo, the edge cost |left - right|, the first seam, then all 32
    const e = A(t, c.cost, .8) * (1 - A(t, c.repeat - .5, .5)), s = ease(seg(t, c.seam, c.repeat, .06, .5)), u = seg(t, c.repeat, c.score, .02, .96) * 32, k = Math.min(32, u | 0), f = k > 31 ? 0 : u % 1, x = t < c.repeat;
    if (x) { put(image(0, 0), PX, PY, Z, { al: A(t, 0, .4) }); put(EDGES, PX, PY, Z, { al: e }); line(seamPts(HIST[0][0].s, PX, PY, Z), C.lo, 9, { k: s }); } else carve(0, k, f, PX, PY, Z);
    lab('photo', C9, 200, { al: A(t, .3) }); say(x ? '188 × 128' : `${188 - k} × 128`, C9, 280, { al: A(t, .3) });
    const n = A(t, c.repeat, .4); lab(e > .5 && s <= 0 ? 'bright = edge = expensive' : 'orange = the cheapest path', C9, 400, { c: s > 0 ? C.lo : C.fg, al: A(t, c.cost + .3) * (1 - n) * (s > 0 ? clamp(s * 8) : 1 - A(t, c.seam - .3, .3)) });
    if (n > 0) { big(k, C9, 560, { al: n }); lab(k === 1 ? 'seam removed' : 'seams removed', C9, 630, { al: n }); }
    say('area × time', C9, 820, { c: C.ok, al: A(t, c.score, .5) }); lab('the score: lower is better', C9, 890, { al: A(t, c.score + .3, .5) });
  },

  waste(t, c) {
    const v = 1 - A(t, c.diff - .3, .4), d = A(t, c.diff, .4), go = A(t, c.goal, .8);
    if (v > 0) { g.save(); g.globalAlpha = v; const k = Math.min(31, seg(t, 0, c.diff, 0, .92) * 32 | 0), r = (t / .5 % 1) * (H + 10); put(image(0, k), PX, PY, Z, { al: .55 }); put(costs(0, k), PX, PY, Z, { r1: Math.min(H, r) | 0 }); if (r < H) box(PX, PY + r * Z - 4, HIST[0][k].w * Z, 8, { f: '#fff', r: 0 }); big(k + 1, C9, 330); lab('DP sweeps', C9, 400); g.restore(); }
    if (d <= 0) return; const z = Z, x = PX, y = PY, uu = clamp((t - c.diff) / Math.max(1, c.goal - c.diff)) * 30.9, k = 1 + (uu | 0), f = uu % 1; g.save(); g.globalAlpha = d;
    box(x, y, HIST[0][k].w * z, H * z, { f: '#0a0e13', r: 0 }); if (go > 0) put(pic('ice' + k, HIST[0][k].w, H, (i, j) => HIST[0][k].chg[i][j] ? [0, 0, 0, 0] : [44, 76, 100, 255]), x, y, z, { al: go });
    if (k > 1) glow(changed(0, k - 1), x, y, z, .35 * (1 - f) * (1 - go)); glow(changed(0, k), x, y, z); line(seamPts(HIST[0][k - 1].s, x, y, z), '#fff', 4, { al: 1 - go, k: ease(f * 3) });
    for (let i = 0; i < 9; i++) { const on = i === 4, a = A(t, c.bars + .1 + i * .08, .5); box(C9 + (i % 3) * 192, PY + (i / 3 | 0) * 192, 176, 176, { f: on ? C.up : mix('#1b242d', '#2c4c64', go), r: 0, al: a }); }
    say('1 in 9 changes', C9, 830, { c: C.up, al: A(t, c.bars + 1, .5) }); say('8 in 9: still right?', C9, 920, { al: go, f: 560 }); g.restore();
  },

  meet(t, c) {
    const o1 = 1 - A(t, c.sum - .3, .4), cx = PX + PW / 2, ym = PY + PH / 2;
    if (o1 > 0) {
      g.save(); g.globalAlpha = o1; put(image(0, 0), PX, PY, Z, { al: .3 }); g.save(); g.beginPath(); g.rect(PX, PY, PW, PH); g.clip();
      const tri = (y0, dir, n, col, al) => { if (n <= 0 || al <= 0) return; g.save(); g.globalAlpha *= al; g.fillStyle = col; g.beginPath(); g.moveTo(cx, y0); g.lineTo(cx - n * Z, y0 + dir * n * Z); g.lineTo(cx + n * Z, y0 + dir * n * Z); g.fill(); g.restore(); };
      const a = seg(t, c.cone, c.two, .22, .85) * 128, s = A(t, c.two + .2, .8), b = seg(t, c.two, c.sum, .3, .72) * 64; tri(PY, 1, a, C.bad, .75 * (1 - .8 * s)); if (s > 0) { tri(PY, 1, b, C.up, .85 * s); tri(PY + PH, -1, b, C.lo, .85 * s); } g.restore();
      box(cx - 14, PY - 14, 28, 28, { f: '#fff', r: 14 }); box(cx - 14, PY + PH - 14, 28, 28, { f: '#fff', r: 14, al: s }); line([[PX, ym], [R, ym]], '#fff', 4, { k: s, dash: [18, 12] });
      big(Math.round(a), C9, 330, { al: (1 - s) * seg(a, 1, 6) }); lab('rows to spread', C9, 400, { al: (1 - s) * seg(a, 1, 6) }); big('F', C9, 330, { c: C.up, al: s }); lab('rows 1 to 64, from the top', C9, 400, { al: s }); big('G', C9, 800, { c: C.lo, al: s }); lab('rows 65 to 128, from the bottom', C9, 870, { al: s, f: 560 }); g.restore();
    }
    const o2 = A(t, c.sum, .4) * (1 - A(t, c.pipe - .3, .4));
    if (o2 > 0) {
      g.save(); g.globalAlpha = o2; const n = 0, k = 20, h = HIST[n][k], w = h.w, X = (j, r) => 878 + (j - w / 2) * (6.4 + r * .023), Y = r => 212 + r * 5.5 + (r >= MID ? 26 : 0), p = ease(seg(t, c.sum - .3, c.pipe, 0, .42)) * MID, hh = 88;
      const gl = seg(t, c.sum, c.pipe, .45, .5), m = seg(t, c.sum, c.pipe, .5, .85), hf = heights(n, k), hg = heights(n, k, 1), pt = r => [X(h.s[r], r), Y(r) - (r < MID ? hf : hg)[r][h.s[r]] * hh];
      terrain(n, k, 0, p, X, Y, hh, r => mix('#1f4766', '#7cc4f7', r / 63)); const up = [], dn = []; for (let r = MID - 1; r >= 0; r--) up.push(pt(r)); for (let r = MID; r < H; r++) dn.push(pt(r)); line(up, '#fff', 8, { k: m });
      terrain(n, k, 1, p, X, Y, hh, r => mix('#ffb27d', '#8a4a22', (r - 64) / 63)); line(dn, '#fff', 8, { k: m }); const y0 = Y(MID) - 6, e = pt(MID); line([[96, y0], [R, y0]], '#fff', 4, { al: gl, dash: [18, 12] }); box(e[0] - 18, e[1] - 18, 36, 36, { f: '#fff', r: 18, al: gl }); big('F', col(12), 330, { c: C.up }); big('G', col(12), 800, { c: C.lo }); lab('lowest sum', e[0] + 34, y0 - 16, { c: C.fg, w: 600, al: gl }); g.restore();
    }
    const o3 = A(t, c.pipe, .4);
    if (o3 > 0) {
      g.save(); g.globalAlpha = o3; const x = col(2), u = (R - x + 8) / 24, y = 270, h = 200, e = c.end, f = seg(t, c.pipe, e, .08, .4) * 4, q = seg(t, c.pipe, e, .55, .9) * 4; big('F', 96, y + 172, { c: C.up }); big('G', 96, y + 402, { c: C.lo, al: A(t, lerp(c.pipe, e, .5), .6) });
      for (let r = 0; r < 4; r++) { const a = clamp(f - r), b = ease(clamp(q - r)), xx = x + r * 6 * u; if (a > 0) for (let i = 0; i < 3; i++) box(xx + i * u, y, u - 8, h, { f: C.up, r: 0, al: clamp(a * 4 - i) }); const gap = clamp(a * 2 - 1); for (let i = 3; i < 6; i++) box(xx + i * u + 2, y + 2, u - 12, h - 4, { s: C.bad, lw: 4, r: 0, al: gap * (1 - b) }); if (b > 0) for (let i = 3; i < 6; i++) box(xx + i * u, y + 230 * b, u - 8, h, { f: C.lo, r: 0, al: b }); }
      line([[x, 740], [R - 14, 740]], C.mute, 4, { head: 16 }); lab('time', R, 796, { a: 'right' }); const w6 = seg(t, c.pipe, e, .2, .35); line([[x, y - 34], [x + 6 * u - 20, y - 34]], '#fff', 4, { k: w6, head: 14 }); lab('6 cycles', x, y - 60, { c: C.fg, w: 600, al: w6 });
      const l = A(t, lerp(c.pipe, e, .85), .6); for (let i = 0; i < 24; i++) box(x + i * u, 850, u - 8, 60, { f: (Math.floor(t * 5) % 2) ? C.up : C.lo, r: 0, al: l }); lab('24 lanes', x, 828, { c: C.fg, w: 600, al: l }); g.restore();
    }
  },

  tie(t, c) {
    const o1 = 1 - A(t, c.geom - .3, .4);
    if (o1 > 0) {
      g.save(); g.globalAlpha = o1; const P = (d, amp) => Array.from({ length: 61 }, (_, i) => { const u = i / 60; return [PX + PW / 2 + d * amp * Math.sin(Math.PI * u) + 40 * Math.sin(u * 7), 190 + u * 700]; }), k = ease(seg(t, 0, c.geom, .02, .3)), q = A(t, c.geom * .35, .6), e = P(1, 0);
      line(P(-1, 360), C.fg, 14, { k }); line(P(1, 360), C.fg, 14, { k }); e.filter((_, i) => i % 60 === 0).forEach((p, i) => box(p[0] - 24, p[1] - 24, 48, 48, { f: '#fff', r: 24, al: i ? q : 1 })); T('=', e[30][0], 610, { s: 200, w: 600, a: 'center', al: q });
      const fog = A(t, c.geom * .5, 1); g.save(); g.globalAlpha *= fog; const gr = g.createLinearGradient(0, 130, 0, 540); gr.addColorStop(0, C.bg); gr.addColorStop(.75, C.bg + 'f0'); gr.addColorStop(1, C.bg + '00'); g.fillStyle = gr; g.fillRect(96, 130, PW, 410); g.restore();
      big('?', C9, 330, { c: C.bad, al: fog }); lab('the golden rule starts here', C9, 400, { al: fog, f: 560 }); big('G', C9, 800, { c: C.lo, al: fog }); lab('starts here', C9, 870, { al: fog }); line([[col(8) + 60, 880], [col(8) + 60, 560]], C.lo, 10, { k: fog, head: 26 }); g.restore();
    }
    const o2 = A(t, c.geom, .4); if (o2 <= 0) return; const dim = 1 - .86 * A(t, c.key - .1, .6), show = seg(t, c.geom, c.key, 0, .75), yy = 130 + show * 830; g.save(); g.globalAlpha = o2;
    g.save(); g.globalAlpha *= dim; g.beginPath(); g.rect(0, 120, 1920, yy - 120); g.clip(); g.drawImage(RIVER, 0, 0); g.restore(); if (show < 1) box(96, yy - 2, 1728, 4, { f: '#fff', r: 0, al: .7 });
    const M = RIV.merge, cand = M.map((m, j) => [m, j]).filter(q => q[0] > 88 && q[0] < 104 && q[1] > 50 && q[1] < 130), pr = (cand.sort((a, b) => b[0] - a[0])[0] || [M[80], 80])[1], kk = A(t, c.key, .4) * (1 - A(t, c.cmp - .3, .4));
    if (kk > 0) { g.save(); g.globalAlpha *= kk; const m = M[pr], p = RIV.path(pr)[m - MID], e = ease(seg(t, c.key, c.cmp, .02, .4)), on = seg(t, c.key, c.cmp, .42, .48), wl = RIV.left[pr]; box(90, 130, PW - 330, 830, { f: C.bg, r: 0, al: .75 }); river(pr, '#cfd8dc', 12, e, m); river(pr + 1, '#cfd8dc', 12, e, m); river(pr, C.lo, 14, seg(t, c.key, c.cmp, .66, .8)); if (!wl) { river(pr, C.bg, 16, on > 0 ? seg(t, c.key, c.cmp, .66, .8) : 0, m); river(pr, '#7c8a97', 12, seg(t, c.key, c.cmp, .66, .8), m); river(pr + 1, C.lo, 14, seg(t, c.key, c.cmp, .66, .8), m); }
      const r = 22; box(RX(p) - r, RR(m) - r, 2 * r, 2 * r, { f: '#fff', r, al: on }); const fl = ease(seg(t, c.key, c.cmp, .48, .6)), a2 = seg(t, c.key, c.cmp, .7, .78); line([[RX(p) - 30, RR(m)], [96, RR(m)]], '#fff', 4, { k: fl, dash: [18, 12] }); say('join in row ' + m, 96, RR(m) - 28, { al: fl }); say(wl ? 'left wins' : 'right wins', 96, RR(m) - 118, { c: C.lo, al: a2 }); big('7 bits', 96, RR(m) - 230, { c: C.ok, al: seg(t, c.key, c.cmp, .84, .9) }); g.restore(); }
    const q = A(t, c.cmp, .4);
    if (q > 0) {
      const w = M.length, fin = (a, b) => { const m = Math.max(...M.slice(a, b)); return m < 122 && m > 100 ? m : 0; }; let best = [0, 60, 80]; for (let a = 8; a < w - 20; a++) for (let b = a + 18; b < Math.min(w, a + 60); b++) if (fin(a, b) && b - a > best[0]) best = [b - a, a, b]; const [, a, b] = best, m = Math.max(...M.slice(a, b)), jm = M.lastIndexOf(m, b - 1), p = RIV.path(a)[m - MID], wl = RIV.left[jm]; g.save(); g.globalAlpha *= q;
      const s1 = seg(t, c.cmp, c.end, .1, .16), up = seg(t, c.cmp, c.end, .22, .5), hit = seg(t, c.cmp, c.end, .55, .6), run = ease(seg(t, c.cmp, c.end, .58, .78)), wn = A(t, lerp(c.cmp, c.end, .84), .6);
      for (let j = a; j < b; j++) { const u = clamp(up * (b - a + 6) - (j - a)), bg = j === jm; box(RX(j) + RZ / 2 - 3, RR(MID), 6, (M[j] - MID) * RY * ease(u), { f: bg && hit > 0 ? C.ok : '#dfe7ee', r: 0, al: bg ? 1 : .6 - .4 * hit }); }
      const c0 = '#cfd8dc', win = mix(c0, C.lo, wn), lose = mix(c0, '#5b6a78', wn); river(a, wl ? win : lose, 14, run, m); river(b, wl ? lose : win, 14, run, m); [[a, wl], [b, !wl]].forEach(([j, x]) => box(RX(j) - 18, RR(MID) - 18, 36, 36, { f: x ? win : lose, r: 18, al: s1 })); line([[RX(a) - 60, RR(m)], [C9 - 40, RR(m)]], C.ok, 4, { k: hit, dash: [18, 12] }); box(RX(p) - 24, RR(m) - 24, 48, 48, { f: C.ok, r: 24, al: seg(run, .9, 1) });
      box(C9 - 24, 130, 700, 830, { f: C.bg, r: 0, al: hit }); lab('last join', C9, RR(m) - 118, { al: hit }); say('row ' + m, C9, RR(m) - 28, { c: C.ok, al: hit }); say(wl ? 'left wins' : 'right wins', C9, RR(m) - 200, { c: C.lo, al: wn }); g.restore();
    }
    g.restore();
  },

  window(t, c) {
    const second = t >= c.fail - .15, k = second ? REAL.again[0][0] : 24, h = HIST[0][k], W = h.w * Z, E = SLABS[0][k], x = PX, y = PY, al = 1 - A(t, c.pred - .3, .4);
    if (al > 0) {
      g.save(); g.globalAlpha = al; const wm = second ? ease(seg(t, c.fail, c.pred, .62, .7)) : 0, wide = wm > 0, ends = m => [m[0], m[m.length - 1] + 1], [U, L1] = MASK(0, k).map(ends), Lw = wide ? [2, 6] : L1, on = second ? 1 : A(t, c.win, .8), wx = q => x + E[q] * Z, bd = second ? 1 : A(t, c.why, .4); put(image(0, k), x, y, Z, { al: 1 - .86 * on });
      const part = (q, r0, col) => { const a = E[q[0]], w = E[q[1]] - a; g.save(); g.globalAlpha *= on; g.imageSmoothingEnabled = false; g.drawImage(image(0, k), a, r0, w, MID, x + a * Z, y + r0 * Z, w * Z, MID * Z); box(x + a * Z, y + r0 * Z, w * Z, MID * Z, { f: col + '3a', r: 0 }); g.restore(); }; part(U, 0, C.up); g.save(); if (wide) { g.beginPath(); g.rect(lerp(wx(L1[0]), wx(2), wm), y, lerp(wx(L1[1]), wx(6), wm) - lerp(wx(L1[0]), wx(2), wm), PH); g.clip(); } part(Lw, MID, C.lo); g.restore();
      E.forEach((e, i) => line([[x + e * Z, y], [x + e * Z, y + PH]], '#fff', 4, { k: second ? 1 : clamp(seg(t, 0, c.win, .3, .75) * 3 - i * .22), al: lerp(1, .3, on) }));
      line(seamPts(HIST[0][k - 1].s, x, y, Z), '#fff', 7, { al: on }); if (second) glow(changed(0, k, 1), x, y, Z, .8);
      const s24 = seg(t, 0, c.win, .45, .55) * (1 - A(t, c.full - .3, .4)); big('24', C9, 330, { al: s24 }); lab('pixels per slab, one per lane', C9, 400, { al: s24, f: 560 });
      if (!second && t > c.why) {                                            // the room: walls above and below, a door on each side, and the real change of this update, which grows from both ends as the two DPs run
        const n = seg(t, c.why, c.check, .25, .8) * MID * Z, wl = ease(seg(t, c.why, c.check, .1, .3)); g.save(); g.beginPath(); g.rect(x, y, W, n); g.rect(x, y + PH - n, W, n); g.clip(); glow(changed(0, k, 1), x, y, Z, .8); g.restore();
        [[U, y], [Lw, y + PH]].forEach(([q, yy]) => line([[wx(q[0]), yy], [wx(q[1]), yy]], '#fff', 12, { k: wl })); line([[wx(Lw[0]), y + MID * Z], [wx(U[0]), y + MID * Z]], '#fff', 12, { k: wl }); line([[wx(U[1]), y + MID * Z], [wx(Lw[1]), y + MID * Z]], '#fff', 12, { k: wl });
        const dr = wl * (1 - A(t, c.check - .2, .4)); lab('door', wx(Lw[0]) - 24, y + MID * Z * 1.55, { c: C.fg, w: 600, a: 'right', al: dr }); lab('door', wx(Lw[1]) + 24, y + MID * Z * 1.55, { c: C.fg, w: 600, al: dr });
      }
      const fu = 1 - A(t, c.why - .4, .6); if (t > c.full && fu > 0) for (let i = 0; i < 44; i++) { const a = clamp((t - c.full) / Math.max(1, c.why - c.full) * 1.5 * 44 - i), q = i % 4, r = i / 4 | 0; box(C9 + q * 144, 782 - r * 63 - (1 - ease(a)) * 200, 128, 50, { f: '#56636f', r: 0, al: a * fu }); } say('40+ extra SRAMs', C9, 916, { c: C.bad, al: fu * seg(t, c.full, c.why, .4, .5) });
      const F = second ? c.fail + .2 : c.check + .4, dur = second ? (c.pred - c.fail) * (wide ? .16 : .22) : (c.fail - c.check) * .55, st = wide ? lerp(c.fail, c.pred, .7) : F; if (wm === 0 || wm === 1) [[U, 0], [Lw, 1]].forEach(([q, lo]) => q.forEach(e => { if (e > 0 && e < 8) box(wx(e) - 6, y + (lo ? MID * Z : 0), 12, MID * Z, { f: '#fff', r: 0, al: bd * (t > F ? .35 : 1) }); }));
      let okk = 0; if (t > F) {
        const edge = (q, r0, side, st, up) => { if (q === 0 || q === 8 || t < st) return; const cl = side < 0 ? E[q] : E[q] - 1, n = clamp((t - st) / dur) * MID; let hit = -1; for (let i = 0; i < n; i++) { const r = up ? r0 + i : r0 + MID - 1 - i; if ((r < MID ? h.chg[r] : h.chgG[r - MID])[cl]) { hit = i; break; } }
          const m = hit < 0 ? n : hit, a = up ? r0 : r0 + MID - m, yy = y + (up ? r0 + m : r0 + MID - m) * Z; box(x + E[q] * Z - 8, y + a * Z, 16, m * Z, { f: C.ok, r: 0 }); if (hit < 0 && n < MID) box(x + E[q] * Z - 40, yy - 6, 80, 12, { f: '#fff', r: 0 }); if (hit >= 0) { box(x + E[q] * Z - 34, yy - 34, 68, 68, { f: C.bad, r: 34 }); T('≠', x + E[q] * Z, yy + 18, { s: 54, w: 600, a: 'center', c: C.bg }); } return [m, hit, cl]; };
        let info; [-1, 1].forEach((s, i) => { edge(U[i], 0, s, F, 1); const e = wm > 0 && wm < 1 ? null : edge(Lw[i], MID, s, st, 0); if (s > 0) info = e; }); okk = second ? A(t, lerp(c.fail, c.pred, .86), .6) : A(t, F + dur + .1, .6);
        if (info) {                                                          // the real numbers at the right door of the lower half: stored cost and new cost, row by row
          const [m, hit, cl] = info, p = HIST[0][k - 1], old = i => p.G[H - 1 - i][cl + (cl >= p.s[H - 1 - i] ? 1 : 0)], nw = i => h.G[H - 1 - i][cl], lastRow = hit >= 0 ? hit : Math.min(MID - 1, Math.floor(m)), a = A(t, st, .4) * (second && !wide ? 1 - A(t, lerp(c.fail, c.pred, .62) - .35, .35) : 1), X2 = col(11);
          big(hit >= 0 ? hit : Math.floor(m), C9, 330, { al: a, c: hit >= 0 ? C.bad : okk > 0 ? mix('#e8edf2', C.ok, okk) : C.fg }); lab('rows equal at the right door', C9, 400, { al: a, f: 560 }); lab('stored', C9 + 200, 500, { a: 'right', al: a }); lab('new', X2 + 200, 500, { a: 'right', al: a });
          for (let q = 0; q < 6; q++) { const i = lastRow - 5 + q; if (i < 0) continue; const eq = old(i) === nw(i), yy = 572 + q * 64; T(num(old(i)), C9 + 200, yy, { s: 40, a: 'right', c: eq ? C.mute : C.fg, al: a }); T(eq ? '=' : '≠', C9 + 254, yy, { s: 40, w: 600, a: 'center', c: eq ? C.ok : C.bad, al: a }); T(num(nw(i)), X2 + 200, yy, { s: 40, a: 'right', c: eq ? C.mute : C.bad, w: eq ? 400 : 600, al: a }); } }
      }
      if (okk > 0) { box(x, y, E[2] * Z, PH, { f: C.ok + '3a', r: 0, al: okk }); box(wx(6), y, W - E[6] * Z, PH, { f: C.ok + '3a', r: 0, al: okk }); check(x + E[1] * Z, y + PH / 2, 60, C.ok, okk, okk); check((wx(6) + x + W) / 2, y + PH / 2, 60, C.ok, okk, okk); }
      g.restore();
    }
    const pr = A(t, c.pred, .4);
    if (pr > 0) {
      g.save(); g.globalAlpha = pr; const wr = A(t, c.wrong, .4), n = 25, u = 1736 / 25, x0 = 96, yy = 480, s0 = 5, stop = 17, fire = s0 + seg(t, c.pred, c.wrong, .3, .62) * (stop - s0), mv = ease(seg(t, c.pred, c.wrong, .7, .82)), b = lerp(12, 20, mv); g.save(); g.globalAlpha *= 1 - wr;
      for (let i = 0; i < n; i++) { const inn = i <= b + .2 && i >= 1, burn = i > s0 && i <= fire; box(x0 + i * u, yy - 210, u - 8, 350, { f: i === s0 ? '#fff' : burn ? '#a85a2a' : inn ? '#4a3527' : '#1a222a', r: 0 }); }
      for (let i = 0; i < n - 1; i++) if (i !== stop && i !== 1) line([[x0 + i * u + 30, yy + 220], [x0 + (i + 1) * u + 30, yy + 220]], i >= s0 && i < fire ? C.lo : '#5b6a78', i >= s0 && i < fire ? 20 : 10); if (fire > s0 && fire < stop) box(x0 + fire * u, yy + 190, 60, 60, { f: '#ffd9a8', r: 30 });
      const bx = x0 + (b + 1) * u - 4; box(bx - 6, yy - 290, 12, 600, { f: mv > .95 ? C.ok : fire > 12 ? C.bad : '#fff', r: 0 }); lab('border', bx + 24, yy - 250, { c: C.fg, w: 600 }); lab('seam', x0 + s0 * u, yy - 250, { c: C.fg, w: 600 }); lab('paths joined', x0 + s0 * u, yy + 300, { w: 600, c: C.lo, al: seg(t, c.pred, c.wrong, .2, .25) }); g.restore();
      if (wr > 0) { const w = 156, h = 116, X = q => 96 + (q % 11) * 158, Y = (m, q) => PY + (m * 3 + (q / 11 | 0)) * 114, n = seg(t, c.wrong, c.end, .04, .62) * 62; g.save(); g.globalAlpha *= wr; for (let i = 0; i < 62; i++) { const m = i / 31 | 0, q = i % 31, a = clamp(n - i), f = REAL.again[m].includes(q + 1); if (a <= 0) continue; g.globalAlpha = wr * a; g.drawImage(SHEET, (q % 11) * w, (m * 3 + (q / 11 | 0)) * h, w - 8, 101, X(q), Y(m, q), w - 8, 101); if (f) box(X(q) - 5, Y(m, q) - 5, 156, 110, { s: C.bad, lw: 8, r: 0 }); } g.restore(); const z = A(t, lerp(c.wrong, c.end, .74), .6); const w2 = say('2 of 62', 96, 916, { c: C.bad, al: z }); say('repeated', 96 + w2 + 22, 916, { al: z }); } g.restore();
    }
  },

  hole(t, c) {
    const k = 24, h = HIST[0][k], R0 = 70, NR = 36, J0 = 76, NC = 84, u = 1728 / 84, X = 96, Y = 190, hole = 112 - J0, u2 = 72, cell = (v, x, y, w, col, a = 1) => { box(x, y, w, w, { f: `rgb(${v},${v},${v})`, r: 0, al: a }); if (col) box(x, y, w, w, { f: col, r: 0, al: a }); };
    const crop = (st, en, near, al) => {                                    // real pixels around the seam
      if (al <= 0) return; g.save(); g.globalAlpha = al; const a = seg(t, st, en, .12, .24), m = ease(seg(t, st, en, .36, .72)); for (let i = 0; i < NR; i++) { const s = h.s[R0 + i] - J0; for (let j = 0; j < NC + 1; j++) { if (j === s) continue; const mv = j > s && (!near || j < hole), v = h.img[R0 + i][J0 + j] ?? 128, xx = X + (j - (mv ? m : 0)) * u; if (xx > X + NC * u - 1) continue; cell(v, xx, Y + i * u, u - 2, mv && a > 0 ? (near ? C.ok : C.bad) + (m > 0 && m < 1 ? 'b0' : '70') : null); } if (s >= 0 && s < NC) box(X + s * u, Y + i * u, u - 2, u - 2, { f: '#fff', r: 0, al: 1 - m }); if (near) box(X + (hole - 1) * u + 2, Y + i * u + 2, u - 6, u - 6, { s: C.ok, lw: 3, r: 0, al: seg(m, 0, 1, .7, 1) }); }
      const w = A(t, st + .3, .4); if (near) { for (const e of [hole, hole - 24]) line([[X + e * u - 1, Y - 8], [X + e * u - 1, Y + NR * u + 8]], '#fff', 6, { al: w }); lab('one slab', X + (hole - 24) * u, Y - 20, { c: C.fg, w: 600, al: w }); } g.restore(); };
    crop(0, c.ours, false, 1 - A(t, c.ours - .3, .4)); crop(c.ours, c.read, true, A(t, c.ours, .4) * (1 - A(t, c.read - .3, .4)));
    const rd = A(t, c.read, .4) * (1 - A(t, c.mirror - .3, .4));
    if (rd > 0) {
      g.save(); g.globalAlpha = rd; for (let i = 0; i < 24; i++) { box(96 + i * u2, 190, 60, 90, { f: '#3a4652', r: 0 }); box(96 + i * u2, 840, 60, 80, { f: C.lo, r: 0, al: .5 }); } lab('SRAM', 96, 170, { c: C.fg, w: 600 }); lab('DP', 96, 822, { c: C.fg, w: 600 });
      const fly = ease((t - c.read + .1) / 1.2);                               // the first row comes out of the picture and spreads over the 24 lanes
      for (let q = Math.max(0, Math.floor((t - c.read) * 1.6) - 3), e = q + 5; q < e; q++) { const p = (t - c.read) * .55 - q * .34 + .1; if (p < 0 || p > 1) continue; const r = R0 + ((q + 4) * 3) % 50, s = clamp(h.s[r] - 88, 4, 19) | 0, m = ease((p - .25) / .4), fy = q ? 1 : fly, y = lerp(Y + (r - R0) * u, lerp(300, 712, p), fy), w = lerp(u - 2, 52, fy), at = x => lerp(X + (hole - 24 + (x - 100) / u2) * u, x, fy); for (let j = 0; j < 25; j++) { if (j === s) { cell(255, at(96 + j * u2 + 4), y, w, null, 1 - ease(p / .3)); continue; } const xx = 96 + (j - (j > s ? m : 0)) * u2 + 4; if (j === 24 && m < .5) continue; cell(h.img[r][88 + j] ?? 128, at(xx), y, w, j > s ? C.ok + '60' : null); } } g.restore();
    }
    const mi = A(t, c.mirror, .4);
    if (mi > 0) {
      g.save(); g.globalAlpha = mi; const e = c.end, fl = ease(seg(t, c.mirror, e, .5, .68)), bank = i => 96 + i * u2, hit = seg(t, c.mirror, e, .22, .3) * (1 - fl), go = ease(seg(t, c.mirror, e, .05, .25)), low = lerp(6, 17, fl); for (let i = 0; i < 24; i++) box(bank(i), 490, 60, 110, { f: i === 6 ? (hit > 0 ? mix(C.up, C.bad, hit) : C.up) : i === 17 && fl > .97 ? C.lo : '#2c3a47', r: 0 });
      const row = (y, col, m) => { for (let i = 0; i < 24; i++) box(bank(lerp(i, 23 - i, m)), y, 60, 60, { f: mix('#1b242d', col, .25 + .7 * i / 23), r: 0 }); }; row(190, C.up, 0); row(850, C.lo, fl);
      line([[bank(6) + 30, 266], [bank(6) + 30, 470]], C.up, 12, { k: go, head: 28 }); line([[bank(low) + 30, 834], [bank(low) + 30, 620]], C.lo, 12, { k: go, head: 28 }); if (hit > 0) cross(bank(6) + 30, 545, 34, '#fff', hit); lab('upper half', 96, 170, { w: 600, c: C.up }); lab('SRAMs', 96, 470, { c: C.fg, w: 600 }); lab('lower half', 96, 832, { w: 600, c: C.lo }); lab('flipped', 96 + 220, 832, { al: fl }); const ok = seg(t, c.mirror, e, .7, .76); check(bank(6) + 30, 545, 24, C.bg, ok, 1); check(bank(17) + 30, 545, 24, C.bg, ok, 1); g.restore();
    }
  },

  mem(t, c) {
    const p1 = seg(t, 0, c.ptr, .05, .45), q = A(t, c.ptr, .6), b = A(t, c.bor, .6), u = PW / DIE[0], X0 = 96, Y0 = 150, Q = REAL.sram, pos = i => [X0 + Q[i][1] * u, Y0 + (DIE[1] - Q[i][2] - SR[1]) * u], sw = SR[0] * u, sh = SR[1] * u, cn = { IMG: 0, PTR: 0, WAL: 0 }, IMGS = Q.map((r, i) => i).filter(i => Q[i][0] === 'IMG');
    box(X0, Y0, DIE[0] * u, DIE[1] * u, { f: '#0a0e13', r: 0 }); g.save(); g.globalAlpha *= .55 * A(t, .3, .8); g.imageSmoothingEnabled = true; g.drawImage(LOGIC, X0, Y0, DIE[0] * u, DIE[1] * u); g.restore();
    for (let i = 0; i < 32; i++) { const [x, y] = pos(i), kd = Q[i][0], n = cn[kd]++, lv = kd === 'IMG' ? ease(clamp(p1 * 30 - n)) : kd === 'PTR' ? ease(seg(t, c.ptr, c.bor, 0, .2)) : ease(seg(t, c.bor, c.end, .1, .6)), foc = kd === 'IMG' ? 1 - q : kd === 'PTR' ? q * (1 - b) : b; box(x + 3, y + 3, sw - 6, sh - 6, { f: '#1b242d', r: 0 }); box(x + 3, y + 3 + (sh - 6) * (1 - lv), sw - 6, (sh - 6) * lv, { f: KIND[kd], r: 0, al: lerp(.22, .9, foc) }); }
    [['24', 'SRAMs for the image', KIND.IMG, 1 - q], ['5', 'SRAMs for the directions', KIND.PTR, q * (1 - b)], ['3', 'SRAMs for the borders', KIND.WAL, b]].forEach(r => { big(r[0], C9, 330, { c: r[2], al: r[3] }); lab(r[1], C9, 400, { al: r[3], f: 560 }); });
    const s = (1 - q) * seg(t, 0, c.ptr, .45, .5), lw = 568 / 24; if (s > 0) { for (let i = 0; i < 24; i++) box(C9 + i * lw, 800, lw - 6, 70, { f: C.fg, r: 0, al: s * .4 }); lab('24 lanes, one pixel each', C9, 916, { c: C.fg, w: 600, al: s }); for (let w = 0; w < 4; w++) { const p = ((t * .8 + w / 4) % 1); for (let i = 0; i < 24; i++) { const [x, y] = pos(IMGS[i]), e = ease(p); box(lerp(x + sw / 2, C9 + i * lw + 9, e * e * e) - 8, lerp(y + sh / 2, 834, e) - 8, 16, 16, { f: '#fff', r: 0, al: s * (1 - Math.abs(p - .5)) }); } } }
    const d = q * (1 - b); if (d > 0) { const u = 74, X = C9, Y = 470; g.save(); g.globalAlpha = d; const k = ease(((t - c.ptr) * .5) % 1 * 1.6); for (let r = 0; r < 5; r++) for (let j = 0; j < 5; j++) { const on = j === 2; box(X + j * u, Y + r * u, u - 8, u - 8, { f: on ? mix('#22303a', KIND.PTR, clamp(k * 5 - (4 - r))) : '#22303a', r: 0 }); T((j + r) % 5 + 1, X + j * u + 33, Y + r * u + 47, { s: 40, w: 600, a: 'center', c: on && k * 5 > 4.5 - r ? C.bg : C.mute }); } line([[X + 5 * u + 30, Y + 5 * u - 8], [X + 5 * u + 30, Y + 14]], '#fff', 8, { k, head: 22 }); say('5 rows, 1 read', C9, 916); g.restore(); }
  },

  gain(t, c) {
    const o1 = 1 - A(t, c.chip - .3, .4), V = window.VERSIONS; if (o1 > 0) {
      g.save(); g.globalAlpha = o1; const Q = REAL.race, now = seg(t, .3, c.win + .5) * Q.newEnd, z = 852 / 188; RACE.forEach((q, i) => { const x = col(i ? 7 : 1), k = chipRun(q, now, x, 220, z), fin = now >= q.end; say(q.name, x, 190, { c: i ? C.fg : C.mute }); const cw = say(num(Math.floor(Math.min(now, q.end))), x + 3 * 146, 190, { w: 400, c: fin ? C.ok : C.fg }); lab('cycles', x + 3 * 146 + cw + 14, 190); say(k + (k === 1 ? ' seam' : ' seams'), x, 900); const left = !i && now >= Q.newEnd && now < q.out; say(fin ? 'done' : left ? 32 - k + ' to go' : now < 6016 ? 'image in' : now > q.out ? 'image out' : '', x + 3 * 146, 900, { c: left ? C.bad : fin ? C.ok : C.mute }); }); g.restore(); }
    const o2 = A(t, c.chip, .4); if (o2 <= 0) return; g.save(); g.globalAlpha = o2; const time = v => v[2] * v[3] / 1000, dim = v => [v[4] * 275, time(v) * 5], n = V.length - 1, ch = seg(t, c.chip, c.small, .25, .6), at0 = j => j ? lerp(c.final, c.later, .02 + (j - 1) * .08) : lerp(c.small, c.final, .3), i = 1 + Math.max(0, V.slice(2).findLastIndex((_, j) => t >= at0(j))), f = ease((t - at0(i - 1)) / .4), last = at0(n - 1), v6 = dim(V[0]), v7 = dim(V[1]);
    let W, HH; if (t < c.small) { W = lerp(v6[0], v7[0], ease(clamp(ch * 2 - 1))); HH = lerp(v6[1], v7[1], ease(clamp(ch * 2))); } else { const a = dim(V[i]), b = dim(V[i + 1]); W = lerp(a[0], b[0], f); HH = lerp(a[1], b[1], f); } const at = t < c.small ? lerp(v6[0] * v6[1], v7[0] * v7[1], ease(ch)) / 137500 : W * HH / 137500, X = col(2), Y = 880, g2 = A(t, c.small, .6), fi = A(t, last, .6), nx = A(t, c.later - .2, .5), old = 1 - nx;
    box(X, Y - HH, W, HH, { f: mix('#46525e', '#3f7f58', g2), r: 0, al: 1 - .7 * nx }); box(X, Y - v6[1], ...v6, { s: C.mute, lw: 3, r: 0, al: 1 - .5 * nx }); box(X, Y - v7[1], ...v7, { s: C.fg, lw: 3, r: 0, al: g2 * .7 * (1 - .6 * nx) }); lab('version 6', X + 20, Y - v6[1] + 50); lab('redesign', X + 20, Y - v7[1] - 16, { c: C.fg, al: seg(t, c.chip, c.small, .6, .65) * (1 - .5 * nx) }); line([[X, Y + 24], [1240, Y + 24]], C.mute, 4, { head: 14 }); lab('area', 1240, Y + 76, { a: 'right' }); line([[X - 24, Y], [X - 24, PY]], C.mute, 4, { head: 14 }); lab('time', 96, PY + 30);
    // after the deadline: the submitted box stays, dashed boxes shrink inside it
    const B = [[V[n][4], time(V[n]), V[n][3]], ...window.AFTER.boxes], k = [0, 1, 2].reduce((a, j) => a + ease((t - c.later - .2 - j * .95) / .7), 0), b0 = Math.min(2, Math.floor(k)), bx = [0, 1].map(j => lerp(B[b0][j], B[b0 + 1][j], k - b0)), bw = bx[0] * 275, bh = bx[1] * 5, dn = A(t, c.later + 2.9, .4);
    V.slice(2, i + 1).forEach(v => box(X, Y - dim(v)[1], ...dim(v), { s: C.fg, lw: 2, r: 0, al: .28 * g2 })); window.AFTER.boxes.slice(0, 2).forEach((b, j) => line([[X, Y - b[1] * 5], [X + b[0] * 275, Y - b[1] * 5], [X + b[0] * 275, Y]], LATE, 2, { dash: [14, 10], al: .5 * clamp((k - j - 1) * 4) }));   // the way from version to version
    if (nx > 0) { box(X, Y - HH, W, HH, { s: C.ok, lw: 5, r: 0, al: nx }); const bo = nx * clamp(k * 6); box(X, Y - bh, bw, bh, { f: LATE, r: 0, al: .16 * bo }); line([[X, Y], [X, Y - bh], [X + bw, Y - bh], [X + bw, Y], [X, Y]], LATE, 7, { dash: [26, 16], al: bo }); lab('after the deadline, not submitted', X + 30, Y - 260, { c: LATE, w: 600, al: bo }); lab('submitted: 3.11', X + 30, Y - HH + 50, { c: C.ok, w: 600, al: dn });
      lab('clock: ' + B[Math.min(3, Math.round(k))][2].toFixed(2) + ' ns', C9, 540, { c: C.fg, al: nx }); big('−15%', C9, 780, { c: LATE, al: dn }); lab('against what we handed in', C9, 850, { al: dn, f: 560 }); }
    big((nx > 0 ? bx[0] * bx[1] / 100 : at).toFixed(2), C9, 330); lab('area × time', C9, 400); say('−6%', C9, 540, { al: seg(t, c.chip, c.small, .75, .8) * old }); lab('redesign', C9 + 150, 540, { al: seg(t, c.chip, c.small, .75, .8) * old }); if (t > at0(0) && t < last) { const s = window.STEPS[i], a = clamp((t - at0(i - 1)) / .25); say(s[2], C9, 700, { c: C.ok, al: a }); lab(s[1], C9, 760, { c: C.fg, f: 560, al: a }); } big('−19%', C9, 780, { c: C.ok, al: fi * old }); lab('against version 6', C9, 850, { al: fi * old }); g.restore();
  },

  choose(t, c) {
    const o1 = 1 - A(t, c.photo - .3, .4), lock = A(t, lerp(0, c.ex, .3), .6), a1 = seg(t, 0, c.ex, .5, .72), a2 = seg(t, 0, c.ex, .74, .95), q0 = p => A(t, lerp(c.ex, c.photo, p), .4);
    if (o1 > 0) {
      const out = ease(seg(t, c.ex, c.photo, .86, 1)); g.save(); g.globalAlpha = o1 * (1 - .8 * out); [0, 1].forEach(n => put(image(n, 0), 96, PY + n * 316, 300 / H, { al: 1 - .6 * lock * (1 - A(t, c.ex, .5)) })); const pitch = 568 / 9;
      const dots = (x, n, k, cl) => { for (let i = 0; i < n; i++) box(x + (i % 9) * pitch, PY + (i / 9 | 0) * pitch, pitch - 16, pitch - 16, { f: cl, r: 30, al: clamp(k * n - i) }); }; dots(col(5), 75, a1, '#cfd8dc'); dots(C9, 74, a2, '#8a98a6');
      say('2 scored', 96, 850); say('75 to choose', col(5), 850, { al: a1 }); say('74 to check', C9, 850, { al: a2 }); say('faster', 96, 935, { c: C.ok, al: q0(.3) }); say('slower', col(5), 935, { c: C.bad, al: q0(.66) }); say('slower', C9, 935, { c: C.bad, al: q0(.72) }); lab('not for tuning', 96, 910, { al: lock * (1 - A(t, c.ex, .4)) }); g.restore(); }
    const ph = A(t, c.photo, .4); if (ph > 0) {                               // every photo turns into a bar: how many cycles it saves; the bars are sorted
      g.save(); g.globalAlpha = ph; const a0 = seg(t, c.photo - .3, c.avg, 0, .42) * 26, Y = 890, ys = 14.6, bw = PW / 128, order = REAL.photo.map((v, i) => [v, i]).sort((a, b) => b[0] - a[0]).map(q => q[1]), rank = []; order.forEach((i, r) => rank[i] = r); const mean = 100 * REAL.gain.mean, mk = A(t, c.avg + .3, .8);
      for (let i = 0; i < 128; i++) { const q = i % 16, r = i / 16 | 0, a = clamp(a0 - q - r); if (a <= 0) continue; const m = ease((t - lerp(c.photo, c.avg, .5) - rank[i] * .008) / 1.1), v = REAL.photo[i], x = lerp(96 + q * 108, 96 + rank[i] * bw, m), y = lerp(PY + r * 88, Y - v * ys, m), w = lerp(104, bw - 2, m), h = lerp(84, v * ys, m); g.save(); g.globalAlpha *= a; if (m < 1) g.drawImage(PHOTO, q * 94, r * 64, 94, 64, x, y, w, h); box(x, y, w, h, { f: '#4f9468', r: 0, al: m }); g.restore(); }
      const f = seg(t, lerp(c.photo, c.avg, .5), c.avg, .6, 1); line([[96, Y + 4], [1240, Y + 4]], C.mute, 3, { al: f }); line([[96, Y - mean * ys], [lerp(1240, R, mk), Y - mean * ys]], '#fff', 4, { al: mk, dash: [18, 12] }); big('−' + Math.round(mean) + '%', lerp(700, C9, mk), Y - mean * ys + lerp(0, 220, mk), { c: C.ok, al: mk }); lab('cycles, mean of 149 photos', C9, Y - mean * ys + 290, { al: mk, f: 560 }); lab('against version 6', C9, Y - mean * ys + 344, { al: mk }); lab('128 of the 149 photos: BSDS500, Kodak', 96, Y + 54, { al: f }); lab('cycles saved per photo', 96, 200, { al: f }); g.restore(); }
  },

  verify(t, c) {
    const o = 1 - A(t, c.elev - .3, .4); if (o > 0) {
      g.save(); g.globalAlpha = o; const n = ease(seg(t, 0, c.elev, .3, .55)), m = ease(seg(t, 0, c.elev, .55, .85)), tl = (im, i, cols, w, h, W, H0, al) => { if (al > 0) { g.save(); g.globalAlpha *= al; g.drawImage(im, (i % cols) * w, (i / cols | 0) * h, w, h, 96 + (i % cols) * W, PY + (i / cols | 0) * H0, W - 4, H0 - 4); g.restore(); } };
      for (let i = 0; i < 128; i++) tl(PHOTO, i, 16, 94, 64, 1148 / 16, 98, clamp(seg(t, 0, c.elev, .06, .45) * 140 - (i * 53) % 128) * .85 * (1 - clamp(m * 4))); g.imageSmoothingEnabled = false; for (let i = 0; i < 24; i++) tl(HARD, i, 6, 188, 128, 1148 / 6, 195, clamp(m * 30 - (i * 7) % 24) * .85); g.imageSmoothingEnabled = true;
      big(num(Math.round(1453 * n)), C9, 330, { al: clamp(n * 8), f: 560 }); lab('images', C9, 414, { al: clamp(n * 8) }); big('+' + num(Math.round(20000 * m)), C9, 640, { al: clamp(m * 8), f: 560 }); lab('generated ones, full of ties', C9, 720, { al: clamp(m * 8), f: 560 }); const p = seg(t, 0, c.elev, .9, .95); say('all correct', C9, 860, { c: C.ok, al: p }); g.restore(); }
    const b = A(t, c.elev, .4); if (b <= 0) return; g.save(); g.globalAlpha = b; const Y = 910, s = .24, cut = ease(seg(t, c.eq, c.never, .2, .42)), cy = lerp(Y - 3080 * s, Y - 2047 * s, cut), eq = seg(t, c.eq, c.never, .5, .55), red = seg(t, c.eq, c.never, .8, .86), nv = A(t, c.never, .6), on = A(t, c.eq, .6);
    [[388, 2380, '#7c8a97', 'old cost'], [826, 3010, '#cfd8dc', 'new cost']].forEach(([x, v, f, name], i) => { const k = ease(seg(t, c.elev, c.eq, .1 + i * .08, .3 + i * .08)), top = Math.max(cut > 0 ? cy : 0, Y - v * s * k); if (cut > 0) box(x, Y - v * s, 414, v * s, { s: f, lw: 3, r: 0, al: .5 }); box(x, top, 414, Y - top, { f, r: 0 }); lab(name, x + 24, Y - 28, { c: C.bg, w: 600, al: k }); say(num(v), x + 24, Y - v * s + 80, { c: cut > .5 ? f : C.bg, al: k * (1 - seg(cut, 0, 1, .2, .7)) }); say('2,047', x + 24, Y - 2047 * s + 90, { c: C.bg, al: eq }); });
    box(96, cy - 4, 1144, 8, { f: '#fff', r: 0, al: on }); lab('limit', 96, cy + 52, { c: C.fg, w: 600, al: on });
    const ck = A(t, lerp(c.elev, c.eq, .72), .5) * (1 - on); say('11 bits', C9, 240, { al: ck + on }); say('every image correct', C9, 340, { c: C.ok, al: ck, f: 560 }); say('“nothing changed”', C9, 440, { al: seg(t, c.eq, c.never, .7, .75), f: 560 }); say('wrong', C9, 540, { c: C.bad, al: red }); say('never submitted', C9, 740, { al: nv, f: 560 }); say('at the limit: changed', C9, 840, { c: C.ok, al: A(t, c.never + 2.2, .6), f: 560 }); g.restore();
  },

  grind(t, c) {                                                            // the die fills 1454 x 962 pixels of the picture; the first lists are real, the later ones a part of the third
    const D = window.ENDS, w = PW, hh = w * CHIP.height / CHIP.width, x = 96, y = PY; let i; if (t < c.stop) i = [0, 1, 2, 3].filter(q => t >= lerp(0, c.stop, [.4, .62, .72, .82][q])).pop() ?? 0; else i = t < c.zero - .8 ? 3 : 3 + Math.round(ease(seg(t, c.zero - .8, c.floor, 0, .55)) * (D.length - 4)); const n = D[i], z = n === 0;
    g.save(); g.globalAlpha = .5; g.drawImage(CHIP, x, y, w, hh); g.restore(); for (let q = 0; q < n; q++) { const e = REAL.ends[Math.min(2, i)][q]; if (!e) continue; const px = x + w * (28 + 1454 * e[0] / DIE[0]) / 1495, py = y + hh * (978 - 962 * e[1] / DIE[1]) / 1009, r = 11 + 2 * Math.sin(t * 4 + q); box(px - r, py - r, 2 * r, 2 * r, { f: '#ff4d4d', s: '#fff', lw: 3, r }); }
    big(n, C9, 330, { c: z ? C.ok : C.bad }); lab('paths too slow at 1.54 ns', C9, 400, { f: 560 }); const s = A(t, c.stop, .5), p = A(t, c.push, .5), f = A(t, c.floor, .6), qt = 1 - f; lab('AI', C9, 520, { al: s * qt }); say('“That’s it for today.”', C9, 600, { al: s * qt * (1 - .5 * p), f: 560 }); lab('We', C9, 720, { al: p * qt }); say('“Keep going.”', C9, 800, { al: p * qt });
    const X = v => C9 + (1.6 - v) / .07 * 560; line([[C9, 700], [R, 700]], C.line, 6, { al: f }); [[1.56, '1.56'], [1.54, '1.54']].forEach(([v, s2], q) => { box(X(v) - 11, 689, 22, 22, { f: q ? C.ok : C.mute, r: 11, al: f }); }); box(X(1.536) - 3, 640, 6, 120, { f: C.bad, r: 0, al: f }); lab('1.56', X(1.56) - 36, 760, { al: f }); say('1.54 ns', C9, 610, { c: C.ok, al: f }); say('SRAM limit 1.536', C9, 860, { c: C.bad, al: f, f: 560 });
  },

  after(t, c) {                                                            // AFTER in data.js; moving the images takes 2 x (6,016 + 4,992) cycles in both designs
    const [, , cyc, ns] = window.AFTER.steps.at(-1), sp = window.AFTER.paths, io = 2 * (6016 + 4992), Y3 = '#e8edf2'; tag(A(t, 2.3, .6));
    const bu = 1728 / 88.9, bar = (y, a, b, k, name) => { lab(name, 96, y - 24, { c: C.fg, w: 600, al: k }); [[0, a / 2, '#cfd8dc', 'in'], [a / 2, b, '#46525e', 'compute'], [a / 2 + b, a / 2, '#cfd8dc', 'out']].forEach(([x, w, f, s], i) => { box(96 + x * bu, y, w * bu - 6, 150, { f, r: 0, al: k }); say(s, 96 + x * bu + 24, y + 100, { c: i === 1 ? C.fg : C.bg, al: k }); }); };
    const a1 = io * 1.54 / 1000, b1 = (57691 - io) * 1.54 / 1000, a2 = io * ns / 1000, b2 = (cyc - io) * ns / 1000;
    const o1 = 1 - A(t, c.two - .3, .4); if (o1 > 0) { g.save(); g.globalAlpha = o1; const k = A(t, lerp(c.why, c.two, .42), .5); const s0 = A(t, .3, .5) * (1 - A(t, lerp(c.why, c.two, .42) - .5, .4)); big('3.11', 96, 640, { c: C.ok, al: s0 }); lab('submitted', 96, 710, { al: s0 }); bar(260, a1, b1, k, 'submitted: one clock, 1.54 ns'); const q = seg(t, c.why, c.two, .66, .71); big('38%', 96, 640, { al: q }); lab('of the time moves the image in and out', 96, 710, { al: q }); g.restore(); }
    const o4 = A(t, c.gain, .4) * (1 - A(t, c.ring - .3, .4)); if (o4 > 0) { const k = ease(seg(t, c.gain, c.ring, .12, .4)), q = seg(t, c.gain, c.ring, .4, .5); g.save(); g.globalAlpha = o4; bar(260, a1, b1, 1, 'submitted: one clock'); bar(500, lerp(a1, a2, k), lerp(b1, b2, k), 1, 'newest experiment: two clocks and the next tricks'); say(`in and out: ${a1.toFixed(1)} → ${a2.toFixed(1)} µs`, 96, 800, { c: C.ok, al: q }); g.restore(); }
    const o3 = A(t, c.two, .4) * (1 - A(t, c.gain - .3, .4)); if (o3 > 0) {      // the clock maker: high half of tick 1, low half of tick 2, OR
      g.save(); g.globalAlpha = o3; const X0 = col(4), U = (R - X0) / 9, X = q => X0 + q * U, N = 9, h = 84, yo = 264, yn = 340, ya = 510, yb = 650, yc = 810, on = A(t, c.count, .4), name = (s, y, al, s2, w = 600) => { lab(s, 96, y - 40, { w, c: C.fg, al }); if (s2) lab(s2, 96, y + 6, { al }); };
      const wave = (hi, y, cl, k, lw = 7) => { const p = [[X(0), y]]; hi.forEach(([a, b]) => p.push([X(a), y], [X(a), y - h], [X(b), y - h], [X(b), y])); p.push([X(N), y]); line(p, cl, lw, { k }); };
      const now = t > c.count + 1.2 ? ((t - c.count - 1.2) * 1.5) % N : -1; if (now >= 0) line([[X(now), yo - h - 24], [X(now), t > c.both + 1 ? yc + 16 : t > c.high ? yb + 16 : yn + 34]], '#ffffff', 4, { al: .28 });
      wave(Array.from({ length: N }, (_, i) => [i, i + .5]), yo, C.mute, seg(t, c.two, c.count, .08, .4)); name('outside clock', yo, 1, '1.10 ns');
      const lim = seg(t, c.two, c.count, .42, .47) * (1 - on); say('SRAMs need 1.536 ns', X0, 480, { c: C.bad, al: lim }); say('so the core gets its own, slower clock', X0, 590, { al: seg(t, c.two, c.count, .68, .73) * (1 - on), f: 1290 });
      name('counter', yn + 54, on); for (let i = 0; i < N; i++) { const q = i % 3, me = now >= i && now < i + 1, a = A(t, c.count + .45 + i * .16, .3); T(q + 1, X(i + .25), yn + 16, { s: me ? 56 : 40, w: 600, a: 'center', c: q === 0 ? C.up : q === 1 ? C.lo : '#5b6a78', al: a }); }
      const fall = (i, off, y, c0, cl) => { const k = ease((t - c0 - .55 - i * .05) / 1), m = ease((t - c.both - .35 - i * .05) / 1), x = X(i + off), w = X(.5) - X(0), a = clamp((t - c0 - .1) / .3); box(x, yo - h, w, h, { f: cl, r: 0, al: a * .5 }); box(x, lerp(yo, y, k) - h, w, h, { f: cl, r: 0, al: a * (1 - .55 * m) }); if (m > 0) box(x, lerp(y, yc, m) - h, w, h, { f: mix(cl, Y3, m), r: 0 }); };
      const ka = A(t, c.high, .5), kb = A(t, c.low, .5), kc = A(t, c.both, .5); name('gate 1', ya, ka, 'high half of tick 1'); name('gate 2', yb, kb, 'low half of 2, flipped'); name('core clock', yc, kc, 'gate 1 or gate 2'); line([[X(0), ya], [X(N), ya]], '#5b6a78', 4, { k: ka }); line([[X(0), yb], [X(N), yb]], '#5b6a78', 4, { k: kb });
      for (let i = 0; i < N; i++) { if (i % 3 === 0 && ka > 0) fall(i, 0, ya, c.high, C.up); if (i % 3 === 1 && kb > 0) fall(i, .5, yb, c.low, C.lo); }
      wave([0, 1.5, 3, 4.5, 6, 7.5].map(a => [a, a + .5]), yc, Y3, ease((t - c.both - 1.2) / 1.2));
      for (let i = 0; i < 6; i++) { const k = A(t, c.safe + .2 + i * .12, .4), a = X(i * 1.5) + 4, b = X(i * 1.5 + 1.5) - 4; line([[a, yc + 28], [b, yc + 28]], C.ok, 4, { al: k }); [a, b].forEach(x => line([[x, yc + 18], [x, yc + 38]], C.ok, 4, { al: k })); lab('1.65 ns', a, yc + 84, { c: C.ok, w: 600, al: k }); }
      g.restore(); }
    const o2 = A(t, c.ring, .4); if (o2 <= 0) return; g.save(); g.globalAlpha = o2; const m = ease(seg(t, c.ring, c.end, .12, .5)), u = 780 / Math.max(DIE[1], REAL.die[1][1]), w = lerp(DIE[0], REAL.die[1][0], m) * u, h = lerp(DIE[1], REAL.die[1][1], m) * u, X = 96, Y = PY; box(X, Y, w, h, { f: '#22303c', r: 0 });
    REAL.sram.forEach((q, i) => { const k = ease(clamp(seg(t, c.ring, c.end, .1, .52) * 1.6 - i * .018)), x = lerp(q[1], q[3], k), y = lerp(q[2], q[4], k); box(X + x * u + 2, Y + (h / u - y - SR[1]) * u + 2, SR[0] * u - 4, SR[1] * u - 4, { f: mix(KIND[q[0]], '#1b242d', .3), r: 0 }); }); T('logic', X + w * .5, Y + h * .53, { s: 40, w: 600, a: 'center', al: seg(t, c.ring, c.end, .42, .5) });
    const pa = seg(t, c.ring, c.end, .5, .56), n = Math.round(lerp(...sp, ease(seg(t, c.ring, c.end, .56, .8)))); big(n, C9, 330, { c: n === sp[1] ? C.ok : C.fg, al: pa }); lab('paths too slow', C9, 400, { al: pa }); lab(sp[0] + ' with the submitted places', C9, 460, { al: pa, f: 560 }); g.restore();
  },

  tricks(t, c) {                                                           // the numbers are those of the slides
    tag(1);
    const p1 = 1 - A(t, c.bits - .3, .4); if (p1 > 0) {                      // 1: the gap between two rows, now with the slower core clock
      g.save(); g.globalAlpha = p1; const f = ease(seg(t, c.back, c.five, .5, .85)), ok = A(t, c.five - .2, .5), G = lerp(6, 5, f) * 20, X = col(2);
      for (let j = 0; j < 8; j++) { const a = A(t, .25 + j * .12, .4), x = X + j * G, y = PY + j * 97; lab('row ' + (j + 1), 96, y + 50, { al: a }); box(x, y, 158, 72, { f: j % 2 ? '#8a98a6' : '#cfd8dc', r: 0, al: a }); }
      const n = f < .5 ? 6 : 5; big(n, C9, 330, { c: ok > 0 ? mix('#e8edf2', C.ok, ok) : C.fg, al: A(t, .7, .4) }); lab('cycles to the next row', C9, 400, { al: A(t, .7, .4) }); say('−1.2% cycles', C9, 560, { c: C.ok, al: seg(t, c.five, c.bits, .35, .5) }); g.restore(); }
    const p2 = A(t, c.bits, .4) * (1 - A(t, c.early - .3, .4)); if (p2 > 0) {   // 2: a cost as 14 bits, then 11; one that does not fit runs again with 14
      g.save(); g.globalAlpha = p2; const small = [412, 873, 155, 1290, 640, 1811, 97, 1034], bg = 2913, late = t >= c.slow, v = late ? bg : small[Math.floor((t - c.bits) / .8) % 8], drop = ease((t - c.eleven - .1) / 1), sl = seg(t, c.slow, c.same, .5, .62), over = late && sl <= 0, u = 1736 / 14, X11 = 96 + 3 * u;
      lab('one cost', 96, 190); big(num(v), 96, 360, { c: late ? (sl > 0 ? C.ok : C.bad) : C.fg });
      for (let i = 0; i < 14; i++) { const bit = over ? 1 : v >> (13 - i) & 1, top = i < 3, y = 430 + (top && sl <= 0 ? drop * 260 : 0), al = top ? (sl > 0 ? sl : 1 - drop) : 1; box(96 + i * u, y, u - 8, 160, { f: over ? mix('#1b242d', C.bad, .55) : late ? mix('#1b242d', C.ok, bit ? .6 : .3) : bit ? '#8a98a6' : '#2a3540', r: 0, al }); T(bit, 96 + i * u + (u - 8) / 2, y + 105, { s: 72, w: 600, a: 'center', c: bit || late ? C.fg : C.mute, al }); }
      say('14 bits', 96, 690, { al: 1 - A(t, c.eleven, .4) }); say('11 bits', X11, 690, { al: A(t, c.eleven + .3, .4) * (1 - A(t, c.slow, .3)) }); say('does not fit in 11 bits', X11, 690, { c: C.bad, al: A(t, c.slow + .2, .3) * (1 - clamp(sl * 3)) }); say('run again, slowly, with 14 bits', 96, 690, { c: C.ok, al: clamp(sl * 3 - 2) });
      say('same answer', 96, 860, { al: A(t, c.same + .1, .5) }); say('−6% logic', col(7), 860, { c: C.ok, al: A(t, c.same + .9, .5) }); g.restore(); }
    const p3 = A(t, c.early, .4); if (p3 > 0) {                              // 3: pass 9 of IMG01 and its runner-up, which wins pass 10 (test.js checks it)
      g.save(); g.globalAlpha = p3; const z = Z, X = 96, Y = PY, nx = t >= c.guess, h = HIST[1][nx ? 10 : 9], w = h.w * z, hh = H * z, dp = ease(seg(t, c.guess, c.hit, .1, 1)), win = A(t, c.hit + .3, .5), q = seg(t, c.guess, c.hit, .4, .85), Y3 = '#cfd8dc';
      put(image(1, nx ? 10 : 9), X, Y, z, { al: .5 }); if (nx) { box(X, Y, w, hh / 2 * dp, { f: C.up, r: 0, al: .3 * (1 - win) }); box(X, Y + hh - hh / 2 * dp, w, hh / 2 * dp, { f: C.lo, r: 0, al: .3 * (1 - win) }); line([[X, Y + hh / 2 * dp], [X + w, Y + hh / 2 * dp]], C.up, 5, { al: 1 - win }); line([[X, Y + hh - hh / 2 * dp], [X + w, Y + hh - hh / 2 * dp]], C.lo, 5, { al: 1 - win }); }
      const r1 = nx ? 0 : 1, a1 = seg(t, c.early, c.guess, .3, .4) * r1, a2 = nx ? 1 : seg(t, c.early, c.guess, .6, .7), d = 200, r = 84;
      if (!nx) { line(seamPts(HIST[1][9].s, X, Y, z), '#ffffff', 10, { k: seg(t, c.early, c.guess, .22, .42) }); line(seamPts(SECOND, X, Y, z), Y3, 8, { k: seg(t, c.early, c.guess, .56, .78), dash: [16, 12] }); }
      else { const s = h.s, up = seamPts(s, X, Y, z, 0, MID).reverse(), dn = seamPts(s, X, Y, z, MID - 1, H), cl = mix('#ffffff', C.ok, win); line(seamPts(s, X, Y, z), Y3, 5, { dash: [16, 12], al: .8 * (1 - win) }); [up, dn].forEach(p => line(p, cl, lerp(10, 14, win), { k: q })); }
      say('best path', C9, 220, { al: a1 }); line([[C9, 246], [C9 + 200, 246]], '#fff', 8, { al: a1 }); const st = !nx ? 'runner-up' : win > 0 ? 'the runner-up wins' : 'runner-up, traced early'; say(st, C9, nx ? 220 : 360, { c: win > 0 ? C.ok : C.fg, al: a2, f: 560 }); line([[C9, 386], [C9 + 200, 386]], Y3, 8, { dash: [16, 12], al: a2 * r1 });
      const blk = (s, x, y, bw, f, al, cl) => { box(x, y, bw - 6, 80, { f, r: 0, al }); T(s, x + bw / 2 - 3, y + 52, { s: 32, w: 600, a: 'center', c: cl, al }); }, o = A(t, c.early + .3, .4), m = A(t, c.guess + .2, .5), sv = A(t, c.hit + .9, .6), y1 = 500, y2 = 660;
      lab('before', C9, y1 - 20, { al: o }); [0, 1].forEach(i => { blk('DP', C9 + i * (d + r), y1, d, '#46525e', o, C.fg); blk('trace', C9 + i * (d + r) + d, y1, r, '#cfd8dc', o, C.bg); });
      lab('now', C9, y2 - 20, { al: m }); [0, 1].forEach(i => { blk('DP', C9 + i * d, y2, d, '#46525e', m, C.fg); blk('trace', C9 + i * d + d - r - 24, y2 + 86, r, '#cfd8dc', m, C.bg); }); line([[C9 + 2 * d + 8, y2 + 40], [C9 + 2 * (d + r) - 16, y2 + 40]], C.ok, 6, { k: sv, head: 16 });
      say('−1.9% cycles', C9, 916, { c: C.ok, al: seg(t, c.hit, c.end, .5, .6) }); g.restore(); }
  },

  more(t, c) {                                                             // the scores are AFTER.steps in data.js
    const o2 = A(t, c.score, .4); tag(1); if (o2 <= 0) return; g.save(); g.globalAlpha = o2;
    const V = window.VERSIONS.map(v => v[1]), P = [...V, ...window.AFTER.steps.map(v => v[1])], n = V.length - 1, top = P.length - 1, fix = top - 1, last = fix - 1, X = i => 112 + i * 62, Y = v => 860 - (v - 2.6) * 500, k = seg(t, c.score, c.bug, .08, .45) * n + seg(t, c.score, c.bug, .52, .95) * (last - n) + ease(seg(t, c.ok, c.total, .08, .5)) + ease(seg(t, c.total, c.post, .1, .4)), i0 = Math.min(top - 1, Math.floor(k)), v = lerp(P[i0], P[i0 + 1], ease(k - i0)), at = k >= top ? P[top] : v, pts = i => [X(i), Y(P[i])], NEW = '#cfd8dc';
    line(Array.from({ length: n + 1 }, (_, i) => pts(i)).slice(0, Math.min(n, i0) + 1).concat(k < n ? [[X(k), Y(v)]] : []), '#7c8a97', 8); if (k > n) line(Array.from({ length: i0 - n + 1 }, (_, i) => pts(n + i)).concat([[X(k), Y(at)]]), NEW, 8);
    P.forEach((p, i) => { const r = 12; box(X(i) - r, Y(p) - r, 2 * r, 2 * r, { f: i === n ? C.ok : i > n ? NEW : '#7c8a97', r, al: clamp((k - i) * 4 + 1) }); }); const dl = seg(t, c.score, c.bug, .45, .52); line([[X(n) + 34, 900], [X(n) + 34, 200]], C.mute, 4, { dash: [18, 14], k: dl }); lab('deadline', X(n) + 54, 230, { al: dl }); lab('version 6', X(0) - 16, Y(P[0]) - 34); lab('submitted', X(n) + 14, Y(P[n]) + 66, { c: C.ok, w: 600, a: 'right', al: seg(k, n - .5, n) });
    const wr = seg(t, c.bug, c.gap, .66, .78), bad = n + 2, won = clamp(k - last), nw = clamp(k - fix), ok = A(t, c.ok, .5); if (wr > 0) { line(P.map((_, i) => pts(i)).slice(bad - 1, fix), C.bad, 8, { al: wr }); for (let i = bad; i <= last; i++) { box(X(i) - 22, Y(P[i]) - 22, 44, 44, { f: C.bg, r: 22, al: wr }); cross(X(i), Y(P[i]), 17, C.bad, wr); } box(X(bad - 1) - 12, Y(P[bad - 1]) - 12, 24, 24, { f: NEW, r: 12 }); lab('known bug', X(bad - 1), 884, { w: 600, c: C.bad, al: wr }); [[X(fix), Y(P[fix]), won * (18 - 6 * clamp(nw * 4))], [X(k), Y(at), nw > 0 ? 18 : 0]].forEach(([x, y, r]) => r > 0 && box(x - r, y - r, 2 * r, 2 * r, { f: '#fff', r })); }
    big(at.toFixed(2), C9, 330, { c: wr > 0 ? mix('#e8edf2', C.bad, wr * (1 - won)) : C.fg }); lab(t > c.total ? 'area × time, after layout' : 'area × time', C9, 400);
    const a6 = A(t, c.bug + .3, .4), sb = A(t, c.best + .8, .5), old = 1 - A(t, c.total - .1, .3), po = A(t, c.post + .3, .5); lab('6 of 6 public images', C9, 620, { c: C.fg, al: a6 * old }); lab('300 of 301 special images', C9, 676, { c: C.bad, w: 600, al: wr * (1 - A(t, c.ok, .3)), f: 560 }); lab('301 of 301 special images', C9, 676, { c: C.ok, w: 600, al: A(t, c.ok + .2, .4) * old, f: 560 });
    say('−15%', C9, 520, { al: seg(t, c.total, c.post, .72, .8) }); lab('newest version: 1.04 ns', C9, 620, { c: C.fg, al: A(t, c.total + .3, .5), f: 560 }); lab('13 of 13 images after layout', C9, 676, { c: C.fg, al: po, f: 560 }); lab('no timing violations', C9, 732, { c: C.fg, al: po }); lab('submitted: 3.11', C9, 930, { c: C.ok, w: 600, al: sb });
    const q = A(t, c.gap, .5) * (1 - ok); if (q > 0) {                         // the write-back queue: two places, a third row falls out; after the fix it waits (simplified: the real rule is in data.js)
      const S = [C9 + 420, C9 + 280], y = 800, w = 128, h = 74, row = (x, yy, cl, al, r = 0) => { g.save(); g.translate(x + w / 2, yy + h / 2); g.rotate(r); box(-w / 2 + 8, -h / 2 + 8, w - 16, h - 16, { f: cl, r: 0, al }); g.restore(); }; g.save(); g.globalAlpha *= q; S.forEach(x => box(x, y, w, h, { s: C.mute, lw: 3, r: 0 })); lab('queue', S[1], y - 18);
      if (t < c.fix) { const d = clamp((t - lerp(c.gap, c.fix, .32)) / .6), f = clamp((t - lerp(c.gap, c.fix, .72)) / .8); S.forEach(x => row(x, y, '#8a98a6', 1)); row(lerp(C9 - 20, C9 + 140, ease(d)), y + 120 * ease(f), mix('#8a98a6', C.bad, clamp(f * 5)), clamp(d * 4) * (1 - .3 * f)); }
      else { const w1 = A(t, c.fix, .4), m = ease(clamp((t - lerp(c.fix, c.ok, .5)) / .9)); row(C9 + 140, y + 120, C.bad, .7 * (1 - w1)); row(S[0] + 40 * m, y, '#8a98a6', 1 - m); row(lerp(S[1], S[0], m), y, '#8a98a6', 1); row(lerp(C9 + 130, S[1], m), y, mix('#cfd8dc', C.ok, m), w1); lab('wait', C9, y + 50, { c: C.fg, w: 600, al: w1 * (1 - m) }); }
      g.restore(); }
    g.restore();
  },

  models(t, c) {
    const o = 1 - A(t, c.o55 - .3, .4); if (o > 0) { g.save(); g.globalAlpha = o; miracle(t, c.o55); g.restore(); }
    const XS = [96, 680, 1264], m = A(t, c.o55, .4) * (1 - A(t, c.lead - .3, .4)); if (m > 0) {
      g.save(); g.globalAlpha = m; const a2 = A(t, c.opus, .5), a3 = A(t, c.astra, .5), head = (x, a, name, cl) => { say(name, x, 250, { c: cl, al: a }); line([[x, 282], [x + 560, 282]], C.line, 3, { k: a }); }; head(XS[0], 1, 'Opus 5.5', '#a9b8c6'); for (let i = 0; i < 32; i++) { const x = XS[0] + (i % 8) * 62, y = 340 + (i / 8 | 0) * 105, k = clamp(seg(t, c.o55, c.opus, .3, .65) * 32 - i); line([[x + 10, y], [x + 20, y + 26], [x + 4, y + 52], [x + 16, y + 80]], k > 0 ? C.bad : '#5b6a78', 7); } const z0 = seg(t, c.o55, c.opus, .65, .7); say('0 of 32', XS[0], 860, { c: C.bad, al: z0 }); lab('seams right', XS[0], 920, { al: z0 });
      head(XS[1], a2, 'Opus 5.6', C.lo); const k = seg(t, c.opus, c.astra, .4, .65), e = seg(t, c.opus, c.astra, .72, .95); big(Math.round(11 * k), XS[1], 500, { al: a2 * clamp(k * 8) }); lab('minutes to the new architecture', XS[1], 570, { al: a2 * clamp(k * 8), f: 560 }); for (let i = 0; i < 394; i++) box(XS[1] + (i % 40) * 13, 640 + (i / 40 | 0) * 13, 9, 9, { f: C.ok, r: 0, al: a2 * clamp(e * 394 - i) }); say('394 of 394', XS[1], 860, { c: C.ok, al: e }); lab('images right', XS[1], 920, { al: e });
      head(XS[2], a3, 'Astra 6.3', C.up); say('same idea', XS[2], 400, { al: seg(t, c.astra, c.lead, .25, .3) }); const s = seg(t, c.astra, c.lead, .55, .62), sw = ease(seg(t, c.astra, c.lead, .72, .85)), bh = 190; lab('our limit: about 29 SRAMs', XS[2], 500, { al: s, f: 560 }); box(XS[2], 550, 260, bh, { f: '#2c4c64', r: 0, al: s }); box(XS[2] + 260, 550, 200 * sw, bh, { f: C.bad, r: 0, al: s * .7 }); lab('chip', XS[2] + 24, 660, { c: C.fg, w: 600, al: s }); lab('registers', XS[2] + 272, 660, { c: C.fg, w: 600, al: seg(sw, .8, 1) }); say('too big', XS[2], 860, { c: C.bad, al: seg(sw, .7, 1) }); lab('estimated area', XS[2], 920, { al: seg(sw, .7, 1) }); g.restore(); }
    const l = A(t, c.lead, .4) * (1 - A(t, c.gdp - .3, .4)); if (l > 0) { const w = PW, k = ease(seg(t, c.lead, c.gdp, 0, .35)); g.save(); g.globalAlpha = l; g.save(); g.beginPath(); g.rect(96, PY, w * k, 790); g.clip(); g.drawImage(CHIP, 96, PY, w, w * CHIP.height / CHIP.width); g.restore(); const a = seg(t, c.lead, c.gdp, .2, .25), b = seg(t, c.lead, c.gdp, .5, .55); big('32', C9, 330); lab('SRAMs', C9, 400); say('Opus 5.6', C9, 560, { c: C.lo, al: a }); lab('led the work, main RTL', C9, 620, { al: a }); say('Astra 6.3', C9, 760, { c: C.up, al: b }); lab('other RTL, found a real bug', C9, 820, { al: b, f: 560 }); g.restore(); }
    const d = A(t, c.gdp, .4); if (d > 0) { g.save(); g.globalAlpha = d; [['Opus 5.5', 4.8, '#8a98a6', .3], ['Astra 6.3', 29.4, C.up, .42], ['Opus 5.6', 61.0, C.lo, .55]].forEach((r, i) => { const k = ease(seg(t, c.gdp, c.end, r[3], r[3] + .14)), h = r[1] * 8 * k; box(XS[i], 810 - h, 560, h, { f: r[2], r: 0 }); big((r[1] * k).toFixed(0) + '%', XS[i], 780 - h, { s: 144, al: clamp(k * 9) }); say(r[0], XS[i], 890); }); lab('GDPx, chip design tasks, SemiAnalysis, Dec. 2026', 96, 950); g.restore(); }
  },

  ai(t, c) {
    const o = 1 - A(t, c.human - .3, .4), D = window.DAILY; if (o > 0) { g.save(); g.globalAlpha = o; const k = seg(t, 0, c.tokens, .05, .85) * 34, w = 1736 / D.length, h = 5.6, m = seg(t, 0, c.tokens, .3, .4), q = A(t, c.tokens - .1, .5), $ = A(t, lerp(c.tokens, c.human, .6), .5);
      g.save(); g.globalAlpha *= 1 - q; D.forEach((d, i) => { const q = ease(clamp(k - i)), b = d[2] * h * q, a = d[1] * h * q; box(96 + i * w, 890 - b, w - 8, b, { f: C.up, r: 0 }); box(96 + i * w, 890 - b - a, w - 8, a, { f: C.lo, r: 0 }); }); line([[96, 892], [R, 892]], C.mute, 3); lab('Nov. 21', 96, 944); lab('Dec. 23', R, 944, { a: 'right' }); g.restore();
      const n = 1 - A(t, c.tokens - .3, .3); big(Math.round(810 * ease(k / 34)), 96, 330, { al: n }); lab('agent hours', 96, 400, { al: n }); say('Claude 60%', col(5), 240, { c: C.lo, al: m * n }); say('Codex 40%', col(5), 330, { c: C.up, al: m * n });
      big('38 billion', 96, 330, { al: q }); lab('tokens read, 98% from the cache', 96, 395, { al: q }); const wr = A(t, lerp(c.tokens, c.human, .42), .5); big('110 million', 96, 590, { al: wr }); lab('tokens written', 96, 655, { al: wr }); big('$15,500', 96, 850, { c: C.ok, al: $ }); lab('at API list prices', 96, 925, { al: $ }); g.restore(); }
    const u = A(t, c.human, .4), Y = 830; if (u <= 0) return; g.save(); g.globalAlpha = u; box(0, Y, 1920, 90, { f: '#1b242d', r: 0 }); for (let i = 0; i < 12; i++) box(96 + i * 146, Y + 41, 70, 8, { f: '#46525e', r: 0 });
    const car = x => { box(x - 64, Y + 14, 128, 62, { f: C.lo, r: 4 }); T('AI', x, Y + 59, { s: 40, w: 600, a: 'center', c: C.bg }); }, w1 = 1 - A(t, c.wish - .3, .3), hm = 1 - A(t, c.try - .3, .4);
    if (w1 > 0) { g.save(); g.globalAlpha *= w1;                              // the barrier
      [['Ssu-Wei Huang', 'ran the AI sessions', 0, C.up, 1], ['Wei-Lin Chen', 'brought the ideas', .5, C.ok, 7]].forEach(r => { say(r[0], col(r[4]), 290, { c: r[3], al: hm * A(t, c.human + .2, .5) }); say(r[1], col(r[4]), 390, { w: 400, al: hm * A(t, lerp(c.roles, c.no, r[2]), .4) }); });
      const k = ease(seg(t, c.try, c.wish, .7, .86)), b = seg(t, c.try, c.wish, .7, .76), a = A(t, c.try, .5); car(160 + 400 * ease(seg(t, c.human, c.try, 0, .8)) + 1500 * ease(seg(t, c.try, c.wish, .8, 1)));
      g.save(); g.translate(col(5), Y - 20); box(-12, 0, 24, 110, { f: '#8c9aa8', r: 0 }); g.rotate(-k * 1.35); for (let q = 0; q < 6; q++) box(q * 40, -12, 40, 24, { f: q % 2 ? '#fff' : k > .5 ? C.ok : C.bad, r: 0 }); g.restore();
      lab('AI', 96, 200, { al: a }); say('“26 hours are not enough.”', 96, 290, { al: a * (1 - .5 * b) }); lab('We', 96, 420, { al: b }); say('“Try it.”', 96, 510, { c: C.ok, al: b }); g.restore(); }
    const w2 = A(t, c.wish, .4); if (w2 > 0) { g.save(); g.globalAlpha *= w2;   // the road is the score, to scale
      const X = s => 96 + (3.45 - s) * 2040, half = lerp(c.got, c.end, .4), x = lerp(-80, X(3.33), ease(seg(t, c.ask, c.got, .1, .9))) + (X(3.11) - X(3.33)) * ease(seg(t, c.got, half, 0, .7)) + (X(2.6487) - X(3.11)) * ease(seg(t, half, c.end, .05, .6)), q = 1 - A(t, c.got - .2, .3);
      lab('A classmate’s tip', 96, 200, { al: q }); say('Don’t say how.', 96, 290, { c: C.mute, al: q * A(t, lerp(c.wish, c.ask, .3), .4) }); say('Say the score.', 96, 376, { al: q * A(t, lerp(c.wish, c.ask, .65), .4) });
      [3.35, 3, 2.8].forEach((s, i) => { const al = A(t, lerp(c.ask, c.got, [.42, .62, .8][i]), .4), f = x >= X(s) ? C.ok : C.mute; box(X(s) - 4, 690, 8, 230, { f, r: 0, al }); say(s.toFixed(i ? 1 : 2), X(s), 660, { c: f, a: 'center', al }); });
      const d = A(t, c.got, .4), e = A(t, half, .4); big('3.11', 96, 330, { al: d }); lab('handed in', 96, 400, { al: d }); big('2.65', col(7), 330, { c: C.ok, al: e }); lab('experiment, not submitted', col(7), 400, { al: e }); car(x); g.restore(); }
    g.restore();
  },

  end(t, c) {
    const z = 7.5, [k, f] = loop(t, 32, .3), w = HIST[1][k].w - ease((f - .55) / .45), qr = A(t, lerp(c.c, c.bye, .55), .4); g.save(); g.globalAlpha = 1 - qr; g.beginPath(); g.rect(C9, 0, 1920, 960); g.clip(); carve(1, k, f, 1920 - w * z, 0, z); g.restore();
    [['Prove it didn’t change.', 'Don’t compute it again.', c.a], ['Every image passed.', 'It was still wrong.', c.b], ['When the AI stops,', 'ask again.', c.c]].forEach((r, i) => [0, 1].forEach(j => say(r[j], 96, 180 + i * 206 + j * 82, { c: j ? C.fg : C.mute, al: A(t, r[2] + j * .5, .5) }))); const al = A(t, c.bye, .5);
    line([[96, 738], [1240, 738]], C.line, 3, { al }); [['−19%', 'area × time', 1], ['−37%', 'cycles, 149 photos', 4], ['301 of 301', 'images, submitted chip', 6]].forEach((r, i) => { const x = [96, col(3), col(6)][i]; say(r[0], x, 826, { c: C.ok, al }); lab(r[1], x, 882, { al }); }); lab('Team 055: Ssu-Wei Huang, Wei-Lin Chen', 96, 954, { c: C.fg, al });
    if (qr > 0) { qrCode(C9, 120, qr, ease(seg(t, lerp(c.c, c.bye, .6), c.bye + 1, 0, 1))); lab('Watch it again', C9, 770, { c: C.fg, w: 600, al: qr }); lab('swear01.github.io/cvsd-final-sce', C9, 826, { al: qr, f: 560 }); }
  },
};
// The QR code of the talk, drawn like idea 1: the rows come in from the top (F) and from the bottom (G) and meet in the middle; a seam runs through it. Only its colours differ: every module keeps its value, dark stays dark enough to scan.
const QRSEAM = (() => { const n = window.QR.length, p = [17]; for (let i = 1; i < n; i++) { const a = p[i - 1], v = x => (x * 37 + i * 53) % 19 + Math.abs(x - 16 - 5 * Math.sin(i / 5)) * 4; p.push([a - 1, a, a + 1].reduce((b, x) => v(x) < v(b) ? x : b, a)); } return p; })();
function qrCode(x, y, al, k) {
  const n = 33, z = 13, W = 559, o = (W - n * z) / 2; box(x, y, W, W, { f: '#f4f7f9', r: 0, al });
  window.QR.forEach((h, i) => { const top = i <= n >> 1, d = top ? i : n - 1 - i, a = al * clamp(k * 22 - d), bits = parseInt(h, 16).toString(2).padStart(n, '0'); if (a <= 0) return;
    for (let j = 0; j < n; j++) { const s = j === QRSEAM[i]; if (bits[j] === '1' || s) box(x + o + j * z, y + o + i * z, z + .6, z + .6, { f: bits[j] === '1' ? s ? top ? '#00588f' : '#9a3b00' : '#0f161d' : top ? '#b5def7' : '#ffd9b3', r: 0, al: a }); } });
}
const CHIP = new Image(); CHIP.src = window.CHIP_SRC || 'chip.png';

function drawTalk(ctx, SC, i, t, caps, spoken = true) {
  g = ctx; voice = spoken; const s = SC[i]; g.globalAlpha = 1; g.fillStyle = C.bg; g.fillRect(0, 0, 1920, 1080); if (i && i < SC.length - 1) T(s.title, 96, 96, { s: 50, w: 600 });
  g.save(); S[s.id](t, { ...s.cues, end: s.dur }); g.restore();
  const last = i === SC.length - 1, dark = Math.max(i ? 1 - A(t, 0, .22) : 0, last ? 0 : A(t, s.dur - .22, .22)); if (dark > 0) { g.globalAlpha = dark; g.fillStyle = C.bg; g.fillRect(0, 0, 1920, 1080); g.globalAlpha = 1; }
  const cap = caps && s.caps.filter(q => t >= q[0] - .1 && t < q[1] + .45).pop(); if (cap) T(cap[2], 96, 1026, { s: 36 });
}
