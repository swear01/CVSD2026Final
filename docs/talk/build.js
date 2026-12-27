// node build.js <dir>: writes <dir>/cvsd-talk.html (the whole talk in one file) and <dir>/site/ (the same file, encrypted, for GitHub Pages).
// A Pages site of a personal account is public even when the repository is private. So the site holds only AES-256-GCM data, and the key
// is the part of the link after '#', which browsers do not send to the server. The key is in site-key.txt, in this private repository.
const fs = require('fs'), path = require('path'), crypto = require('crypto'), out = process.argv[2]; if (!out) throw Error('usage: node build.js <dir>');
process.chdir(__dirname); fs.mkdirSync(path.join(out, 'site'), { recursive: true });
const data = (f, type) => `data:${type};base64,${fs.readFileSync(f).toString('base64')}`;
const audio = Object.fromEntries(fs.readdirSync('audio').map(f => [f.replace('.mp3', ''), data('audio/' + f, 'audio/mpeg')]));
let html = fs.readFileSync('index.html', 'utf8').replace(/url\((fonts\/[^)]+)\)/g, (_, f) => `url(${data(f, 'font/woff2')})`);
html = html.replace(/<script src="([^"]+)"><\/script>/g, (_, f) => { const js = fs.readFileSync(f, 'utf8'); if (js.includes('</script')) throw Error(f); return `<script>${js}</script>`; });
html = html.replace('<script>', () => `<script>window.AUDIO = ${JSON.stringify(audio)}; window.CHIP_SRC = ${JSON.stringify(data('chip.png', 'image/png'))};</script><script>`);
if (/src="|url\((?!data:)/.test(html.replace(/<script>[\s\S]*?<\/script>/g, ''))) throw Error('a file is not included');
fs.writeFileSync(path.join(out, 'cvsd-talk.html'), html);

const key = Buffer.from(fs.readFileSync('site-key.txt', 'utf8').trim(), 'base64url'), iv = crypto.randomBytes(12), c = crypto.createCipheriv('aes-256-gcm', key, iv);
fs.writeFileSync(path.join(out, 'site/talk.bin'), Buffer.concat([iv, c.update(html, 'utf8'), c.final(), c.getAuthTag()]));
fs.writeFileSync(path.join(out, 'site/.nojekyll'), '');
fs.writeFileSync(path.join(out, 'site/index.html'), `<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="robots" content="noindex"><title>Talk</title>
<style>body{margin:0;height:100vh;display:grid;place-items:center;background:#10151b;color:#e8edf2;font:400 24px sans-serif}</style></head><body><p id="p">Loading…</p><script>
(async () => {
  const say = t => document.getElementById('p').textContent = t, k = location.hash.slice(1);
  if (!k) return say('Please open the full link, with the part after #.');
  try {
    const r = await fetch('talk.bin', { cache: 'no-cache' }); if (!r.ok) throw Error('download'); const b = await r.arrayBuffer();
    const raw = Uint8Array.from(atob(k.replace(/-/g, '+').replace(/_/g, '/')), x => x.charCodeAt(0)), key = await crypto.subtle.importKey('raw', raw, 'AES-GCM', false, ['decrypt']);
    const html = new TextDecoder().decode(await crypto.subtle.decrypt({ name: 'AES-GCM', iv: b.slice(0, 12) }, key, b.slice(12)));
    document.open(); document.write(html); document.close();
  } catch (e) { say(e.message === 'download' ? 'The download failed. Please reload.' : 'The link is not complete, or the key is wrong.'); }
})();
</script></body></html>
`);
console.log('ok', (html.length / 1e6).toFixed(1), 'MB');
