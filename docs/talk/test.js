// node test.js: the live algorithm must give the course's golden images, and the two halves must agree with the full DP.
const fs = require('fs'), path = require('path'), assert = require('assert'), S = require('./sce.js');
const dir = path.join(__dirname, '../../00_TB/PATTERN/');
const read = f => Uint8Array.from(fs.readFileSync(dir + f, 'utf8').split('\n').flatMap(l => l.split('//')[0].trim().match(/../g) || []).map(x => parseInt(x, 16)));
global.window = {}; require('./img.js');
let mean = 0;
for (const [n, ks] of [['00', [8, 15, 32]], ['01', [11, 25, 32]]]) {
  const pix = read(`IMG${n}_in.dat`); assert.deepEqual(Buffer.from(window.IMG[+n], 'base64'), Buffer.from(pix), 'img.js differs from the pattern');
  const h = S.carveAll(pix, 32);
  for (const k of ks) assert.deepEqual(Uint8Array.from(h[k].img.flatMap(r => [...r])), read(`IMG${n}_out_seam${k}.dat`));
  for (const x of h) assert.equal(Math.min(...S.join(x.img, x.M, x.G)), Math.min(...x.M[S.H - 1]));
  const f = h.slice(1, 32).reduce((a, x) => a + x.frac, 0) / 31; mean += f / 2;
  console.log(`IMG${n}: golden images equal for ${ks} seams; ${(f * 100).toFixed(1)} % of the costs change after a seam`);
}
console.log(`mean ${(mean * 100).toFixed(1)} % = 1 in ${(1 / mean).toFixed(1)}`);
