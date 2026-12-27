// Clock, sound and keys. The audio is the clock; every frame is a pure function of (scene, time), so seeking is free.
'use strict';
const $ = id => document.getElementById(id), SC = window.TIMING, cv = $('cv'), view = cv.getContext('2d');
const audio = SC.map(s => { const a = new Audio(`audio/${s.id}.mp3`); a.preload = 'auto'; return a; });
const total = SC.reduce((a, s) => a + s.dur, 0), before = SC.map((_, i) => SC.slice(0, i).reduce((a, s) => a + s.dur, 0));
let cur = 0, base = 0, at0 = 0, playing = false, caps = true, idle;
const now = () => performance.now() / 1000;
const time = () => Math.min(playing ? base + now() - at0 : base, SC[cur].dur);
function go(i, t = 0, play = playing) {
  audio.forEach((a, k) => { if (k !== i) a.pause(); });
  cur = i; base = t; at0 = now(); playing = play; const a = audio[i];
  if (Math.abs(a.currentTime - t) > .03 || a.ended) a.currentTime = t;
  if (play) a.play().catch(() => {}); else a.pause();        // without sound the clock below still runs
}
const next = () => cur < SC.length - 1 ? go(cur + 1, 0) : go(cur, SC[cur].dur, false);
audio.forEach((a, i) => a.addEventListener('ended', () => { if (playing && i === cur && cur < SC.length - 1) next(); }));
function sync() {                                            // follow the audio clock; small differences are ignored
  const a = audio[cur]; if (!playing) return;
  if (!a.paused && a.readyState > 2 && Math.abs(a.currentTime - time()) > .08) { base = a.currentTime; at0 = now(); }
  if (base + now() - at0 >= SC[cur].dur + .1) next();
}
function fit() { const k = Math.min(innerWidth / 1920, innerHeight / 1080), d = Math.min(2, devicePixelRatio || 1); cv.style.width = 1920 * k + 'px'; cv.style.height = 1080 * k + 'px'; cv.width = Math.round(1920 * k * d); cv.height = Math.round(1080 * k * d); }
const segs = SC.map((s, i) => { const e = document.createElement('i'), b = document.createElement('b'); e.style.flex = s.dur; e.title = s.title; e.append(b); $('bar').insertBefore(e, $('clock')); e.onclick = v => { const r = e.getBoundingClientRect(); go(i, (v.clientX - r.left) / r.width * s.dur); }; return b; });
const mmss = t => `${Math.floor(t / 60)}:${String(Math.floor(t % 60)).padStart(2, '0')}`;
function paint(i, t) { view.setTransform(cv.width / 1920, 0, 0, cv.height / 1080, 0, 0); drawTalk(view, SC, i, t, caps); }
function frame() { requestAnimationFrame(frame); sync(); const t = time(); paint(cur, t); segs.forEach((b, i) => b.style.transform = `scaleX(${i < cur ? 1 : i > cur ? 0 : t / SC[i].dur})`); $('clock').textContent = `${mmss(before[cur] + t)} / ${mmss(total)}`; }          // the next frame is asked for first, so one bad frame cannot stop the talk
const step = d => { const c = [0, ...Object.values(SC[cur].cues), SC[cur].dur], t = time(); if (d > 0) { const n = c.find(x => x > t + .05); n >= SC[cur].dur || n === undefined ? next() : go(cur, n); } else go(cur, c.filter(x => x < t - 1).pop() ?? 0); };
const wake = () => { document.body.classList.remove('idle'); clearTimeout(idle); idle = setTimeout(() => document.body.classList.add('idle'), 1800); };
addEventListener('mousemove', wake); addEventListener('resize', fit);
const begin = () => { $('start').hidden = true; $('go').blur(); go(cur, base, true); };
$('go').onclick = begin;
addEventListener('keydown', e => {
  if (e.metaKey || e.ctrlKey || e.altKey) return;
  const k = e.key.toLowerCase(), f = { ' ': () => $('start').hidden ? go(cur, time(), !playing) : begin(), arrowright: () => cur < SC.length - 1 && go(cur + 1), arrowleft: () => go(time() > 2 ? cur : Math.max(0, cur - 1)),
    arrowdown: () => step(1), arrowup: () => step(-1), m: () => audio.forEach(a => a.muted = !a.muted), c: () => caps = !caps, f: () => document.fullscreenElement ? document.exitFullscreen() : document.documentElement.requestFullscreen() }[k];
  if (f) { e.preventDefault(); f(); }
});
const q = clamp(+new URLSearchParams(location.search).get('t') || 0, 0, total);     // ?t=123 starts at that second
if (q) { let i = SC.length - 1; while (before[i] > q) i--; base = Math.min(q - before[i], SC[i].dur); cur = i; }
fit(); document.fonts.load('400 20px Fira'); document.fonts.load('600 20px Fira'); document.fonts.ready.then(frame);
