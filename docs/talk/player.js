// Clock, sound, keys and the prompter. With the voice on, the audio is the clock. When we speak ourselves there is no sound,
// and the same clock runs slower, so that the whole talk always takes ?min= minutes (9.5). Every frame is a pure function of (scene, time).
'use strict';
const $ = id => document.getElementById(id), SC = window.TIMING, cv = $('cv'), view = cv.getContext('2d'), query = new URLSearchParams(location.search);
const audio = SC.map(s => { const a = new Audio((window.AUDIO || {})[s.id] || `audio/${s.id}.mp3`); a.preload = 'auto'; return a; });
const total = SC.reduce((a, s) => a + s.dur, 0), before = SC.map((_, i) => SC.slice(0, i).reduce((a, s) => a + s.dur, 0));
const slow = total / (60 * clamp(+query.get('min') || 9.5, 5, 30));
let cur = 0, base = 0, at0 = 0, playing = false, spoken = true, caps = true, idle, prompt = null;
const now = () => performance.now() / 1000, rate = () => spoken ? 1 : slow;
const raw = () => base + (now() - at0) * rate(), time = () => Math.min(playing ? raw() : base, SC[cur].dur);
function go(i, t = 0, play = playing) {
  audio.forEach((a, k) => { if (k !== i || !spoken) a.pause(); });
  cur = i; base = t; at0 = now(); playing = play; if (!spoken) return; const a = audio[i];
  if (Math.abs(a.currentTime - t) > .03 || a.ended) a.currentTime = t;
  if (play) a.play().catch(() => {}); else a.pause();        // without sound the clock below still runs
}
const next = () => cur < SC.length - 1 ? go(cur + 1, 0) : go(cur, SC[cur].dur, false);
audio.forEach((a, i) => a.addEventListener('ended', () => { if (playing && spoken && i === cur && cur < SC.length - 1) next(); }));
function sync() {                                            // follow the audio clock; small differences are ignored
  if (!playing) return; const a = audio[cur];
  if (spoken && !a.paused && a.readyState > 2 && Math.abs(a.currentTime - time()) > .08) { base = a.currentTime; at0 = now(); }
  if (raw() >= SC[cur].dur + (spoken ? .1 : 0)) next();
}
function voiceOn(on) { const t = time(); spoken = on; caps = on; go(cur, t); }      // the captions would not match our own words; C brings them back
function fit() { const k = Math.min(innerWidth / 1920, innerHeight / 1080), d = Math.min(2, devicePixelRatio || 1); cv.style.width = 1920 * k + 'px'; cv.style.height = 1080 * k + 'px'; cv.width = Math.round(1920 * k * d); cv.height = Math.round(1080 * k * d); }
const segs = SC.map((s, i) => { const e = document.createElement('i'), b = document.createElement('b'); e.style.flex = s.dur; e.title = s.title; e.append(b); $('bar').insertBefore(e, $('clock')); e.onclick = v => { const r = e.getBoundingClientRect(); go(i, (v.clientX - r.left) / r.width * s.dur); }; return b; });
const mmss = t => `${Math.floor(t / 60)}:${String(Math.floor(t % 60)).padStart(2, '0')}`, clock = t => `${mmss((before[cur] + t) / rate())} / ${mmss(total / rate())}`;
function paint(i, t) { view.setTransform(cv.width / 1920, 0, 0, cv.height / 1080, 0, 0); drawTalk(view, SC, i, t, caps, spoken); }
function frame() { requestAnimationFrame(frame); sync(); const t = time(); paint(cur, t); segs.forEach((b, i) => b.style.transform = `scaleX(${i < cur ? 1 : i > cur ? 0 : t / SC[i].dur})`); $('clock').textContent = clock(t); showPrompt(t); }          // the next frame is asked for first, so one bad frame cannot stop the talk
const step = d => { const c = [0, ...Object.values(SC[cur].cues), SC[cur].dur], t = time(); if (d > 0) { const n = c.find(x => x > t + .05); n >= SC[cur].dur || n === undefined ? next() : go(cur, n); } else go(cur, c.filter(x => x < t - 1).pop() ?? 0); };

// ---- the prompter: a second window, only for the speaker; share the tab of the talk, not the screen
function openPrompt() {
  if (prompt && !prompt.w.closed) return prompt.w.focus();
  const w = open('', 'prompter', 'popup,width=900,height=640'); if (!w) return alert('Chrome blocked the prompter window. Allow pop-ups for this page, then press P.');
  const d = w.document; d.title = 'Prompter (do not share)'; d.body.replaceChildren(); d.body.style.cssText = 'margin:0;height:100vh;display:flex;flex-direction:column;background:#10151b;color:#e8edf2;font:400 30px/1.45 Fira Sans,Segoe UI,Helvetica,Arial,sans-serif';
  const el = css => { const e = d.createElement('div'); e.style.cssText = css; d.body.append(e); return e; }, head = el('padding:14px 28px;display:flex;justify-content:space-between;font-size:22px;color:#a5b1bd;border-bottom:1px solid #3a4652'), body = el('flex:1;overflow:hidden;padding:20px 28px 60px;position:relative');
  const name = d.createElement('span'), clk = d.createElement('span'); clk.style.fontVariantNumeric = 'tabular-nums'; head.append(name, clk); prompt = { w, d, name, clk, body, scene: -1, line: -1, rows: [] }; w.addEventListener('keydown', key);
}
function showPrompt(t) {
  const p = prompt; if (!p || p.w.closed) return;
  if (p.scene !== cur) { p.scene = cur; p.line = -1; const row = (s, css) => { const e = p.d.createElement('p'); e.textContent = s; e.style.cssText = 'margin:0 0 12px;' + css; p.body.append(e); return e; }; p.body.replaceChildren(); p.rows = SC[cur].caps.map(c => row(c[2], '')); if (SC[cur + 1]) row('Next: ' + SC[cur + 1].title, 'color:#a5b1bd;font-size:24px'); p.body.scrollTop = 0; p.name.textContent = `${cur + 1}/${SC.length}  ${SC[cur].title}`; }
  p.clk.textContent = (playing ? '' : 'Paused   ') + clock(t); const n = Math.max(0, SC[cur].caps.findLastIndex(c => t >= c[0] - .1));
  if (n !== p.line) { p.line = n; p.rows.forEach((e, i) => { e.style.color = i < n ? '#66727f' : i === n ? '#ffffff' : '#a5b1bd'; e.style.fontWeight = i === n ? 600 : 400; }); p.body.scrollTop = p.rows[n].offsetTop - p.body.clientHeight * .3; }
}

const wake = () => { document.body.classList.remove('idle'); clearTimeout(idle); idle = setTimeout(() => document.body.classList.add('idle'), 1800); };
addEventListener('mousemove', wake); addEventListener('resize', fit); addEventListener('pagehide', () => prompt && prompt.w.close());
const begin = on => { $('start').hidden = true; document.activeElement.blur(); voiceOn(on); go(cur, base, true); };
$('go').onclick = () => begin(true); $('self').onclick = () => { openPrompt(); begin(false); }; $('self').textContent = `We speak (${mmss(total / slow)}, no sound)`; $('go').textContent = `AI voice (${mmss(total)})`;
function key(e) {
  if (e.metaKey || e.ctrlKey || e.altKey) return;
  const waiting = !$('start').hidden, k = (/^Key[A-Z]$/.test(e.code) ? e.code.slice(3) : e.code === 'Space' ? ' ' : e.key).toLowerCase(); if (waiting && (k === ' ' || k === 'enter') && document.activeElement.tagName === 'BUTTON') return;       // the focused button gets it
  const f = { ' ': () => waiting ? begin(true) : go(cur, time(), !playing), arrowright: () => cur < SC.length - 1 && go(cur + 1), arrowleft: () => go(time() > 2 ? cur : Math.max(0, cur - 1)),
    arrowdown: () => step(1), arrowup: () => step(-1), m: () => voiceOn(!spoken), p: openPrompt, c: () => caps = !caps, f: () => document.fullscreenElement ? document.exitFullscreen() : document.documentElement.requestFullscreen() }[k];
  if (f) { e.preventDefault(); f(); }
}
addEventListener('keydown', key);
const q = clamp(+query.get('t') || 0, 0, total);     // ?t=123 starts at that second
if (q) { let i = SC.length - 1; while (before[i] > q) i--; base = Math.min(q - before[i], SC[i].dur); cur = i; }
fit(); document.fonts.load('400 20px Fira'); document.fonts.load('600 20px Fira'); document.fonts.ready.then(frame);
