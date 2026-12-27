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

const S = {
  title(t, c) {
    const [k, f] = loop(t - .6, 32, .34), z = 5.2; carve(0, k, f, 1840 - 94 * z - HIST[0][k].w * z / 2, 200, z);
    T('Seam Carving', 96, 380, { s: 92, w: 600 }); T('Engine', 96, 480, { s: 92, w: 600 });
    T('Recompute only what the', 96, 580, { s: 40 }); T('last seam changed', 96, 632, { s: 40 });
    T('Ssu-Wei Huang    Wei-Lin Chen', 96, 760, { s: 36 }); T('Team 055    CVSD Fall 2026 Final Project', 96, 808, { s: 28, c: C.mute });
    T(`live in the browser: ${k} of 32 seams removed, ${188 - k} columns`, 1840, 908, { s: 26, c: C.mute, a: 'right', al: A(t, c.live) }); if (voice) T('The voice is synthetic.', 96, 908, { s: 26, c: C.mute, al: A(t, 1) });
  },

  model(t, c) {
    const a = 1 - A(t, c.five - .4), m = A(t, c.claude, .5); g.save();
    T('Everything is a miracle of', 960, lerp(430, 236, 1 - a), { s: lerp(64, 44, 1 - a), w: 600, a: 'center', al: m }); T('Claude Opus 5.6', 960, lerp(560, 326, 1 - a), { s: lerp(130, 84, 1 - a), w: 600, a: 'center', c: C.lo, al: m });
    const o = A(t, c.five); g.globalAlpha = o; const X = d => 150 + d / 36.95 * 1620, y = 540, v6 = 35.74, k = ease((t - c.five - .8) / 4) * v6, end = v6 + 1.21 * ease((t - c.twelve - 1) / Math.max(1, c.day - c.twelve + 1));
    line([[X(0), y], [X(36.95), y]], C.line, 3); box(X(0), y - 34, X(k) - X(0), 68, { f: '#46525e', r: 3 }); if (t > c.twelve) box(X(v6), y - 34, Math.max(3, X(end) - X(v6)), 68, { f: C.lo, r: 3 }); T('Nov. 17', X(0), y + 76, { s: 28, c: C.mute }); T('Dec. 23', X(36.95), y + 76, { s: 28, c: C.mute, a: 'right' });
    T('Opus 5.5, GPT-6.2, GPT-6.3', X(0) + 24, y + 12, { s: 34, w: 600, al: A(t, c.five + 1.5) }); T('five weeks', X(18), y - 56, { s: 34, a: 'center', c: C.mute, al: A(t, c.five + 3.5) }); T('Opus 5.6: 29 hours', X(36.95), y - 56, { s: 34, w: 600, a: 'right', c: C.lo, al: A(t, c.twelve) });
    [['3.86', 'old design', c.five + 6.5, C.fg], ['3.63', '12 hours later: new design', c.twelve + 8, C.lo], ['3.11', '29 hours later', c.day + 1, C.lo]].forEach((r, i) => { const xx = 420 + i * 540, q = A(t, r[2]); T(r[0], xx, 800, { s: 110, w: 600, a: 'center', c: r[3], al: q }); T(r[1], xx, 854, { s: 32, c: C.mute, a: 'center', al: q }); if (i) line([[xx - 380, 764], [xx - 170, 764]], C.mute, 5, { al: q, head: 18 }); }); T('area × time, 10¹¹ µm² ns, lower is better; times between submissions', 960, 920, { s: 25, c: C.mute, a: 'center', al: A(t, c.five + 6.5) }); g.restore();
  },

  bench(t, c) {
    const u = 1 - A(t, c.before - .35), D = window.GDPX;
    if (u > 0) {
      g.save(); g.globalAlpha = u; T('Opus 5.6: released on Dec. 21. Our deadline: Dec. 23.', 96, 176, { s: 38 }); const o = A(t, c.gdp); T('GDPx, chip design', 96, 270, { s: 44, w: 600, al: o }); T('verification, RTL design for power, performance and area, physical design', 96, 316, { s: 30, c: C.mute, al: A(t, c.gdp + 3.5) });
      D.forEach((d, k) => { const n = d[0] === 'Opus 5.6', hi = n || d[0] === 'GPT-6.3 Astra', on = A(t, n ? c.new : c.old + (D.length - 1 - k) * .3, .7), y = 366 + k * 82, w = 1130 * d[1] / 61; T(d[0], 440, y + 42, { s: 36, w: hi ? 600 : 400, a: 'right', al: o }); box(470, y, w * on, 58, { f: n ? C.lo : k === 1 ? C.up : '#4d6a80', r: 3, al: o }); T(d[1].toFixed(1) + '%', 490 + w * on, y + 43, { s: n ? 56 : 38, w: 600, al: on, c: n ? C.lo : C.fg }); });
      T('Average score. SemiAnalysis, gdpx.semianalysis.com, 34 chip design tasks, Dec. 2026. Each model at its highest setting.', 96, 906, { s: 25, c: C.mute, al: o }); g.restore();
    }
    const b = A(t, c.before); if (b <= 0) return; T('The same question in our project', 960, 206, { s: 46, w: 600, a: 'center', al: b });
    const card = (x, al, col, who, when, rows, res) => { box(x, 270, 540, 420, { f: C.panel, al }); box(x, 270, 12, 420, { f: col, r: 0, al }); T(who, x + 46, 344, { s: 48, w: 600, c: col, al }); T(when, x + 506, 340, { s: 28, c: C.mute, a: 'right', al }); L(rows, x + 46, 416, { s: 34, al, lh: 50 }); L(res[0], x + 46, 604, { s: 36, w: 600, c: res[1], al: A(t, res[2]), lh: 48 }); };
    card(96, b, '#8fa3b5', 'Opus 5.5', 'Nov. 29', ['Runs the DP from the bottom.', 'Because of ties, 0 of 32 paths', 'are the same.'], [['Gives up'], C.bad, c.before + 7.2]);
    card(690, A(t, c.after), C.lo, 'Opus 5.6', 'Dec. 22', ['New architecture', 'after 11 minutes,', 'exact on 394 images.'], [['Real chip: 3.63,', 'then 3.11'], C.ok, c.gpt + 6.6]);
    card(1284, A(t, c.gpt), C.up, 'GPT-6.3', 'Dec. 22', ['Finds the same idea,', 'exact on 10 images.'], [['First estimate: 4.69,', 'worse than the old 3.86'], C.bad, c.gpt + 2.2]);
    T('Hint: another team aims at 55,000 cycles. We had 90,026.', 960, 780, { s: 36, a: 'center', al: A(t, c.hint) }); T('Area × time in 10¹¹ µm² ns, lower is better. One project, not a controlled comparison: the two models did not get the same work.', 960, 880, { s: 25, c: C.mute, a: 'center', al: A(t, c.gpt + 1) });
  },
  problem(t, c) {
    const z = 6, x = 96, y = 156, rx = 1290, h0 = HIST[0][0];
    if (t < c.again) {
      const cutf = A(t, c.cut + 1, 1.6); put(image(0, 0), x, y, z);
      const r = clamp((t - c.dp - .4) / 4) * H, al = 1 - A(t, c.cut - .6); put(costs(0, 0), x, y, z, { r1: r | 0, al: .88 * al }); if (r > 0 && r < H) box(x, y + r * z, 188 * z, 4, { f: '#fff', r: 0 });
      if (t > c.trace) { const p = seamPts(h0.s, x, y, z).reverse(); if (cutf > 0) carve(0, 0, .55 + .45 * cutf, x, y, z); else { line(p, C.lo, 7, { k: ease((t - c.trace - .3) / 2) }); box(p[0][0] - 12, p[0][1] - 12, 24, 24, { s: C.lo, r: 12, al: A(t, c.trace) }); } }
      T('188 columns', x + 94 * z, y + H * z + 40, { s: 28, c: C.mute, a: 'center', al: 1 - A(t, c.cut + 1) }); T('187 columns', x + 94 * z, y + H * z + 40, { s: 28, c: C.lo, a: 'center', al: A(t, c.cut + 2.2) });
      T('128 rows', x + 188 * z + 20, y + 24, { s: 28, c: C.mute, al: 1 - A(t, c.par - .5) });
    } else { const [k, f] = loop(t - c.again, 32, (c.goal - c.again - 1) / 32); carve(0, k, f, x, y, z); T(`Seam ${Math.min(32, k + 1)} of 32`, x + 94 * z, y + H * z + 40, { s: 30, c: C.lo, a: 'center', w: 600 }); }
    const a = A(t, c.par) * (1 - A(t, c.hard - .4)), qx = rx + 20, qy = 300, b = 118;
    if (a > 0) {
      g.save(); g.globalAlpha = a; T('Forward energy', rx, 240, { s: 38, w: 600 });
      ['top-left', 'top', 'top-right'].forEach((s, i) => { const hot = [2, 1, 3][i], on = A(t, c.par + .6 + hot * .45); box(qx + i * 170, qy, b, b, { f: C.panel, s: i === 1 ? C.up : C.line }); T(s, qx + i * 170 + b / 2, qy + 68, { s: 25, a: 'center' }); line([[qx + i * 170 + b / 2, qy + b + 14], [qx + 170 + b / 2 + (i - 1) * 40, qy + 236]], i === 1 ? C.up : C.mute, 5, { k: on, head: 16 }); T(['2nd', '1st', '3rd'][i], qx + i * 170 + b / 2, qy - 14, { s: 25, c: C.mute, a: 'center', al: on }); });
      box(qx + 170, qy + 262, b, b, { f: C.up }); T('pixel', qx + 170 + b / 2, qy + 330, { s: 28, a: 'center', c: C.bg, w: 600 });
      L(['Order on a tie: top, top-left, top-right', 'Cost: difference of the pixels that', 'touch after the removal'], rx, qy + 450, { s: 29, c: C.mute }); g.restore();
    }
    const hd = A(t, c.hard); point('Sequential', ['Each seam needs the image left', 'by the one before.'], rx, 250, hd); point('Bit exact', ['One wrong tie changes the', 'output image.'], rx, 430, A(t, c.hard + 3.6));
    const go = A(t, c.goal); if (go > 0) { T('Goal: the lowest', rx, 640, { s: 34, c: C.mute, al: go }); ['die area', '× clock period', '× cycles'].forEach((s, i) => T(s, rx, 706 + i * 62, { s: 52, w: 600, al: A(t, c.goal + .8 + i * .5), c: [C.lo, C.fg, C.up][i] })); }
  },

  repeat(t, c) {
    const v = 1 - A(t, c.diff - .5);
    if (v > 0) {
      g.save(); g.globalAlpha = v; const X = [250, 760, 1270], w = 400, y = 330; ['Read the image', 'DP on almost all pixels', 'Trace the seam'].forEach((s, i) => { const u = (t * 1.6) % 3; block(s, X[i], y, w, 130, { s: (u | 0) === i ? C.lo : null }); if (i) line([[X[i - 1] + w + 14, y + 65], [X[i] - 26, y + 65]], C.fg, 5, { head: 18 }); });
      line([[1470, y + 144], [1470, y + 230], [450, y + 230], [450, y + 160]], C.lo, 5, { head: 18 }); T('again for every seam', 960, y + 280, { s: 34, a: 'center', c: C.lo }); T('90,026 cycles', 960, 790, { s: 64, w: 600, a: 'center' }); T('version 6, 32 seams on each of the two scored images', 960, 838, { s: 30, a: 'center', c: C.mute }); g.restore();
    }
    const d = A(t, c.diff), q = A(t, c.ask);
    if (d > 0) {
      g.save(); g.globalAlpha = d * (1 - .93 * q); const [k0, f] = loop(t - c.diff, 31, (c.ask - c.diff - 1.5) / 31), k = k0, z = 4.5, y = 160;
      carve(0, k, f, 96, y, z); box(978, y, 188 * z, H * z, { f: C.panel, r: 0 }); const m = Math.min(31, k + 1); put(changed(0, m), 978, y, z, { al: ease(f * 4) || 1 }); line(seamPts(HIST[0][m - 1].s, 978, y, z), '#fff', 2, { al: .6 });
      T(`Image, seam ${m}`, 96, y + 616, { s: 30, c: C.mute }); T('Costs that changed after this seam', 978, y + 616, { s: 30, c: C.mute });
      const by = 925, bh = 330; for (let i = 1; i <= m; i++) box(96 + (i - 1) * 34, by - HIST[0][i].frac * bh, 26, HIST[0][i].frac * bh, { f: C.up, r: 2 }); line([[96, by + 2], [96 + 31 * 34, by + 2]], C.line, 2);
      const mean = A(t, c.bars + 1); T('1 in 9', 1240, 875, { s: 72, w: 600, al: mean }); L(['costs change after a seam', '(mean of both test images)'], 1470, 848, { s: 27, c: C.mute, al: mean }); g.restore();
    }
    if (q > 0) { T('Can we prove, cheaply,', 960, 360, { s: 64, w: 600, a: 'center', al: q }); T('which old costs are still valid?', 960, 440, { s: 64, w: 600, a: 'center', al: q }); [['1', 'Two DPs that meet', 'in the middle'], ['2', 'Window with a', 'border check'], ['3', 'Close the hole', 'near the seam']].forEach((r, i) => { const a = A(t, c.ask + 4.8 + i * .5), x = 190 + i * 530; box(x, 580, 480, 190, { f: C.panel, al: a }); T(r[0], x + 40, 700, { s: 84, w: 600, c: [C.up, C.lo, C.ok][i], al: a }); L([r[1], r[2]], x + 120, 664, { s: 36, al: a }); }); }
  },

  meet(t, c) {
    const o1 = 1 - A(t, c.cone - .5);
    if (o1 > 0) {
      g.save(); g.globalAlpha = o1; const n = 0, k = 20, h = HIST[n][k], z = 6, x = 96, y = 156, W = h.w * z, r = clamp((t - c.two - 1) / 5) * MID; put(image(n, k), x, y, z);
      put(costs(n, k), x, y, z, { r1: r | 0, al: .85 }); put(costs(n, k, 1), x, y, z, { r0: H - (r | 0), al: .85 }); if (r < MID && r > 0) { box(x, y + r * z - 3, W, 6, { f: C.up, r: 0 }); box(x, y + (H - r) * z - 3, W, 6, { f: C.lo, r: 0 }); }
      line([[x - 16, y + MID * z], [x + W + 16, y + MID * z]], '#fff', 3, { dash: [14, 10], al: A(t, c.two + 4.5) });
      const rx = 1160; T('F', rx, 260, { s: 84, w: 600, c: C.up, al: A(t, c.two + 2) }); L(['cheapest path', 'from the top'], rx + 80, 226, { s: 32, al: A(t, c.two + 2) }); T('G', rx, 850, { s: 84, w: 600, c: C.lo, al: A(t, c.two + 4) }); L(['cheapest path', 'to the bottom'], rx + 80, 816, { s: 32, al: A(t, c.two + 4) });
      const s = A(t, c.sum); if (s > 0) {
        const J = join(h.img, h.M, h.G), lo = Math.min(...J), hi = Math.max(...J), j = J.indexOf(lo), gx = q => rx + q / h.w * 640, gy = v => 660 - 250 * Math.min(1, (v - lo) / (hi - lo)); line([[rx, 675], [rx + 640, 675]], C.line, 2, { al: s });
        line([...J].map((v, q) => [gx(q), gy(v)]), C.fg, 4, { k: ease((t - c.sum) / 1.6) }); T('F + G in row 64, for every column', rx, 370, { s: 30, c: C.mute, al: s }); const m = A(t, c.sum + 1.4); box(gx(j) - 13, gy(lo) - 13, 26, 26, { f: C.ok, r: 13, al: m }); T('smallest sum', gx(j), 722, { s: 30, c: C.ok, a: 'center', al: m });
        const p = seamPts(h.s, x, y, z), e = ease((t - c.sum - 1.8) / 1.3); line(p.slice(0, MID + 1).reverse(), C.ok, 7, { k: e }); line(p.slice(MID), C.ok, 7, { k: e }); }
      g.restore();
    }
    const o2 = A(t, c.cone) * (1 - A(t, c.pipe - .4));
    if (o2 > 0) {
      g.save(); g.globalAlpha = o2; const w = 760, hh = 640, y = 210; [0, 1].forEach(i => { const x = 130 + i * 900, k = ease((t - c.cone - 1.2 - i * 3.3) / 2.6), cx = x + w / 2, u = hh / 128, col = w / 188; box(x, y, w, hh, { f: C.panel, r: 0 });
        const tri = (y0, dir, n, f) => { g.fillStyle = f; g.beginPath(); g.moveTo(cx, y0); g.lineTo(cx - n * col * k, y0 + dir * n * u * k); g.lineTo(cx + n * col * k, y0 + dir * n * u * k); g.fill(); };
        g.save(); g.beginPath(); g.rect(x, y, w, hh); g.clip(); if (i) { tri(y, 1, 64, C.up + '99'); tri(y + hh, -1, 64, C.lo + '99'); line([[x, y + hh / 2], [x + w, y + hh / 2]], '#fff', 3, { dash: [14, 10] }); } else tri(y, 1, 128, C.up + '99'); g.restore();
        box(cx - 9, y - 9, 18, 18, { f: '#fff', r: 9 }); if (i) box(cx - 9, y + hh - 9, 18, 18, { f: '#fff', r: 9 }); T(i ? 'Two DPs, 64 rows each' : 'One DP, 128 rows', cx, y - 34, { s: 36, w: 600, a: 'center' }); T(i ? 'at most 64 columns to each side' : 'can reach the whole width', cx, y + hh + 48, { s: 32, c: C.mute, a: 'center' }); });
      g.restore();
    }
    const o3 = A(t, c.pipe) * (1 - A(t, c.tie - .4));
    if (o3 > 0) {
      g.save(); g.globalAlpha = o3; const x = 290, u = 58, cy = clamp((t - c.pipe - 1.2) / 7) * 24, y = 330; T('One datapath, 24 lanes', 960, 230, { s: 42, w: 600, a: 'center' });
      for (let i = 0; i <= 24; i++) { line([[x + i * u, y], [x + i * u, y + 300]], C.line, 1); if (i % 6 === 0) T(i, x + i * u, y + 340, { s: 26, c: C.mute, a: 'center' }); } T('cycle', x + 24 * u + 40, y + 340, { s: 26, c: C.mute });
      T('F', x - 60, y + 98, { s: 52, w: 600, c: C.up, a: 'right' }); T('G', x - 60, y + 238, { s: 52, w: 600, c: C.lo, a: 'right' });
      g.save(); g.beginPath(); g.rect(x - 4, y - 60, cy * u + 4, 500); g.clip(); for (let r = 0; r < 4; r++) { const gg = A(t, c.pipe + 5); box(x + r * 6 * u + 3, y + 40, 3 * u - 6, 90, { f: C.up }); T(`row ${r}`, x + (r * 6 + 1.5) * u, y + 96, { s: 30, w: 600, a: 'center', c: C.bg }); box(x + (r * 6 + 3) * u + 3, y + 180, 3 * u - 6, 90, { f: C.lo, al: gg }); T(`row ${127 - r}`, x + (r * 6 + 4.5) * u, y + 236, { s: 30, w: 600, a: 'center', c: C.bg, al: gg }); } g.restore();
      const w = A(t, c.pipe + 2.5); line([[x + 4, y - 24], [x + 6 * u - 14, y - 24]], C.fg, 3, { al: w, head: 12 }); T('6 cycles between rows', x + 3 * u, y - 44, { s: 28, a: 'center', al: w });
      T('Example with a window of three slabs: each half fills the wait of the other.', 960, 760, { s: 32, c: C.mute, a: 'center', al: A(t, c.pipe + 6) }); g.restore();
    }
    const o4 = A(t, c.tie);
    if (o4 > 0) {
      g.save(); g.globalAlpha = o4; const x = 150, y = 210, z = 10, P = (s, e, m) => { const p = []; for (let i = 0; i <= 64; i++) { const a = clamp(i / m); p.push([x + 330 + lerp(s, e, ease(a)) * 1 + 34 * Math.sin(i / 9), y + i * z]); } return p; };
      box(x, y, 720, 64 * z, { f: C.panel, r: 0 }); for (let i = 0; i < 12; i++) line([[x + i * 60 + 30, y], [x + i * 60 + 30, y + 64 * z]], C.line, 1); const m = 33, k = ease((t - c.tie - .4) / 2.4); line(P(-30, 70, m), C.lo, 9, { k }); line(P(130, 70, m), C.up, 9, { k: Math.min(k, m / 64 * 1.02) });
      T('row 64', x - 14, y + 12, { s: 26, c: C.mute, a: 'right' }); T('row 127', x - 14, y + 64 * z, { s: 26, c: C.mute, a: 'right' }); T('column a', x + 285, y - 18, { s: 30, w: 600, a: 'right', c: C.lo }); T('column a + 1', x + 440, y - 18, { s: 30, w: 600, c: C.up });
      const q = A(t, c.key), my = y + m * z; box(x + 330 + 70 + 34 * Math.sin(m / 9) - 16, my - 16, 32, 32, { f: '#fff', r: 16, al: q }); line([[x + 470, my], [1010, my]], C.fg, 3, { k: q, dash: [10, 8] });
      point('Which path is better on a tie?', ['The golden result decides from the top.', 'G sees the choices in reverse order.'], 1030, 280, 1); box(1030, my - 90, 640, 250, { f: C.panel, s: C.ok, al: q }); T('7-bit key for each column pair', 1065, my - 30, { s: 36, w: 600, al: q, c: C.ok }); L(['6 bits: the row where the paths merge', '1 bit: the side that wins there'], 1065, my + 36, { s: 32, al: q, lh: 56 }); g.restore();
    }
  },

  window(t, c) {
    const pass = 24, bad = 25, z = 6, x = 96, y = 156, second = t >= c.fail - .3, k = second ? bad : pass, h = HIST[0][k], sm = HIST[0][k - 1].s, E = second ? [0, 24, 48, 66, 88, 110, 134, 158, 163] : [0, 24, 48, 66, 88, 111, 135, 159, 164];
    const W = h.w * z, al = 1 - A(t, c.pred - .4); g.save(); g.globalAlpha = al; put(image(0, k), x, y, z, { al: .5 });
    const wide = second && t > c.fail + 2.3, U = [3, wide ? 6 : 5], Lw = [2, 6], wa = second ? 1 : A(t, c.win), F = second ? c.fail + .2 : c.cmp + .8, dur = second ? 1.5 : 3;
    const wx = q => x + E[q] * z; box(wx(U[0]), y, (E[U[1]] - E[U[0]]) * z, MID * z, { f: C.up + '40', r: 0, al: wa }); box(wx(Lw[0]), y + MID * z, (E[Lw[1]] - E[Lw[0]]) * z, MID * z, { f: C.lo + '40', r: 0, al: wa });
    put(changed(0, k, 1), x, y, z, { al: (second ? 1 : A(t, c.why)) * .9 }); E.forEach(e => line([[x + e * z, y], [x + e * z, y + H * z]], '#fff', 2, { al: .55 * (second ? 1 : A(t, c.slab + 1)) }));
    line(seamPts(sm, x, y, z), '#fff', 5); line([[x - 14, y + MID * z], [x + W + 14, y + MID * z]], '#fff', 3, { dash: [14, 10] });
    if (!second) E.slice(0, 8).forEach((e, i) => T(i + 1, x + (e + E[i + 1]) / 2 * z, y + H * z + 38, { s: 28, a: 'center', c: C.mute, al: A(t, c.slab + 1 + i * .1) })); else T('next seam', x + W / 2, y + H * z + 38, { s: 28, a: 'center', c: C.mute });
    if (t > F) {                                                       // scan the borders; the test is the real one on the changed costs
      const edge = (q, r0, side, st, rows, up) => { if (q === 0 || q === 8) return; const col = side < 0 ? E[q] : E[q] - 1, n = clamp((t - st) / dur) * rows; let hit = -1; for (let i = 0; i < n; i++) { const r = up ? r0 + i : r0 + rows - 1 - i; if ((r < MID ? h.chg[r] : h.chgG[r - MID])[col]) { hit = i; break; } }
        const m = hit < 0 ? n : hit, a = up ? r0 : r0 + rows - m; box(x + E[q] * z - 5, y + a * z, 10, m * z, { f: C.ok, r: 0 }); if (hit >= 0) { const hy = y + (up ? r0 + hit : r0 + rows - 1 - hit) * z; box(x + E[q] * z - 16, hy - 16, 32, 32, { f: C.bad, r: 16 }); T('≠', x + E[q] * z, hy + 11, { s: 32, w: 600, a: 'center', c: C.bg }); box(x + E[q] * z + 20, hy - 24, 146, 46, { f: '#000000c0', r: 4 }); T('different', x + E[q] * z + 30, hy + 10, { s: 30, w: 600, c: C.bad }); } };
      const st = wide ? c.fail + 2.5 : F; [-1, 1].forEach((s, i) => { edge(U[i], 0, s, st, MID, 1); edge(Lw[i], MID, s, F, MID, 0); });
    }
    const rx = 1160, p1 = A(t, c.slab) * (1 - A(t, c.why - .4)), p2 = A(t, c.why); point('8 slabs per row', ['Each has up to 24 pixels.'], rx, 260, A(t, c.slab + .8) * p1); point('Window', ['The upper and the lower half have', 'their own window.'], rx, 400, A(t, c.win + .2) * p1);
    const yy = 230; point('Border column', ['The outside can only see the inside', 'through this column.'], rx, yy, p2); [[C.ok, 'Equal', 'Everything outside is still valid.', c.cmp + 4.2], [C.bad, 'Different', 'Repeat this half with a wider window.', c.fail]].forEach((r, i) => { const a = A(t, r[3]); box(rx, yy + 160 + i * 150, 10, 104, { f: r[0], r: 0, al: a }); T(r[1], rx + 34, yy + 200 + i * 150, { s: 38, w: 600, c: r[0], al: a }); T(r[2], rx + 34, yy + 250 + i * 150, { s: 31, c: C.mute, al: a }); });
    L(['Coloured cells: costs that changed,', 'computed live. Check shown for costs only.'], rx, 850, { s: 25, c: C.mute, al: p2 }); g.restore();
    const pr = A(t, c.pred);
    if (pr > 0) {
      const X = 250, Y = 300, w = 58; box(180, 170, 1560, 420, { f: '#141b22', al: pr }); T('Predict a failed check', X, 240, { s: 40, w: 600, al: pr }); const mg = t => A(t, c.pred + 3), move = A(t, c.pred + 8, .8), b = lerp(11, 19, move);
      for (let i = 0; i < 24; i++) box(X + i * w, Y, w - 14, 100, { f: i === 3 ? '#fff' : i < b + .5 ? '#2f5876' : C.panel, al: pr }); for (let i = 3; i < 23; i++) { const m = i !== 16; line([[X + i * w + 22, Y + 130], [X + (i + 1) * w + 22, Y + 130]], m ? C.lo : C.line, 8, { al: pr * mg(t) * (i < 12 || move > 0 ? 1 : .35) }); }
      T('last seam', X + 3 * w + 22, Y - 16, { s: 26, a: 'center', al: pr }); const bx = X + (b + 1) * w - 7; line([[bx, Y - 20], [bx, Y + 170]], C.ok, 6, { al: pr }); T('border', bx + 16, Y - 4, { s: 28, c: C.ok, w: 600, al: pr });
      T('orange: the best paths of neighbouring columns have merged', X, Y + 200, { s: 30, c: C.lo, al: pr * mg(t) }); T('A wrong guess costs cycles, never the result.', X, Y + 254, { s: 32, al: A(t, c.wrong) }); T('4 failed checks in both scored images', 1700, Y + 254, { s: 32, w: 600, c: C.ok, a: 'right', al: A(t, c.wrong + 6) });
      const tu = A(t, c.tune); for (let i = 0; i < 149; i++) { const q = i < 75, xx = (q ? 180 : 990) + (i - (q ? 0 : 75)) % 25 * 29, r = (i - (q ? 0 : 75)) / 25 | 0; box(xx, 690 + r * 32, 23, 26, { f: q ? C.up : C.ok, r: 3, al: A(t, c.tune + (q ? 0 : 1.8) + (i % 75) * .01) }); } T('75 photographs: choose the margins', 180, 664, { s: 32, w: 600, al: tu }); T('74 others: check them', 990, 664, { s: 32, w: 600, al: A(t, c.tune + 1.8) }); T('The two scored images were not used to choose them.', 180, 850, { s: 30, c: C.mute, al: A(t, c.tune + 3.3) });
    }
  },

  hole(t, c) {
    g.save(); g.globalAlpha *= 1 - A(t, c.first - .4);
    const x = 288, u = 56, n = 24, hit = 6, row = (y, end, t0, col, name, note) => {
      const d = clamp((t - t0 - .7) / 2) * (end - hit), on = A(t, t0 - .5); T(name, x - 40, y + 52, { s: 38, w: 600, a: 'right', al: on }); g.save(); g.globalAlpha *= on;
      for (let i = 0; i < n; i++) { const k = i > hit && i < end ? ease(clamp(d - (i - hit - 1))) : 0, m = i > hit && i < end; if (i === hit) box(x + i * u + 3, y + 3 + 120 * A(t, t0 + .3, .8), u - 6, 74, { f: C.fg, al: 1 - A(t, t0 + .7, .5) }); else box(x + (i - k) * u + 3, y + 3, u - 6, 74, { f: m && t > t0 + .7 ? col : '#33404c' }); }
      const close = A(t, t0 + 2.7); for (let i = 0; i <= 8; i++) { const e = i * 3; line([[x + e * u, y - 12], [x + e * u, y + 92]], C.mute, 3); }
      T(note, x + (hit + 1) * u, y + 150, { s: 32, c: col, al: close }); if (end < n) box(x + (end - 1) * u + 3, y + 3, u - 6, 74, { s: C.up, al: close, lw: 3 }); g.restore(); };
    row(210, n, c.usual + 1.4, C.lo, 'Usual way', 'every pixel to the right moves and is written back'); row(480, 12, c.ours + 1, C.up, 'Ours', 'only up to a near slab: this slab becomes one pixel shorter');
    T('Sketch of one row with its eight slabs, three pixels each here', x, 170, { s: 28, c: C.mute, al: A(t, c.usual + 1) });
    point('No extra pass', ['Pixels move during the read', 'that feeds the DP.'], x, 760, A(t, c.read)); point('Fewer writes', ['Most of the image stays', 'where it is.'], x + 640, 760, A(t, c.ours + 6)); g.restore();
    const f2 = A(t, c.first);
    if (f2 > 0) { g.save(); g.globalAlpha = f2; const z = 5.6, X = 96, Y = 180, r = clamp((t - c.first - .8) / 6) * (H + 12), q = clamp(r - 12, 0, H); box(X, Y, 188 * z, H * z, { f: C.panel, r: 0 }); put(image(1, 0), X, Y, z, { r1: Math.min(H, r) | 0 }); put(costs(1, 0), X, Y, z, { r1: q | 0, al: .88 }); box(X, Y + Math.min(H, r) * z, 188 * z, 4, { f: '#fff', r: 0 }); if (q > 0) box(X, Y + q * z, 188 * z, 6, { f: C.up, r: 0 });
      const yy = Y + Math.min(H, r) * z + 10; T('image arrives', X + 188 * z + 24, clamp(yy, Y + 30, Y + H * z), { s: 32 }); T('first DP follows', X + 188 * z + 24, clamp(Y + q * z + 10, Y - 10, Y + H * z - 48), { s: 32, c: C.up, al: q > 0 ? 1 : 0 }); point('First seam', ['No old costs yet, so one DP', 'runs from top to bottom', 'during the input.'], 1440, 400, 1); g.restore(); }
  },

  hw(t, c) {
    const B = { img: [110, 200, 300, 150], mv: [530, 200, 260, 150], dp: [910, 200, 300, 150], mt: [1330, 200, 300, 150], q: [110, 480, 300, 130], w: [720, 480, 300, 130], p: [1080, 480, 300, 130], bt: [1470, 480, 320, 130] };
    const N = { img: ['24 image SRAMs', '24 pixels per read'], mv: ['Close the hole'], dp: ['24-lane DP', 'F and G in turn'], mt: ['Join at row 64'], q: ['Write-back', 'queues'], w: ['3 border SRAMs', 'window check'], p: ['5 pointer SRAMs', '5 rows per read'], bt: ['Backtrace and', 'next window'] };
    const W = [[[410, 275], [510, 275]], [[790, 275], [890, 275]], [[1210, 275], [1310, 275]], [[960, 364], [960, 400], [870, 400], [870, 460]], [[1160, 364], [1160, 400], [1230, 400], [1230, 460]], [[1380, 545], [1450, 545]], [[1560, 350], [1560, 460]], [[660, 350], [660, 545], [430, 545]], [[260, 480], [260, 370]]];
    const f = t > c.flow; W.forEach((p, i) => { line(p, C.mute, 5, { head: 16 }); if (f) for (let q = 0; q < 2; q++) { const u = (t * .7 + q / 2 + i * .13) % 1, d = p.slice(1).map((b, j) => Math.hypot(b[0] - p[j][0], b[1] - p[j][1])); let s = u * d.reduce((a, b) => a + b), j = 0; while (j < d.length - 1 && s > d[j]) s -= d[j++]; const e = s / d[j]; box(lerp(p[j][0], p[j + 1][0], e) - 8, lerp(p[j][1], p[j + 1][1], e) - 8, 16, 16, { f: '#fff', r: 8 }); } });
    const hot = { img: t > c.mem + 1.2 && t < c.ptr, p: t > c.ptr && t < c.bor, w: t > c.bor && t < c.flow, mv: f && t < c.flow + 1.6, dp: t > c.flow + 1.6 && t < c.flow + 3.2, mt: t > c.flow + 3.2 && t < c.flow + 4.8, bt: t > c.flow + 4.8 && t < c.abl };
    for (const n in B) block(N[n], ...B[n], { f: 'img w p'.split(' ').includes(n) ? '#234a66' : C.panel, s: hot[n] ? C.lo : null });
    const m = A(t, c.mem + .4) * (1 - A(t, c.abl - .4)); for (let i = 0; i < 32; i++) { const k = i < 24 ? 'img' : i < 29 ? 'p' : 'w', x = 110 + i * 50 + (i > 23 ? 30 : 0) + (i > 28 ? 30 : 0); box(x, 740, 42, 90, { f: hot[k] ? C.lo : '#234a66', r: 4, al: m * A(t, c.mem + .4 + i * .03) }); } [['24 image', 110 + 596], ['5 pointer', 1340 + 121], ['3 border', 1620 + 71]].forEach(([q, x]) => T(q, x, 876, { s: 30, c: C.mute, a: 'center', al: m })); T('32 SRAMs, 1,024 × 8 bits each', 110, 712, { s: 34, w: 600, al: m });
    const ab = A(t, c.abl - .1) * (1 - A(t, c.trade - .4)); if (ab > 0) [['Old design', 90026, '#5b6a78', c.abl + 2], ['+ window', 73727, C.up, c.abl + 5.4], ['+ meet in the middle', 58918, C.up, c.abl2 + 2.2]].forEach((r, i) => { const y = 690 + i * 72, k = A(t, r[3], .8); T(r[0], 440, y + 38, { s: 34, w: 600, a: 'right', al: ab }); box(465, y, 1080 * r[1] / 90026 * k, 52, { f: r[2], r: 3, al: ab }); T(num(r[1]) + ' cycles', 485 + 1080 * r[1] / 90026 * k, y + 38, { s: 34, w: 600, al: k * ab }); }); T('Early model, without the layout. Both scored images, 32 seams each.', 465, 934, { s: 25, c: C.mute, al: ab });
    const a = A(t, c.trade - .2), R = [['Cycles', 90026, 60819, 90026, '', '−32%', C.up, 0, c.trade + 1.8], ['Die area', 2.677, 3.428, 3.6, 'mm²', '+28%', C.lo, 2, c.cost], ['Period', 1.6, 1.74, 1.9, 'ns', '+9%', C.lo, 2, c.cost + 2.2]];
    R.forEach((r, i) => { const y = 668 + i * 102, L0 = 560; T(r[0], 110, y + 46, { s: 36, w: 600, al: a }); [[r[1], 'v6', '#5b6a78'], [r[2], 'v7', r[6]]].forEach((v, j) => { const k = j ? A(t, r[8], .8) : a; T(v[1], 340, y + 24 + j * 40, { s: 26, c: C.mute, a: 'right', al: a }); box(358, y + j * 40, L0 * v[0] / r[3] * k, 30, { f: v[2], r: 3 }); T(`${num(v[0], r[7])} ${r[4]}`, 374 + L0 * v[0] / r[3] * k, y + 25 + j * 40, { s: 28, w: 600, al: k }); }); T(r[5], 1300, y + 56, { s: 60, w: 600, c: r[6], a: 'right', al: A(t, r[8]) }); });
    const nt = A(t, c.net); box(1400, 676, 410, 254, { f: C.panel, al: nt }); T('Area × time', 1605, 740, { s: 34, a: 'center', c: C.mute, al: nt }); T('−6%', 1605, 852, { s: 110, w: 600, a: 'center', c: C.up, al: nt }); T('3.86 → 3.63', 1605, 904, { s: 32, a: 'center', al: nt });
  },

  result(t, c) {
    const V = window.VERSIONS, x0 = 170, w = 930, y0 = 860, h = 620, X = i => x0 + 40 + i * (w - 80) / 10, Y = v => y0 - (v - 3) * h, T0 = V.map((_, i) => i < 2 ? c.chart + i * 2 : c.steps + .4 + (i - 2) * .35);
    const hot = t > c.final ? [] : t > c.better ? ['v15'] : t > c.first ? ['v10'] : t > c.clk ? ['v8'] : [];
    T('Area × time of the submitted versions', x0 - 74, 158, { s: 34, w: 600 }); T('10¹¹ µm² ns, axis starts at 3.0', x0 - 74, 196, { s: 27, c: C.mute }); [3, 3.25, 3.5, 3.75, 4].forEach(v => { line([[x0, Y(v)], [x0 + w, Y(v)]], C.line, v === 3 ? 3 : 1); T(v.toFixed(2), x0 - 16, Y(v) + 9, { s: 26, c: C.mute, a: 'right' }); });
    V.forEach((v, i) => { const a = A(t, T0[i]), on = hot.includes(v[0]); if (i) line([[X(i - 1), Y(V[i - 1][1])], [X(i), Y(v[1])]], i === 1 ? C.lo : C.up, i === 1 ? 9 : 5, { k: a }); T(v[0], X(i), y0 + 42, { s: 27, w: on ? 600 : 400, a: 'center', c: on ? C.lo : C.mute }); const r = on ? 17 : 10; box(X(i) - r, Y(v[1]) - r, 2 * r, 2 * r, { f: i ? (on ? C.lo : C.up) : C.mute, r, al: a }); });
    T('3.86', X(0) + 24, Y(3.857) - 8, { s: 42, w: 600, al: A(t, c.chart) }); T('new architecture', X(1) + 24, Y(3.628) - 4, { s: 32, c: C.lo, w: 600, al: A(t, c.chart + 2.4) }); T('3.11', X(10), Y(3.112) - 32, { s: 52, w: 600, a: 'center', al: A(t, c.final), c: C.up });
    const rx = 1160, e = 1 - A(t, c.final - .3); if (e > 0) window.STEPS.forEach((r, i) => { const a = A(t, T0[i + 1]) * e, y = 190 + i * 76, on = hot.includes(r[0]); box(rx - 16, y - 40, 700, 66, { f: C.panel, al: a * (on ? 1 : 0) }); T(r[0], rx, y + 6, { s: 32, w: 600, c: i ? C.up : C.lo, al: a }); T(r[1], rx + 82, y + 6, { s: 31, w: on ? 600 : 400, al: a, f: 460 }); T(r[2], rx + 668, y + 6, { s: 34, w: 600, a: 'right', al: a, c: on ? C.lo : C.fg }); });
    const f = A(t, c.final); [['Cycles', '90,026 → 57,691', '−36%'], ['Period', '1.60 → 1.54 ns', '−4%'], ['Die area', '2.68 → 3.50 mm²', '+31%'], ['Area × time', '3.86 → 3.11', '−19%']].forEach((r, i) => { const a = A(t, c.final + i * .3), y = 240 + i * 106, b = i === 3; if (b) line([[rx, y - 50], [1824, y - 50]], C.line, 2, { al: f }); T(r[0], rx, y, { s: 30, c: C.mute, al: a }); T(r[1], rx, y + 42, { s: 40, w: b ? 600 : 400, al: a }); T(r[2], 1824, y + 32, { s: b ? 64 : 48, w: 600, a: 'right', al: a, c: r[2][0] === '+' ? C.lo : C.up }); });
    point('149 photographs', ['37% fewer cycles than version 6'], rx, 720, A(t, c.photo));
  },

  grind(t, c) {
    g.save();
    const D = window.ENDS, x0 = 170, w = 1060, y0 = 850, h = 5.1, X = i => x0 + 40 + i * (w - 80) / (D.length - 1), Y = v => y0 - v * h; T('Endpoints that miss the timing at 1.54 ns', x0 - 74, 164, { s: 36, w: 600 }); T('best routed layout so far, evening of Dec. 23', x0 - 74, 204, { s: 27, c: C.mute });
    [0, 40, 80, 120].forEach(v => { line([[x0, Y(v)], [x0 + w, Y(v)]], C.line, v ? 1 : 3); T(v, x0 - 16, Y(v) + 9, { s: 26, c: C.mute, a: 'right' }); });
    D.forEach((v, i) => { const t0 = i < 4 ? c.curve + 3 + i * 2.2 : c.push + 1 + (i - 4) * Math.max(.1, (c.zero + 2.8 - c.push - 1) / (D.length - 5)), a = A(t, t0); if (i) line([[X(i - 1), Y(D[i - 1])], [X(i), Y(v)]], i < 4 ? C.mute : C.lo, 6, { k: a }); box(X(i) - 10, Y(v) - 10, 20, 20, { f: i < 4 ? C.mute : C.lo, r: 10, al: a }); if (i < 5 || v % 12 === 0 && v < 13 || v === 24) T(v, X(i) + (i ? i === 3 ? -4 : v ? 10 : 0 : 22), Y(v) - (i ? 22 : -10), { s: v ? 30 : 64, w: 600, a: i === 3 || !v ? 'center' : 'left', al: a, c: v ? C.fg : C.ok }); });
    const st = A(t, c.stop), pu = A(t, c.push); line([[X(3.5), Y(118)], [X(3.5), Y(0)]], C.bad, 3, { k: st, dash: [12, 9] }); T('AI: “1.54 is over for today.”', X(3.5) + 22, Y(104), { s: 34, w: 600, c: C.bad, al: st }); T('We: “Keep going.”', X(3.5) + 22, Y(92), { s: 34, w: 600, c: C.ok, al: pu });
    const rx = 1290, w2 = 534; g.drawImage(CHIP, rx, 150, w2, w2 * CHIP.height / CHIP.width); L(['Version 16: 243 cells resized,', '1,008 moved or flipped'], rx, 150 + w2 * CHIP.height / CHIP.width + 44, { s: 29, c: C.mute, al: A(t, c.curve + 9) });
    const fl = A(t, c.floor); box(rx, 660, 534, 190, { f: C.panel, al: fl }); T('1.54 ns', rx + 30, 740, { s: 64, w: 600, al: fl }); T('our clock', rx + 290, 738, { s: 31, c: C.mute, al: fl }); T('1.536 ns', rx + 30, 818, { s: 64, w: 600, c: C.bad, al: fl }); T('SRAM limit', rx + 310, 816, { s: 31, c: C.mute, al: fl }); g.restore();
  },

  verify(t, c) {
    const v = 1 - A(t, c.lesson - .4), n = clamp((t - c.nums - 2.5) / 2); g.save(); g.globalAlpha = v;
    [['RTL = reference program', num(Math.round(1453 * n)), 'images'], ['', num(Math.round(20000 * clamp((t - c.nums - 4.5) / 2))), 'generated images'], ['RTL = gate = post-layout', 'PAT0 to PAT5', 'and the same cycle counts'], ['Proof by induction', 'written before read', 'for the timing between the halves']].forEach((r, i) => { const y = 230 + i * 175, a = A(t, [c.nums + 1, c.nums + 4, c.nums + 5, c.nums + 5.6][i]); T(r[0], 200, y + 46, { s: 36, c: C.mute, al: a }); T(r[1], 760, y + 52, { s: 66, w: 600, al: a }); T(r[2], 760, y + 98, { s: 30, c: C.mute, al: a }); }); g.restore();
    const o = A(t, c.lesson) * (1 - A(t, c.limits - .4));
    if (o > 0) {
      g.save(); g.globalAlpha = o; T('Costs cut to 11 bits', 960, 230, { s: 48, w: 600, a: 'center' }); T('smaller area, and every image test passed', 960, 284, { s: 32, c: C.mute, a: 'center', al: A(t, c.lesson + 5.5) });
      const X = q => 260 + q / 3000 * 1400, y = 520, e = A(t, c.eq), m = A(t, c.eq + 4.4, 1); line([[X(0), y], [X(3000), y]], C.fg, 4); [0, 1000, 2000, 3000].forEach(q => { line([[X(q), y - 10], [X(q), y + 10]], C.fg, 3); T(num(q), X(q), y + 50, { s: 28, c: C.mute, a: 'center' }); }); box(X(2047), y - 110, X(3000) - X(2047), 110, { f: C.bad + '33', r: 0, al: e }); T('2,047: all look the same', X(2047), y - 130, { s: 32, c: C.bad, w: 600, al: e });
      [[2230, 'old cost 2,230', C.lo], [2760, 'new cost 2,760', C.up]].forEach((r, i) => { const xx = lerp(X(r[0]), X(2047), m); box(xx - 14, y - 54 - i * 40, 28, 28, { f: r[2], r: 14, al: e }); T(r[1], 520 + i * 520, 690, { s: 38, w: 600, c: r[2], al: e }); T('stored as 2,047', 520 + i * 520, 738, { s: 32, c: C.mute, al: m }); }); T('=', 930, 716, { s: 64, w: 600, al: m }); T('Border check: “nothing changed”. Wrong.', 960, 850, { s: 44, w: 600, c: C.bad, a: 'center', al: A(t, c.eq + 6.4) }); g.restore();
    }
    const l = A(t, c.limits); T('Limits', 200, 250, { s: 48, w: 600, al: l }); [['0.000 ns', 'No setup margin left', 'at a period of 1.54 ns', c.limits + 1.8], ['Raw LVS', 'Fails, but only on the', 'SRAM black-box ports', c.lvs], ['Hard images', 'Can be slower than', 'in version 13', c.slow]].forEach((r, i) => { const a = A(t, r[3]), x = 200 + i * 520; box(x, 360, 480, 300, { f: C.panel, al: a }); T(r[0], x + 36, 460, { s: 60, w: 600, c: C.lo, al: a }); L([r[1], r[2]], x + 36, 540, { s: 36, al: a }); });
  },


  ai(t, c) {
    const al = 1 - A(t, c.hours - .4); ['algorithm', 'RTL', 'layout', 'timing fixes', 'verification', 'report', 'this talk'].forEach((s, i) => { const a = A(t, c.all + 1.8 + i * .55) * al, q = i % 4, r = i / 4 | 0; box((r ? 330 : 130) + q * 425, 330 + r * 200, 385, 150, { f: C.panel, al: a }); T(s, (r ? 330 : 130) + q * 425 + 192, 418 + r * 200, { s: 42, w: 600, a: 'center', al: a }); }); T('AI', 960, 260, { s: 64, w: 600, a: 'center', c: C.lo, al });
    const o = A(t, c.hours) * (1 - A(t, c.org - .4)), D = window.DAILY;
    if (o > 0) {
      g.save(); g.globalAlpha = o; const x = 170, y = 850, w = 46, h = 4.3, k = (t - c.hours) / 2.6 * 33; [0, 40, 80, 120].forEach(v => { line([[x, y - v * h], [x + 33 * w, y - v * h]], C.line, v ? 1 : 3); T(v, x - 16, y - v * h + 9, { s: 25, c: C.mute, a: 'right' }); }); T('Agent hours per day', x - 74, 168, { s: 36, w: 600 });
      D.forEach((d, i) => { const q = ease(clamp(k - i)), b = d[2] * h * q, a = d[1] * h * q; box(x + i * w + 5, y - b, w - 10, b, { f: C.up, r: 0 }); box(x + i * w + 5, y - b - a, w - 10, a, { f: C.lo, r: 0 }); if (i % 5 === 2) T(d[0].replace(/^0/, ''), x + i * w + w / 2, y + 36, { s: 25, c: C.mute, a: 'center' }); });
      T('810 hours', 1050, 262, { s: 76, w: 600, al: A(t, c.hours + 1), a: 'right' }); T('535 sessions', 1050, 308, { s: 30, c: C.mute, a: 'right', al: A(t, c.hours + 4) }); [[C.lo, 'Claude', '482 h'], [C.up, 'Codex (GPT)', '324 h'], [C.mute, 'Others', '5 h']].forEach((r, i) => { const a = A(t, c.hours + 5 + i * 1.2), yy = 222 + i * 44; box(x + 40, yy - 22, 26, 26, { f: r[0], r: 3, al: a }); T(r[1], x + 80, yy, { s: 32, al: a }); T(r[2], x + 400, yy, { s: 32, w: 600, a: 'right', al: a }); });
      const m = A(t, c.models); T('Until Dec. 21: Opus 5.5, Sonnet 5.5, GPT-6.2, GPT-6.3', x, y + 82, { s: 30, al: m }); T('From Dec. 22: mostly Opus 5.6', x + 33 * w, y + 82, { s: 30, w: 600, a: 'right', c: C.lo, al: A(t, c.models + 1.2) }); g.restore();
    }
    const r = A(t, c.org) * (1 - A(t, c.human - .4));
    if (r > 0) { g.save(); g.globalAlpha = r; block(['Main agent', 'splits the work'], 760, 200, 400, 140, { s: C.lo }); [['Experiments', c.org + 1.6], ['Experiments', c.org + 1.8], ['Checks', c.org + 3.4], ['Checks', c.org + 3.6]].forEach((q, i) => { const a = A(t, q[1]), xx = 170 + i * 420; line([[960, 356], [xx + 160, 540]], C.mute, 4, { k: a, head: 14 }); block(['Agent', q[0].toLowerCase()], xx, 565, 320, 140, { al: a, f: i > 1 ? '#234a66' : C.panel }); }); g.restore(); }
    const u = A(t, c.human); if (u > 0) { T('Humans', 130, 240, { s: 60, w: 600, al: u, c: C.ok }); T('set the targets, and said: try it.', 390, 238, { s: 44, al: u });
      [[c.try, 'Dec. 22, the new architecture', ['“Do not change now.', '26 hours are not enough.”'], '“Try it anyway.”', 'Version 7, about 8 hours later'], [c.again, 'Dec. 23, the last 0.02 ns', ['“1.54 ns is over', 'for today.”'], '“Keep going.”', 'Version 16, the final version']].forEach((r, i) => { const a = A(t, r[0]), b = A(t, r[0] + (i ? 2.6 : 6)), x = 130 + i * 870; box(x, 310, 790, 560, { f: C.panel, al: a }); T(r[1], x + 50, 376, { s: 32, c: C.mute, al: a }); T('AI', x + 50, 466, { s: 36, w: 600, c: C.lo, al: a }); L(r[2], x + 150, 466, { s: 42, al: a, lh: 58 }); T('We', x + 50, 620, { s: 36, w: 600, c: C.ok, al: b }); T(r[3], x + 150, 620, { s: 50, w: 600, al: b }); line([[x + 50, 690], [x + 740, 690]], C.line, 2, { al: b }); T(r[4], x + 50, 780, { s: 42, w: 600, c: C.ok, al: A(t, i ? c.again + 3.8 : r[0] + 7) }); }); T('Quotes shortened and translated from our session logs.', 130, 920, { s: 25, c: C.mute, al: A(t, c.try) }); }
  },

  end(t, c) {
    const z = 3.4, [k, f] = loop(t, 32, .3); [0, 1].forEach(n => carve(n, k, f, (n ? 1300 : 620) - HIST[n][k].w * z / 2, 130, z)); [['Do not repeat work that did not change.', c.a + 1.5], ['Do not trust a result only because the tests pass.', c.b], ['When the AI gives up, ask again.', c.c]].forEach((r, i) => T(r[0], 960, 670 + i * 74, { s: 52, w: 600, a: 'center', al: A(t, r[1]) })); T('Thank you. Questions?', 960, 920, { s: 48, a: 'center', c: C.lo, w: 600, al: A(t, c.d) });
  },
};
const CHIP = new Image(); CHIP.src = window.CHIP_SRC || 'chip.png';

function drawTalk(ctx, SC, i, t, caps, spoken = true) {
  g = ctx; voice = spoken; const s = SC[i]; g.globalAlpha = 1; g.fillStyle = C.bg; g.fillRect(0, 0, 1920, 1080); if (i) T(s.title, 96, 96, { s: 50, w: 600 });
  g.save(); S[s.id](t, s.cues); g.restore();
  const last = i === SC.length - 1, dark = Math.max(i ? 1 - A(t, 0, .22) : 0, last ? 0 : A(t, s.dur - .22, .22)); if (dark > 0) { g.globalAlpha = dark; g.fillStyle = C.bg; g.fillRect(0, 0, 1920, 1080); g.globalAlpha = 1; }
  const cap = caps && s.caps.filter(q => t >= q[0] - .1 && t < q[1] + .45).pop(); if (cap) { g.font = '400 36px Fira'; const w = g.measureText(cap[2]).width; box(960 - w / 2 - 24, 984, w + 48, 60, { f: '#000000c0', r: 6 }); T(cap[2], 960, 1026, { s: 36, a: 'center' }); }
}
