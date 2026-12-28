// Seam carving as in docs/materials/115-1_final.pdf: forward energy, ties top > top-left > top-right,
// leftmost minimum in the last row. Used live by talk.js; test.js checks it against the course outputs.
'use strict';
const H = 128, W0 = 188, MID = 64;
const nb = (r, j) => [r[j ? j - 1 : r.length - 1], r[j < r.length - 1 ? j + 1 : 0]];   // left and right pixel, with wrap
const remove = (rows, s) => rows.map((r, i) => { const o = new r.constructor(r.length - 1); o.set(r.subarray(0, s[i])); o.set(r.subarray(s[i] + 1), s[i]); return o; });

function dp(img) {                          // top-down: costs M and parent offsets P
  const w = img[0].length, M = [new Int32Array(w)], P = [new Int8Array(w)];
  for (let i = 1; i < H; i++) {
    const u = img[i - 1], q = M[i - 1], n = new Int32Array(w), p = new Int8Array(w);
    for (let j = 0; j < w; j++) {
      const [L, R] = nb(img[i], j), U = u[j]; let b = q[j], d = 0, c;
      if (j > 0 && (c = q[j - 1] + Math.abs(U - L)) < b) { b = c; d = -1; }
      if (j < w - 1 && (c = q[j + 1] + Math.abs(U - R)) < b) { b = c; d = 1; }
      n[j] = b + Math.abs(R - L); p[j] = d;
    }
    M.push(n); P.push(p);
  }
  return { M, P };
}
function dpUp(img) {                        // bottom-up: G[i][j] = cheapest path from (i,j) to the last row, its own |L-R| included
  const w = img[0].length, G = [], cu = (i, j) => { const [L, R] = nb(img[i], j); return Math.abs(L - R); };
  G[H - 1] = Int32Array.from({ length: w }, (_, j) => cu(H - 1, j));
  for (let i = H - 2; i >= MID; i--) {
    const d = img[i + 1], q = G[i + 1], n = new Int32Array(w);
    for (let j = 0; j < w; j++) {
      let b = q[j];
      if (j < w - 1) b = Math.min(b, q[j + 1] + Math.abs(img[i][j + 1] - d[j]));      // child at j+1 comes from its top-left
      if (j > 0) b = Math.min(b, q[j - 1] + Math.abs(img[i][j - 1] - d[j]));          // child at j-1 comes from its top-right
      n[j] = b + cu(i, j);
    }
    G[i] = n;
  }
  return G;
}
function join(img, M, G) {                  // cost of the best seam through each column of row 64
  const w = img[0].length, u = img[MID - 1], q = M[MID - 1];
  return Int32Array.from({ length: w }, (_, j) => {
    const [L, R] = nb(img[MID], j); let b = q[j];
    if (j > 0) b = Math.min(b, q[j - 1] + Math.abs(u[j] - L));
    if (j < w - 1) b = Math.min(b, q[j + 1] + Math.abs(u[j] - R));
    return b + G[MID][j];
  });
}
function trace({ M, P }) {
  const last = M[H - 1]; let j = 0;
  for (let k = 1; k < last.length; k++) if (last[k] < last[j]) j = k;
  const s = new Int16Array(H);
  for (let i = H - 1; i >= 0; i--) { s[i] = j; j += P[i][j]; }
  return s;
}
// Best paths of the lower half with the golden order on ties: child[i][j] is the next column, merge[j] the row where the paths of
// columns j and j + 1 of row 64 meet (128: never), left[j] whether j wins there, rank the order of the columns of row 64 on a tie.
function rivers(img, G) {
  const w = img[0].length, child = []; let rank = Int16Array.from({ length: w }, (_, j) => j);
  const pri = (j, k) => k === j ? 0 : k > j ? 1 : 2;                         // the parent j of k is its top, top-left or top-right pixel
  for (let i = H - 2; i >= MID; i--) {
    const c = child[i] = new Int16Array(w);
    for (let j = 0; j < w; j++) { let b = 1e9; for (const k of [j, j + 1, j - 1]) if (k >= 0 && k < w) { const v = G[i + 1][k] + (k === j ? 0 : Math.abs(img[i][k] - img[i + 1][j])); if (v < b || v === b && rank[k] < rank[c[j]]) { b = v; c[j] = k; } } }
    const o = [...c.keys()].sort((a, b) => rank[c[a]] - rank[c[b]] || pri(a, c[a]) - pri(b, c[b])), r = new Int16Array(w); o.forEach((j, q) => r[j] = q); rank = r;
  }
  const path = j => { const p = [j]; for (let i = MID; i < H - 1; i++) p.push(j = child[i][j]); return p; }, meet = (a, b) => { const p = path(a), q = path(b), i = p.findIndex((x, n) => x === q[n]); return i < 0 ? H : MID + i; };
  return { child, rank, path, meet, merge: Array.from({ length: w - 1 }, (_, j) => meet(j, j + 1)), left: Array.from({ length: w - 1 }, (_, j) => rank[j] < rank[j + 1]) };
}
// The best path that never touches the best one (x: a step of carveAll): the guess that is traced while the next pass still runs.
function runnerUp(x) {
  const w = x.w, J = join(x.img, x.M, x.G), r = rivers(x.img, x.G), q = x.M[MID - 1], u = x.img[MID - 1]; let best = -1, path = null;
  for (let j = 0; j < w; j++) {
    const [L, R] = nb(x.img[MID], j); let b = q[j], d = 0, c; if (j > 0 && (c = q[j - 1] + Math.abs(u[j] - L)) < b) { b = c; d = -1; } if (j < w - 1 && (c = q[j + 1] + Math.abs(u[j] - R)) < b) d = 1;
    const p = [...Array(MID), ...r.path(j)]; for (let i = MID - 1, y = j + d; i >= 0; i--) { p[i] = y; y += x.P[i][y]; }
    if (p.every((v, i) => v !== x.s[i]) && (best < 0 || J[j] < J[best] || J[j] === J[best] && r.rank[j] < r.rank[best])) { best = j; path = p; }
  }
  return path;
}
// All seams of one image. Step k holds the image before seam k is removed, its costs, the seam,
// and which costs differ from the old costs after the hole was closed: chg for the full top-down DP, chgG for the lower half of G.
function carveAll(pix, seams) {
  let img = Array.from({ length: H }, (_, i) => Int16Array.from(pix.subarray(i * W0, (i + 1) * W0))); const out = [];
  for (let k = 0; k <= seams; k++) {
    const d = dp(img), G = dpUp(img), s = trace(d), p = out[k - 1]; let chg = null, chgG = null, frac = 0;
    if (p) {
      const oM = remove(p.M, p.s), oG = remove(p.G.slice(MID), p.s.subarray(MID));
      chg = d.M.map((r, i) => Uint8Array.from(r, (x, j) => +(x !== oM[i][j])));
      chgG = G.slice(MID).map((r, i) => Uint8Array.from(r, (x, j) => +(x !== oG[i][j])));
      frac = chg.reduce((a, r) => a + r.reduce((x, y) => x + y, 0), 0) / (H * img[0].length);
    }
    out.push({ k, w: img[0].length, img, M: d.M, P: d.P, G, s, chg, chgG, frac });
    img = remove(img, s);
  }
  return out;
}
if (typeof module !== 'undefined') module.exports = { H, W0, MID, dp, dpUp, join, trace, remove, rivers, runnerUp, carveAll };
