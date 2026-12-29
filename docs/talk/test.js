// node test.js [the course's PATTERN directory]: the live algorithm must give the course's golden images, and the two halves must agree with the full DP.
const fs = require('fs'), path = require('path'), assert = require('assert'), S = require('./sce.js');
const dir = path.join(process.argv[2] || path.join(__dirname, '../../00_TB/PATTERN'), '/');  // the course's files, not in this repo
const read = f => Uint8Array.from(fs.readFileSync(dir + f, 'utf8').split('\n').flatMap(l => l.split('//')[0].trim().match(/../g) || []).map(x => parseInt(x, 16)));
global.window = {}; require('./img.js');
let mean = 0; const HISTS = [];
for (const [n, ks] of [['00', [8, 15, 32]], ['01', [11, 25, 32]]]) {
  const pix = read(`IMG${n}_in.dat`); assert.deepEqual(Buffer.from(window.IMG[+n], 'base64'), Buffer.from(pix), 'img.js differs from the pattern');
  const h = S.carveAll(pix, 32); HISTS.push(h);
  for (const k of ks) assert.deepEqual(Uint8Array.from(h[k].img.flatMap(r => [...r])), read(`IMG${n}_out_seam${k}.dat`));
  for (const x of h) assert.equal(Math.min(...S.join(x.img, x.M, x.G)), Math.min(...x.M[S.H - 1]));
  for (const x of h) {                       // the 7-bit keys: the seam of the two halves is the golden one, and the largest merge row between two columns is where they meet
    const r = S.rivers(x.img, x.G), J = S.join(x.img, x.M, x.G), lo = Math.min(...J); let a = -1; J.forEach((v, j) => { if (v === lo && (a < 0 || r.rank[j] < r.rank[a])) a = j; });
    assert.deepEqual(r.path(a), [...x.s.subarray(S.MID)]);
    for (let q = 0; q < 300; q++) { const a = q * 37 % (x.w - 1), b = a + 1 + q * 53 % (x.w - 1 - a), m = Math.max(...r.merge.slice(a, b)); assert.equal(m, r.meet(a, b)); if (m < S.H) { const e = r.merge.lastIndexOf(m, b - 1); assert.equal(r.left[e], r.rank[a] < r.rank[b]); } }
  }
  const f = h.slice(1, 32).reduce((a, x) => a + x.frac, 0) / 31; mean += f / 2;
  console.log(`IMG${n}: golden images equal for ${ks} seams; ${(f * 100).toFixed(1)} % of the costs change after a seam`);
}
console.log(`mean ${(mean * 100).toFixed(1)} % = 1 in ${(1 / mean).toFixed(1)}`);
// Scene `tricks`: the runner-up of pass 9 of IMG01, a path that does not touch the best one, is the best path of the next pass.
const E = HISTS[1][9]; assert.deepEqual(S.runnerUp(E), [...HISTS[1][10].s].map((v, i) => v + (v >= E.s[i])));
// The measured data: no cost changed outside the windows that the submitted chip computed, except in the one that it then repeated (its second repeat, in IMG01, was not needed for the costs).
require('./real.js'); const R = window.REAL;
[0, 1].forEach(n => {
  const h = HISTS[n], w = [24, 24, 24, 24, 24, 24, 24, 20], out = [];
  R.passes[n].slice(0, 31).forEach(([slab, ...mask], q) => {
    w[slab]--; const e = w.reduce((a, x) => [...a, a[a.length - 1] + x], [0]), rows = [h[q + 1].chg.slice(0, 64), h[q + 1].chgG]; assert.equal(e[8], h[q + 1].w);
    if (mask.some((m, lo) => rows[lo].some(r => r.some((x, j) => x && !(m >> e.findLastIndex(v => v <= j) & 1))))) out.push(q + 1);
  });
  assert.deepEqual(out, n ? [] : R.again[0]); assert.equal(R.again[n].length, 1);
});
console.log('chip data: 62 updates, nothing changed outside the windows except in the repeated one');
