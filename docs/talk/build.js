// node build.js <dir>: writes <dir>/cvsd-talk.html (the whole talk in one file) and <dir>/site/ (the same page for GitHub Pages).
// The site is public, although the repository is private. Search engines are asked not to list it.
const fs = require('fs'), path = require('path'), out = process.argv[2]; if (!out) throw Error('usage: node build.js <dir>');
process.chdir(__dirname); fs.rmSync(path.join(out, 'site'), { recursive: true, force: true }); fs.mkdirSync(path.join(out, 'site'), { recursive: true });
const data = (f, type) => `data:${type};base64,${fs.readFileSync(f).toString('base64')}`;
const audio = Object.fromEntries(fs.readdirSync('audio').map(f => [f.replace('.mp3', ''), data('audio/' + f, 'audio/mpeg')]));
let html = fs.readFileSync('index.html', 'utf8').replace(/url\((fonts\/[^)]+)\)/g, (_, f) => `url(${data(f, 'font/woff2')})`);
html = html.replace(/<script src="([^"]+)"><\/script>/g, (_, f) => { const js = fs.readFileSync(f, 'utf8'); if (js.includes('</script')) throw Error(f); return `<script>${js}</script>`; });
html = html.replace('<script>', () => `<script>window.AUDIO = ${JSON.stringify(audio)}; window.CHIP_SRC = ${JSON.stringify(data('chip.png', 'image/png'))}; window.FACE_SRC = ${JSON.stringify(data('face.webp', 'image/webp'))};</script><script>`);
if (/src="|url\((?!data:)/.test(html.replace(/<script>[\s\S]*?<\/script>/g, ''))) throw Error('a file is not included');
fs.writeFileSync(path.join(out, 'cvsd-talk.html'), html);
fs.writeFileSync(path.join(out, 'site/index.html'), html.replace('<title>', '<meta name="robots" content="noindex"><title>'));
fs.writeFileSync(path.join(out, 'site/.nojekyll'), '');
console.log('ok', (html.length / 1e6).toFixed(1), 'MB');
