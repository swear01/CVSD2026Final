// Clock, sound, speed, controls, keys and the prompter. The audio is the clock, also when it is muted.
// ?speed=0.8 sets the speed at the start, ?t=123 the second. Every frame is a pure function of (scene, time).
'use strict';
const $ = id => document.getElementById(id), SC = window.TIMING, cv = $('cv'), view = cv.getContext('2d'), query = new URLSearchParams(location.search);
const audio = SC.map(s => { const a = new Audio((window.AUDIO || {})[s.id] || `audio/${s.id}.mp3`); a.preload = 'auto'; return a; });
const total = SC.reduce((a, s) => a + s.dur, 0), before = SC.map((_, i) => SC.slice(0, i).reduce((a, s) => a + s.dur, 0));
const saved = { get: k => { try { return localStorage.getItem('talk-' + k); } catch { return null; } }, set: (k, v) => { try { localStorage.setItem('talk-' + k, v); } catch { /* no storage: not remembered */ } } };
const clean = v => v > 0 && v <= 1 ? +v : 1;
let cur = 0, base = 0, at0 = 0, playing = false, spoken = true, caps = saved.get('captions') !== 'off', speed = 1, volume = clean(saved.get('volume')), prompt = null;
const now = () => performance.now() / 1000, raw = () => base + (now() - at0) * speed, time = () => Math.min(playing ? raw() : base, SC[cur].dur);
const waiting = () => !$('start').hidden, atEnd = () => cur === SC.length - 1 && time() >= SC[cur].dur - .01;

function go(i, t = 0, play = playing) {
  audio.forEach((a, k) => { if (k !== i) a.pause(); });
  const was = playing; cur = i; base = t; at0 = now(); playing = play; const a = audio[i]; a.muted = !spoken; a.volume = volume; a.playbackRate = speed;
  if (Math.abs(a.currentTime - t) > .03 || a.ended) a.currentTime = t;
  if (play) a.play().catch(() => {}); else a.pause();        // if the audio fails, the clock still runs
  if (was !== play) stayAwake();
  show(); tellSystem();
}
const next = () => cur < SC.length - 1 ? go(cur + 1, 0) : go(cur, SC[cur].dur, false);
audio.forEach((a, i) => {
  a.addEventListener('ended', () => { if (playing && i === cur && cur < SC.length - 1) next(); });
  a.addEventListener('pause', () => { if (playing && !drag && i === cur && a.paused && !a.ended && a.currentTime < SC[i].dur - .3) go(cur, a.currentTime, false); });        // stopped from outside: a phone call, unplugged headphones
});
function sync() {                                            // follow the audio clock; small differences are ignored
  if (!playing) return; const a = audio[cur];
  if (!a.paused && a.readyState > 2 && Math.abs(a.currentTime - time()) > .08) { base = a.currentTime; at0 = now(); }
  if (raw() >= SC[cur].dur + .1) next();
}

// ---- actions, used by the buttons, the keys and the media keys
const locate = x => { x = clamp(x, 0, total); let i = SC.length - 1; while (before[i] > x) i--; return [i, Math.min(x - before[i], SC[i].dur)]; };
const place = () => before[cur] + time(), seekTo = (x, play) => go(...locate(x), play);
function toggle() { if (waiting()) return begin(); if (atEnd()) go(0, 0, true); else go(cur, time(), !playing); flash(ICON[playing ? 'play' : 'pause']); }
function skip(d) { seekTo(place() + d); flash(d > 0 ? ICON.fwd : ICON.back); }
function setVoice(on) { spoken = on; audio[cur].muted = !on; show(); }
function setVolume(v) { if (v > 0) { volume = v; saved.set('volume', v); audio[cur].volume = v; } setVoice(v > 0); }
function setSpeed(x) { const t = time(); speed = clamp(Math.round(x * 20) / 20, .5, 2); go(cur, t); }
function setCaps(on) { caps = on; saved.set('captions', on ? 'on' : 'off'); show(); }
const isFull = () => document.fullscreenElement || document.webkitFullscreenElement;
function fullScreen() {
  const d = document, e = d.documentElement; if (isFull()) return (d.exitFullscreen || d.webkitExitFullscreen).call(d);
  const f = e.requestFullscreen || e.webkitRequestFullscreen; if (f) Promise.resolve(f.call(e)).then(() => screen.orientation?.lock?.('landscape')).catch(() => {});        // phones turn the picture; computers refuse, which is fine
}
function copyLink() { navigator.clipboard.writeText(`${location.origin}${location.pathname}?t=${Math.floor(place())}`).then(() => flash('Link copied'), () => flash('Copy failed')); }
let lock = null;                                             // the screen stays on while the talk plays
async function stayAwake() { try { if (playing && !lock && document.visibilityState === 'visible') { const l = lock = await navigator.wakeLock.request('screen'); l.addEventListener('release', () => { if (lock === l) lock = null; }); if (!playing) l.release(); } else if (!playing && lock) lock.release(); } catch { lock = null; } }
document.addEventListener('visibilitychange', stayAwake);
function tellSystem() {                                      // media keys, headphones, lock screen
  const m = navigator.mediaSession; if (!m || !window.MediaMetadata || waiting()) return; m.playbackState = playing ? 'playing' : 'paused';
  if (m.metadata?.title !== SC[cur].title) m.metadata = new MediaMetadata({ title: SC[cur].title, artist: document.title });
  try { m.setPositionState({ duration: total, position: Math.min(place(), total), playbackRate: speed }); } catch { /* not supported */ }
}
Object.entries({ play: () => playing || toggle(), pause: () => playing && toggle(), seekbackward: () => skip(-10), seekforward: () => skip(10), previoustrack: () => go(Math.max(0, cur - 1)), nexttrack: () => cur < SC.length - 1 && go(cur + 1), seekto: e => seekTo(e.seekTime) })
  .forEach(([k, f]) => { try { navigator.mediaSession.setActionHandler(k, e => waiting() ? k === 'play' && begin() : f(e)); } catch { /* not supported */ } });

// ---- the bar. The segments of the talk: every scene, cut at its cues. The keys left and right go to the start of a segment.
const mmss = t => `${Math.floor(t / 60)}:${String(Math.floor(t % 60)).padStart(2, '0')}`, clock = t => `${mmss((before[cur] + t) / speed)} / ${mmss(total / speed)}`;
const svg = s => `<svg viewBox="0 0 24 24" aria-hidden="true">${s}</svg>`, path = d => svg(`<path d="${d}"/>`), TURN = 'M12 5V1L7 6l5 5V7a6 6 0 1 1-6 6H4a8 8 0 1 0 8-8z', TEN = '<text x="12" y="15.6" font-size="7.4" text-anchor="middle">10</text>', HORN = 'M3 9v6h4l5 5V4L7 9z';
const ICON = { play: path('M8 5v14l11-7z'), pause: path('M6 5h4v14H6zM14 5h4v14h-4z'), again: path(TURN), back: svg(`<path d="${TURN}"/>${TEN}`), fwd: svg(`<path d="${TURN}" transform="matrix(-1 0 0 1 24 0)"/>${TEN}`),
  loud: path(HORN + 'M16.5 12A4.5 4.5 0 0 0 14 7.97v8.05A4.5 4.5 0 0 0 16.5 12zM14 3.23v2.06a7 7 0 0 1 0 13.42v2.06a9 9 0 0 0 0-17.54z'), mute: path(HORN + 'M15 9.4 16.4 8 19 10.6 21.6 8 23 9.4 20.4 12 23 14.6 21.6 16 19 13.4 16.4 16 15 14.6 17.6 12z'),
  cc: svg('<rect x="2.9" y="4.9" width="18.2" height="14.2" fill="none" stroke="currentColor" stroke-width="1.8"/><text x="12" y="15.3" font-size="8.6" text-anchor="middle">CC</text>'), list: path('M4 6h2v2H4zM8 6h12v2H8zM4 11h2v2H4zM8 11h12v2H8zM4 16h2v2H4zM8 16h12v2H8z'),
  link: path('M3.9 12A3.1 3.1 0 0 1 7 8.9h4V7H7a5 5 0 0 0 0 10h4v-1.9H7A3.1 3.1 0 0 1 3.9 12zM8 13h8v-2H8zM17 7h-4v1.9h4a3.1 3.1 0 0 1 0 6.2h-4V17h4a5 5 0 0 0 0-10z'), help: svg('<text x="12" y="18" font-size="17" text-anchor="middle">?</text>'),
  full: path('M7 14H5v5h5v-2H7zM5 10h2V7h3V5H5zM17 17h-3v2h5v-5h-2zM14 5v2h3v3h2V5z'), small: path('M5 16h3v3h2v-5H5zM8 8H5v2h5V5H8zM14 19h2v-3h3v-2h-5zM16 8V5h-2v5h5V8z') };
const dress = (id, icon, name, on) => { const e = $(id); if (e.dataset.icon !== icon) { e.dataset.icon = icon; e.innerHTML = ICON[icon]; } e.title = name; e.setAttribute('aria-label', name); if (on !== undefined) e.setAttribute('aria-pressed', on); };
function show() {                                            // everything on the controls that is not the time
  const all = (q, f) => document.querySelectorAll(q).forEach(f); all('.rate', e => e.textContent = speed.toFixed(2) + '×'); all('.voice', e => e.textContent = spoken ? 'Voice on' : 'Voice off'); $('go').lastChild.textContent = mmss(total / speed);
  const end = !playing && atEnd(); dress('play', playing ? 'pause' : end ? 'again' : 'play', playing ? 'Pause (Space)' : end ? 'Play again (Space)' : 'Play (Space)');
  dress('back', 'back', 'Back 10 seconds (J)'); dress('fwd', 'fwd', 'Forward 10 seconds (L)'); dress('mute', spoken ? 'loud' : 'mute', spoken ? 'Mute (M)' : 'Sound on (M)'); $('vol').value = spoken ? volume : 0; $('vol').style.setProperty('--v', $('vol').value * 100 + '%');
  dress('cc', 'cc', 'Captions (C)', caps); dress('list', 'list', 'Chapters'); dress('link', 'link', 'Copy a link to this moment'); dress('help', 'help', 'Keys (?)'); dress('full', isFull() ? 'small' : 'full', isFull() ? 'Leave full screen (F)' : 'Full screen (F)');
}
let lift = 0;                                                // in picture units: what the bar covers of the bottom
function fit() { const [k, w, h] = fitStart(), d = Math.min(2, devicePixelRatio || 1); cv.style.width = w + 'px'; cv.style.height = h + 'px'; cv.width = Math.round(1920 * k * d); cv.height = Math.round(1080 * k * d); lift = Math.max(0, 1080 - ((innerHeight - 84) - (innerHeight - h) / 2) / k - 24); }
const PARTS = SC.flatMap((s, i) => { const c = [0, ...Object.values(s.cues).filter(x => x > .5).sort((a, b) => a - b)]; return c.map((t, k) => ({ i, k, t, end: c[k + 1] ?? s.dur })); });
const segs = PARTS.map(p => { const e = document.createElement('i'), b = document.createElement('b'); e.style.flex = p.end - p.t; if (p.i && !p.k) e.className = 'scene'; e.append(b); $('seek').append(e); return b; });
const step = d => { const t = time(), k = PARTS.findLastIndex(p => p.i < cur || p.i === cur && p.t <= t + .05); if (d > 0) PARTS[k + 1] ? go(PARTS[k + 1].i, PARTS[k + 1].t) : next(); else { const p = PARTS[t - PARTS[k].t > 1 ? k : Math.max(0, k - 1)]; go(p.i, p.t); } };

// drag or click anywhere on the bar; a small picture shows the moment under the pointer
let drag = null, over = null, shown = null;
const under = x => { const n = PARTS.findLastIndex((_, k) => segs[k].parentNode.getBoundingClientRect().left <= x), p = PARTS[Math.max(0, n)], r = segs[Math.max(0, n)].parentNode.getBoundingClientRect(); return [p.i, lerp(p.t, p.end, clamp((x - r.left) / r.width))]; };
const seek = $('seek'), mini = $('mini').getContext('2d');
seek.addEventListener('pointerdown', e => { if (e.button) return; seek.setPointerCapture(e.pointerId); drag = { was: playing }; over = e.clientX; go(...under(over), false); });
seek.addEventListener('pointermove', e => { over = e.clientX; if (drag) go(...under(over), false); });
const drop = e => { if (drag) { const w = drag.was; drag = null; go(cur, base, w); wake(); } if (e.pointerType !== 'mouse') over = null; };
seek.addEventListener('pointerup', drop); seek.addEventListener('pointercancel', drop); seek.addEventListener('pointerleave', () => { if (!drag) over = null; });
function preview() {
  const on = over !== null && !document.body.classList.contains('idle'); $('peek').hidden = !on; if (!on) { shown = null; return; }
  const [i, t] = under(over), id = `${i} ${t.toFixed(1)} ${speed}`; if (id === shown) return; shown = id;
  mini.setTransform($('mini').width / 1920, 0, 0, $('mini').height / 1080, 0, 0); drawTalk(mini, SC, i, t, false, spoken); $('when').textContent = `${mmss((before[i] + t) / speed)}  ${SC[i].title}`;
  const w = $('peek').offsetWidth; $('peek').style.left = clamp(over - w / 2, 8, innerWidth - w - 8) + 'px';
}
function paint(i, t) { view.setTransform(cv.width / 1920, 0, 0, cv.height / 1080, 0, 0); const on = !waiting(); drawTalk(view, SC, on ? i : 0, on ? t : 0, caps && on, spoken, document.body.classList.contains('idle') ? 0 : lift); }       // the start page is always the first frame, with ?t= too
function frame() {                                           // the next frame is asked for first, so one bad frame cannot stop the talk
  requestAnimationFrame(frame); sync(); const t = time(); paint(cur, t);
  segs.forEach((b, n) => { const p = PARTS[n]; b.style.transform = `scaleX(${p.i < cur ? 1 : p.i > cur ? 0 : clamp((t - p.t) / (p.end - p.t))})`; });
  const c = clock(t); if ($('clock').textContent !== c) { $('clock').textContent = c; seek.setAttribute('aria-valuenow', Math.round(place())); seek.setAttribute('aria-valuetext', `${c}, ${SC[cur].title}`); }
  if ($('name').textContent !== SC[cur].title) { $('name').textContent = SC[cur].title; if (menu === 'list') openMenu('list'); }
  document.body.classList.toggle('idle', now() > until && !held()); preview(); showPrompt(t);
}

// ---- menus: speed, chapters, keys
const KEYS = [['Space  K', 'play, pause'], ['←  →', 'segment'], ['↑  ↓', 'chapter'], ['J  L', '10 seconds back, forward'], ['0 … 9', '0% … 90% of the talk'], ['Home  End', 'start, end'], ['−  +', 'speed'], ['M', 'sound'], ['C', 'captions'], ['F', 'full screen'], ['P', 'prompter for the speaker'], ['?', 'this list']];
let menu = null;
function openMenu(kind, focus) {
  const m = $('menu'), item = (a, b, on, f) => { const e = document.createElement(f ? 'button' : 'div'), x = document.createElement('span'); x.textContent = a; e.append(x, b); if (on) e.setAttribute('aria-current', 'true'); if (f) e.onclick = f; return e; };
  const top = menu === kind ? m.scrollTop : 0; menu = kind; m.hidden = !kind; ['rate', 'list', 'help'].forEach(id => $(id).setAttribute('aria-expanded', id === kind)); if (!kind) return;
  m.replaceChildren(...kind === 'rate' ? [.5, .75, 1, 1.25, 1.5, 1.75, 2].map(x => item(x.toFixed(2) + '×', '', x === speed, () => { setSpeed(x); openMenu(null); }))
    : kind === 'list' ? SC.map((s, i) => item(mmss(before[i] / speed), s.title, i === cur, () => { go(i); openMenu(null); })) : KEYS.map(k => item(...k)));
  const at = m.querySelector('[aria-current]'); if (top) m.scrollTop = top; else if (at) m.scrollTop = at.offsetTop - m.clientHeight / 2; if (focus) (at || m.firstChild).focus();
}
['rate', 'list', 'help'].forEach(id => $(id).onclick = e => openMenu(menu === id ? null : id, !e.detail));

let flashing; function flash(html) { const f = $('flash'); f.innerHTML = html; f.className = ''; void f.offsetWidth; f.className = 'on'; clearTimeout(flashing); flashing = setTimeout(() => f.className = '', 700); }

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

// ---- pointer: the controls come with the mouse or a tap, and stay while they are in use or the talk is paused
const stage = e => !waiting() && !e.composedPath().some(x => x === $('bar') || x === $('start'));        // the picture and the empty space around it; not closest(): a clicked icon may be replaced by now
let until = 0, tapped = -1e3, kind = 'mouse';
const wake = () => until = now() + 2.5, held = () => waiting() || drag || menu || !playing && !atEnd() || kind === 'mouse' && $('bar').matches(':hover');
addEventListener('pointerdown', e => { kind = e.pointerType; if (!stage(e)) wake(); }, true);
addEventListener('pointermove', e => { kind = e.pointerType; if (kind === 'mouse') wake(); });
document.documentElement.addEventListener('mouseleave', () => until = 0);
document.body.addEventListener('click', e => {
  if (!stage(e) || !e.detail) return; if (menu) return openMenu(null); if (kind === 'mouse') return atEnd() || toggle();
  const side = e.clientX < innerWidth / 3 ? -1 : e.clientX > innerWidth * 2 / 3 ? 1 : 0, twice = e.timeStamp - tapped < 350; tapped = e.timeStamp;        // touch: a tap shows or hides the controls, two taps at a side jump
  if (twice && side) { skip(10 * side); wake(); } else if (document.body.classList.contains('idle')) wake(); else until = 0;
});
document.body.addEventListener('dblclick', e => { if (stage(e) && kind === 'mouse') fullScreen(); });        // its two clicks have cancelled each other
addEventListener('resize', fit); addEventListener('pagehide', () => prompt && prompt.w.close());
['fullscreenchange', 'webkitfullscreenchange'].forEach(k => document.addEventListener(k, show));
function begin() {
  $('start').hidden = true; if (matchMedia('(pointer: coarse)').matches) audio.forEach((a, k) => { if (k !== cur) { a.muted = true; a.play().then(() => { if (k !== cur) a.pause(); }, () => {}); } });        // phones let only sounds play that a tap has started once
  until = 0; go(cur, base, true); show();
}
$('go').onclick = begin; $('play').onclick = toggle; $('back').onclick = () => skip(-10); $('fwd').onclick = () => skip(10); $('mute').onclick = () => setVoice(!spoken); $('vol').oninput = e => setVolume(+e.target.value); $('cc').onclick = () => setCaps(!caps); $('link').onclick = copyLink; $('full').onclick = fullScreen;
document.querySelector('.slower').onclick = () => setSpeed(speed - .05); document.querySelector('.faster').onclick = () => setSpeed(speed + .05); document.querySelector('#start .rate').onclick = () => setSpeed(1); document.querySelector('.voice').onclick = () => setVoice(!spoken);
addEventListener('click', e => { if (e.detail) document.activeElement.blur(); });      // so that Space does not press the same button again; with Tab and Enter the focus stays
function key(e) {
  if (e.metaKey || e.ctrlKey || e.altKey) return;
  const k = (/^Key[A-Z]$/.test(e.code) ? e.code.slice(3) : e.code === 'Space' ? ' ' : e.key).toLowerCase(), el = e.view === window ? document.activeElement : null; if (el?.tagName === 'BUTTON' && (k === ' ' || k === 'enter')) return;       // the focused button gets it
  if (waiting() && !' mcfp-+='.includes(k)) return;        // the start page stays where it is
  if (el === $('vol') && /^(arrow|home|end|page)/.test(k)) return;
  if (el && $('menu').contains(el) && /^arrow(up|down)$/.test(k)) { e.preventDefault(); return (k === 'arrowup' ? el.previousSibling : el.nextSibling)?.focus(); }
  if (el === seek && /^arrow(left|right)$/.test(k)) { e.preventDefault(); wake(); return seekTo(place() + (k === 'arrowleft' ? -5 : 5)); }
  if (/^[0-9]$/.test(k)) { e.preventDefault(); return seekTo(total * k / 10); }
  const f = { ' ': toggle, k: toggle, j: () => skip(-10), l: () => skip(10), arrowright: () => step(1), arrowleft: () => step(-1), pagedown: () => step(1), pageup: () => step(-1), home: () => go(0), end: () => go(SC.length - 1, SC.at(-1).dur, false),
    arrowdown: () => cur < SC.length - 1 && go(cur + 1), arrowup: () => go(time() > 2 ? cur : Math.max(0, cur - 1)), m: () => setVoice(!spoken), '-': () => setSpeed(speed - .05), '+': () => setSpeed(speed + .05), '=': () => setSpeed(speed + .05), '<': () => setSpeed(speed - .25), '>': () => setSpeed(speed + .25),
    p: openPrompt, c: () => setCaps(!caps), f: fullScreen, '?': () => openMenu(menu === 'help' ? null : 'help'), escape: () => { const b = menu; if (b) { const inside = $('menu').contains(el); openMenu(null); if (inside) $(b).focus(); } } }[k];
  if (f) { e.preventDefault(); f(); }
}
addEventListener('keydown', key);
[cur, base] = locate(+query.get('t') || 0);                  // ?t=123 starts at that second
audio[0].volume = .5; if (audio[0].volume !== .5) $('vol').hidden = true;        // iPhones have only the volume keys
$('full').hidden = !(document.fullscreenEnabled || document.webkitFullscreenEnabled); $('link').hidden = !navigator.clipboard || location.protocol === 'file:'; seek.setAttribute('aria-valuemax', Math.round(total));
fit(); setSpeed(+query.get('speed') || 1); $('go').firstChild.textContent = 'Start'; $('go').disabled = false; document.fonts.load('400 20px Fira'); document.fonts.load('600 20px Fira'); document.fonts.ready.then(frame);
