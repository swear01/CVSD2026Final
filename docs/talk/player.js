// Clock, sound, speed, controls, keys and the prompter. The sound is the clock, also when it is muted.
// ?speed=0.8 sets the speed at the start, ?t=123 the second. Every frame is a pure function of (scene, time).
// All times are seconds of the narration, at every speed; only the length on the start page depends on the speed.
'use strict';
const $ = id => document.getElementById(id), SC = window.TIMING, cv = $('cv'), view = cv.getContext('2d'), query = new URLSearchParams(location.search);
const total = SC.reduce((a, s) => a + s.dur, 0), before = SC.map((_, i) => SC.slice(0, i).reduce((a, s) => a + s.dur, 0)), LAST_SCENE = SC.length - 1;
const saved = { get: k => { try { return localStorage.getItem('talk-' + k); } catch { return null; } }, set: (k, v) => { try { localStorage.setItem('talk-' + k, v); } catch { /* no storage: not remembered */ } } };
let cur = 0, base = 0, at0 = 0, playing = false, spoken = true, caps = saved.get('captions') !== 'off', letters = saved.get('letters') !== 'off', speed = 1, volume = Math.min(Math.abs(+saved.get('volume')) || 1, 1), prompt = null;
let running = false, silent = false, drag = null, asked = 0;        // running: the clock goes; silent: go on without the sound; drag: a finger or the mouse holds the bar
const now = () => performance.now() / 1000, raw = () => base + (running ? (now() - at0) * speed : 0), time = () => Math.min(raw(), SC[cur].dur);
const waiting = () => !$('start').hidden, atEnd = () => cur === LAST_SCENE && time() >= SC[cur].dur - .01;

// ---- the sound: one element for all scenes, because phones allow sound only to an element that a tap has started
const sound = new Audio(), files = {}; let loaded = -1, wanted = 0;
function file(i) {                                           // from the data in the page, or from the folder audio/
  const id = SC[i].id, d = (window.AUDIO || {})[id]; if (!d) return `audio/${id}.mp3`;
  return files[id] ??= URL.createObjectURL(new Blob([Uint8Array.from(atob(d.slice(d.indexOf(',') + 1)), x => x.charCodeAt(0))], { type: 'audio/mpeg' }));
}
function cueSound(t) {                                       // the sound of this scene, at t
  if (loaded !== cur) { loaded = cur; sound.src = file(cur); } wanted = t;
  sound.muted = !spoken; sound.volume = volume; sound.defaultPlaybackRate = sound.playbackRate = speed;
  if (Math.abs(sound.currentTime - t) > .03 || sound.ended) sound.currentTime = t;
}
sound.addEventListener('loadedmetadata', () => { if (Math.abs(sound.currentTime - wanted) > .1) sound.currentTime = wanted; });
sound.addEventListener('ended', () => { if (playing && loaded === cur && sound.ended) next(); });
sound.addEventListener('pause', () => { if (playing && !silent && sound.paused && !sound.ended) go(cur, sound.currentTime, false); });        // stopped from outside: a phone call, unplugged headphones
sound.addEventListener('error', () => { if (playing && !silent && loaded === cur) noSound(); });

function go(i, t = 0, play = playing) {
  drag = null; cur = i; base = Math.min(t, SC[i].dur); at0 = now(); playing = play; asked++; $('alarm').hidden = true;
  if (silent || !play) { running = play; sound.pause(); if (!silent && !play && loaded === i) cueSound(base); }
  else { running = false; cueSound(base); const n = asked; sound.play().catch(e => { if (n === asked && playing && e.name !== 'AbortError') noSound(); }); }        // the clock starts with the sound, see sync
  stayAwake(); show(); tellSystem();
}
const next = () => cur < LAST_SCENE ? go(cur + 1, 0) : go(cur, SC[cur].dur, false);
function sync() {                                            // follow the sound; while it loads or seeks, the clock waits
  if (!playing) return;
  if (!silent) {
    const ok = !sound.paused && !sound.seeking && sound.readyState > 2 && loaded === cur;
    if (!ok) { base = time(); running = false; } else if (!running || Math.abs(sound.currentTime - raw()) > .08) { base = sound.currentTime; at0 = now(); running = true; }        // small differences are ignored
    if (sound.ended) return next();
  }
  if (raw() >= SC[cur].dur + .1) next();
}
function noSound() { go(cur, time(), false); $('alarm').hidden = false; loaded = -1; wake(); setTimeout(() => $('retry').focus()); }
function withoutSound() { silent = true; spoken = false; go(cur, time(), true); }

// ---- actions, used by the buttons, the keys and the media keys
const locate = x => { x = clamp(x, 0, total); let i = LAST_SCENE; while (before[i] > x) i--; return [i, Math.min(x - before[i], SC[i].dur)]; };
const place = () => before[cur] + time(), seekTo = (x, play) => go(...locate(x), play);
function play() { if (waiting()) begin(); else if (drag) drag.play = true; else if (!playing) atEnd() ? go(0, 0, true) : go(cur, time(), true); }
function pause() { if (drag) drag.play = false; else if (playing) go(cur, time(), false); }
function toggle() { if (waiting()) return begin(); const on = !(drag ? drag.play : playing); (on ? play : pause)(); flash(on ? 'play' : 'pause'); }
function skip(d) { seekTo(place() + d); flash(d > 0 ? 'fwd' : 'back'); }
function setVoice(on) { if (!on && !$('alarm').hidden) return withoutSound(); spoken = on; sound.muted = !on; if (on && silent) { silent = false; loaded = -1; if (playing) go(cur, time()); } show(); }
function setVolume(v) { if (v > 0) { volume = v; saved.set('volume', v); sound.volume = v; } if (v > 0 !== spoken) setVoice(v > 0); else show(); }
function setSpeed(x) { const t = time(); speed = clamp(Math.round(x * 20) / 20, .5, 2); base = t; at0 = now(); sound.defaultPlaybackRate = sound.playbackRate = speed; show(); tellSystem(); if (menu === 'rate') openMenu('rate', $('menu').contains(document.activeElement)); }
function setCaps(on) { caps = on; saved.set('captions', on ? 'on' : 'off'); show(); }
function setLetters(on) { letters = on; saved.set('letters', on ? 'on' : 'off'); }
const isFull = () => document.fullscreenElement || document.webkitFullscreenElement;
function fullScreen() {
  const d = document, e = d.documentElement; if (isFull()) return (d.exitFullscreen || d.webkitExitFullscreen).call(d);
  const f = e.requestFullscreen || e.webkitRequestFullscreen; if (f) Promise.resolve(f.call(e)).then(() => screen.orientation?.lock?.('landscape')).catch(() => {});        // phones turn the picture; computers refuse, which is fine
}
const canLink = navigator.clipboard && location.protocol !== 'file:';
function copyLink() { navigator.clipboard.writeText(`${location.origin}${location.pathname}?t=${Math.floor(place())}`).then(() => flash('', 'Link copied'), () => flash('', 'Copy failed')); }
let lock = null, asking = false;                             // the screen stays on while the talk plays
async function stayAwake() {
  if (asking || !navigator.wakeLock) return; asking = true;
  try {
    for (;;) {
      const want = playing && document.visibilityState === 'visible';
      if (want && !lock) { const l = lock = await navigator.wakeLock.request('screen'); l.addEventListener('release', () => { if (lock === l) lock = null; }); }
      else if (!want && lock) { const l = lock; lock = null; await l.release(); } else break;
    }
  } catch { /* refused, for example with an empty battery */ }
  asking = false;
}
document.addEventListener('visibilitychange', stayAwake);
function tellSystem() {                                      // media keys, headphones, lock screen
  const m = navigator.mediaSession; if (!m || !window.MediaMetadata || waiting()) return; m.playbackState = playing ? 'playing' : 'paused';
  if (m.metadata?.title !== SC[cur].title) m.metadata = new MediaMetadata({ title: SC[cur].title, artist: document.title });
  try { m.setPositionState({ duration: total, position: Math.min(place(), total), playbackRate: speed }); } catch { /* not supported */ }
}
Object.entries({ play, pause, seekbackward: e => skip(-(e?.seekOffset || 10)), seekforward: e => skip(e?.seekOffset || 10), previoustrack: () => go(Math.max(0, cur - 1)), nexttrack: () => cur < LAST_SCENE && go(cur + 1), seekto: e => seekTo(e.seekTime) })
  .forEach(([k, f]) => { try { navigator.mediaSession.setActionHandler(k, e => waiting() ? k === 'play' && begin() : f(e)); } catch { /* not supported */ } });

// ---- the bar
const mmss = t => `${Math.floor(t / 60)}:${String(Math.floor(t % 60)).padStart(2, '0')}`, words = t => { const m = Math.floor(t / 60), s = Math.floor(t % 60), n = (k, w) => `${k} ${w}${k === 1 ? '' : 's'}`; return m ? `${n(m, 'minute')} ${n(s, 'second')}` : n(s, 'second'); }, clock = t => `${mmss(before[cur] + t)} / ${mmss(total)}`;
const icon = k => `<svg viewBox="0 0 24 24" aria-hidden="true">${window.ICONS[k]}</svg>`;
const dress = (id, k, name, on) => { const e = $(id); if (e.dataset.icon !== k) { e.dataset.icon = k; e.innerHTML = icon(k); } e.title = name; e.setAttribute('aria-label', name); if (on !== undefined) e.setAttribute('aria-pressed', on); };
function show() {                                            // everything on the controls that is not the time
  const all = (q, f) => document.querySelectorAll(q).forEach(f); all('.rate', e => e.textContent = speed.toFixed(2) + '×'); all('.voice', e => e.textContent = spoken ? 'Voice on' : 'Voice off'); $('go').lastChild.textContent = mmss(total / speed);
  const end = !playing && atEnd(); dress('play', playing ? 'pause' : end ? 'again' : 'play', playing ? 'Pause (Space)' : end ? 'Play again (Space)' : 'Play (Space)');
  dress('back', 'back', 'Back 10 seconds (J)'); dress('fwd', 'fwd', 'Forward 10 seconds (L)'); dress('mute', spoken ? 'loud' : 'mute', spoken ? 'Mute (M)' : 'Sound on (M)'); $('vol').value = spoken ? volume : 0; $('vol').style.setProperty('--v', $('vol').value * 100 + '%');
  dress('cc', 'cc', 'Captions (C)', caps); dress('list', 'list', 'Chapters'); dress('link', 'link', 'Copy a link to this moment'); dress('help', 'help', 'Keys (?)'); dress('more', 'more', 'More'); dress('full', isFull() ? 'small' : 'full', isFull() ? 'Leave full screen (F)' : 'Full screen (F)');
}
let lift = 0, tiny = false, high = 0;                        // lift: what the bar covers of the picture, in picture units; tiny: captions are normal text, not part of the picture
function fit() {
  const [k, w, h] = fitStart(), d = Math.min(2, devicePixelRatio || 1); cv.style.width = w + 'px'; cv.style.height = h + 'px'; cv.width = Math.round(1920 * k * d); cv.height = Math.round(1080 * k * d); tiny = k < .5;
  high = $('bar').offsetHeight - 16; document.body.style.setProperty('--bar', high + 'px'); const under = (innerHeight - h) / 2; lift = Math.max(0, (high - under) / k - 24);
  const c = $('cap').style, room = under > 110; c.top = room ? innerHeight - under + 12 + 'px' : ''; c.bottom = room ? '' : '10px'; $('cap').className = room ? '' : 'over';
}
// The segments of the talk: every scene, cut at its cues. The keys left and right go to the start of a segment.
const PARTS = SC.flatMap((s, i) => { const c = [0, ...Object.values(s.cues).filter(x => x > .5).sort((a, b) => a - b)]; return c.map((t, k) => ({ i, k, t, end: c[k + 1] ?? s.dur })); });
PARTS.slice(1).forEach(p => { const e = document.createElement('i'); e.className = p.k ? '' : 'scene'; e.style.left = (before[p.i] + p.t) / total * 100 + '%'; $('track').append(e); });
const step = d => { const t = time(), k = PARTS.findLastIndex(p => p.i < cur || p.i === cur && p.t <= t + .05); if (d > 0) PARTS[k + 1] ? go(PARTS[k + 1].i, PARTS[k + 1].t) : next(); else { const p = PARTS[t - PARTS[k].t > 1 ? k : Math.max(0, k - 1)]; go(p.i, p.t); } };

// click or drag anywhere on the bar; a small picture shows the moment under the pointer
let over = null, shown = null;
const seek = $('seek'), mini = $('mini').getContext('2d'), under = x => { const r = $('track').getBoundingClientRect(); return clamp((x - r.left) / r.width) * total; };
const hold = x => { over = x; [cur, base] = locate(under(x)); running = false; };
seek.addEventListener('pointerdown', e => { if (e.button || drag) return; const was = playing; go(cur, time(), false); try { seek.setPointerCapture(e.pointerId); } catch { /* already released */ } drag = { id: e.pointerId, play: was }; hold(e.clientX); });
seek.addEventListener('pointermove', e => { if (!drag) over = e.clientX; else if (e.pointerId === drag.id) hold(e.clientX); });
const drop = e => { if (drag && e.pointerId === drag.id) { go(cur, base, drag.play); wake(); } if (!drag && e.pointerType !== 'mouse') over = null; };
['pointerup', 'pointercancel', 'lostpointercapture'].forEach(k => seek.addEventListener(k, drop)); seek.addEventListener('pointerleave', () => { if (!drag) over = null; });
function preview() {
  const on = over !== null && !document.body.classList.contains('idle'); $('peek').hidden = !on; if (!on) { shown = null; return; }
  const x = under(over), [i, t] = locate(x), id = x.toFixed(1); if (id === shown) return; shown = id;
  mini.setTransform($('mini').width / 1920, 0, 0, $('mini').height / 1080, 0, 0); drawTalk(mini, SC, i, t, { still: true, spoken }); $('when').textContent = `${mmss(x)}  ${SC[i].title}`;
  const w = $('peek').offsetWidth; $('peek').style.left = clamp(over - w / 2, 8, innerWidth - w - 8) - seek.getBoundingClientRect().left + 'px';
}
function paint(i, t) {                                       // the start page is always the first frame, with ?t= too
  view.setTransform(cv.width / 1920, 0, 0, cv.height / 1080, 0, 0); const on = !waiting(), idle = document.body.classList.contains('idle');
  drawTalk(view, SC, on ? i : 0, on ? t : 0, { caps: caps && on && !tiny, spoken, lift: idle ? 0 : lift, still: !playing });
  const s = caps && on && tiny ? caption(SC[i], t) : ''; if ($('cap').textContent !== s) $('cap').textContent = s;
}
let said = '';
function frame() {                                           // the next frame is asked for first, so one bad frame cannot stop the talk
  requestAnimationFrame(frame); sync(); const t = time(), x = before[cur] + t; paint(cur, t); $('done').style.transform = `scaleX(${x / total})`; $('head').style.left = x / total * 100 + '%';
  const c = clock(t), id = c + cur; if (said !== id) { said = id; $('clock').textContent = c; $('name').textContent = SC[cur].title; seek.setAttribute('aria-valuenow', Math.floor(x)); seek.setAttribute('aria-valuetext', `${words(x)}, ${SC[cur].title}`); if (menu === 'list') markChapter(); }
  document.body.classList.toggle('idle', now() > until && !held()); preview(); showPrompt(t);
}

// ---- menus: speed, chapters, keys, and on small screens the buttons that do not fit
const KEYS = [['Space', 'play, pause'], ['←  →', 'segment, also Page Up and Page Down'], ['↑  ↓', 'chapter'], ['Home  End', 'start, end'], ['K', 'play, pause'], ['J  L', '10 seconds back, forward'], ['0 … 9', '0% … 90% of the talk'], ['−  +', 'speed, fine'], ['<  >', 'speed, coarse'], ['M', 'sound'], ['C', 'captions'], ['F', 'full screen'], ['P', 'prompter for the speaker'], ['?', 'this list']];
let menu = null, opener = null;
const markChapter = () => [...$('menu').children].forEach((e, i) => i === cur ? e.setAttribute('aria-current', 'true') : e.removeAttribute('aria-current'));
function closeMenu(back) { if (!menu) return; menu = null; $('menu').hidden = true; ['rate', 'list', 'help', 'more'].forEach(id => $(id).setAttribute('aria-expanded', false)); if (back && opener) opener.focus(); opener = null; }
function openMenu(kind, focus) {
  const m = $('menu'), from = opener; closeMenu(); menu = kind; opener = from || (focus && document.activeElement.tagName === 'BUTTON' ? document.activeElement : null); m.hidden = false; $(kind).setAttribute('aria-expanded', true); m.setAttribute('aria-label', { rate: 'Speed', list: 'Chapters', help: 'Keys', more: 'More' }[kind]);
  const item = (a, b, f, o = {}) => { const e = document.createElement(f ? 'button' : 'div'), x = document.createElement('span'); x.textContent = a; e.append(x, b); if (o.now) e.setAttribute('aria-current', 'true'); if ('on' in o) e.setAttribute('aria-pressed', o.on); if (f) e.onclick = v => { const keys = !v.detail; if (o.stay) { f(); openMenu(kind, keys); } else { closeMenu(keys); f(keys); } }; return e; };
  const flag = on => on ? 'on' : 'off', lettersItem = () => item(flag(letters), 'keys with a letter, number or sign', () => setLetters(!letters), { on: letters, stay: true });
  m.replaceChildren(...{
    rate: () => [...new Set([.5, .75, 1, 1.25, 1.5, 1.75, 2, speed])].sort((a, b) => a - b).map(x => item(x.toFixed(2) + '×', '', () => setSpeed(x), { now: x === speed })),
    list: () => SC.map((s, i) => item(mmss(before[i]), s.title, () => go(i), { now: i === cur })),
    help: () => [lettersItem(), ...KEYS.map(k => item(...k))],
    more: () => [item(flag(spoken), 'sound', () => setVoice(!spoken), { on: spoken, stay: true }), item(flag(caps), 'captions', () => setCaps(!caps), { on: caps, stay: true }), ...(canLink ? [item('copy', 'a link to this moment', copyLink)] : []), item('?', 'keys', keys => openMenu('help', keys))]
  }[kind]());
  const at = m.querySelector('[aria-current]'); if (at) m.scrollTop = at.offsetTop - m.clientHeight / 2; if (focus) (at || m.firstChild).focus();
}
['rate', 'list', 'help', 'more'].forEach(id => $(id).onclick = e => menu === id ? closeMenu(!e.detail) : (opener = null, openMenu(id, !e.detail)));

let flashing; function flash(k, text) { const f = $('flash'); if (k) f.innerHTML = icon(k); else f.textContent = text; f.className = ''; void f.offsetWidth; f.className = 'on'; clearTimeout(flashing); flashing = setTimeout(() => f.className = '', 700); }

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

// ---- pointer: the controls come with the mouse, a tap or Tab, and stay while they are in use or the talk is paused
const stage = e => !waiting() && !e.composedPath().some(x => ['bar', 'start', 'alarm'].includes(x.id));        // the picture and the empty space around it; not closest(): a clicked icon may be replaced by now
let until = 0, tap = { t: -1e3, side: 0 }, hand = 'mouse';
const wake = () => { until = now() + 2.5; document.body.classList.remove('idle'); }, held = () => waiting() || drag || menu || !$('alarm').hidden || !playing && !atEnd() || hand === 'mouse' && $('bar').matches(':hover') || $('bar').querySelector(':focus-visible');
addEventListener('pointerdown', e => { hand = e.pointerType; if (!stage(e)) wake(); }, true);
addEventListener('pointermove', e => { hand = e.pointerType; if (hand === 'mouse') wake(); });
document.documentElement.addEventListener('mouseleave', () => until = 0);
document.body.addEventListener('click', e => {
  if (!stage(e) || !e.detail) return; if (menu) return closeMenu(); if (hand === 'mouse') return atEnd() || toggle();
  const side = e.clientX < innerWidth / 3 ? -1 : e.clientX > innerWidth * 2 / 3 ? 1 : 0, twice = side && side === tap.side && e.timeStamp - tap.t < 350; tap = { t: e.timeStamp, side };        // touch: a tap shows or hides the controls, two taps at one side jump
  if (twice) { skip(10 * side); wake(); } else if (document.body.classList.contains('idle')) wake(); else until = 0;
});
document.body.addEventListener('dblclick', e => { if (stage(e) && hand === 'mouse') fullScreen(); });        // its two clicks have cancelled each other
addEventListener('resize', fit); addEventListener('pagehide', () => prompt && prompt.w.close());
['fullscreenchange', 'webkitfullscreenchange'].forEach(k => document.addEventListener(k, show));
function begin() { $('start').hidden = true; until = 0; fit(); go(cur, base, true); }
$('go').onclick = begin; $('play').onclick = toggle; $('back').onclick = () => skip(-10); $('fwd').onclick = () => skip(10); $('mute').onclick = () => setVoice(!spoken); $('vol').oninput = e => setVolume(+e.target.value); $('cc').onclick = () => setCaps(!caps); $('link').onclick = copyLink; $('full').onclick = fullScreen;
$('retry').onclick = () => go(cur, time(), true); $('silent').onclick = withoutSound;
document.querySelector('.slower').onclick = () => setSpeed(speed - .05); document.querySelector('.faster').onclick = () => setSpeed(speed + .05); document.querySelector('#start .rate').onclick = () => setSpeed(1); document.querySelector('.voice').onclick = () => setVoice(!spoken);
addEventListener('click', e => { if (e.detail) document.activeElement.blur(); });      // after a click with the pointer Space pauses, it does not press the same button again; with Tab and Enter the focus stays
function key(e) {
  if (e.metaKey || e.ctrlKey || e.altKey) return;
  const k = (/^Key[A-Z]$/.test(e.code) ? e.code.slice(3) : e.code === 'Space' ? ' ' : e.key).toLowerCase(), el = e.view === window ? document.activeElement : null, press = k === ' ' || k === 'enter';
  if (k === 'tab' && el && !waiting()) return wake();        // the hidden bar has to be there before the focus moves
  if (el?.tagName === 'BUTTON' && press) return;             // the focused button gets it
  if (!letters && k.length === 1 && k !== ' ') return;
  if (waiting() && !' mcfp-+='.includes(k)) return;          // the start page stays where it is
  const move = /^(arrow|home|end|page)/.test(k); if (el === $('vol') && move) return;
  if (el && $('menu').contains(el) && move) {                // inside a menu
    if (menu === 'help') return; const all = [...$('menu').querySelectorAll('button')], n = all.indexOf(el), to = { arrowup: n - 1, arrowdown: n + 1, home: 0, end: all.length - 1 }[k];
    if (to !== undefined) { e.preventDefault(); all[to]?.focus(); return; }
  }
  if (el === seek && move) { const d = { arrowleft: -5, arrowdown: -5, arrowright: 5, arrowup: 5, pageup: 30, pagedown: -30, home: -total, end: total }[k]; e.preventDefault(); return seekTo(place() + d); }
  if (/^[0-9]$/.test(k)) { e.preventDefault(); return seekTo(total * k / 10); }
  const f = { ' ': toggle, k: toggle, j: () => skip(-10), l: () => skip(10), arrowright: () => step(1), arrowleft: () => step(-1), pagedown: () => step(1), pageup: () => step(-1), home: () => go(0), end: () => go(LAST_SCENE, SC[LAST_SCENE].dur, false),
    arrowdown: () => cur < LAST_SCENE && go(cur + 1), arrowup: () => go(time() > 2 ? cur : Math.max(0, cur - 1)), m: () => setVoice(!spoken), '-': () => setSpeed(speed - .05), '+': () => setSpeed(speed + .05), '=': () => setSpeed(speed + .05), '<': () => setSpeed(speed - .25), '>': () => setSpeed(speed + .25),
    p: openPrompt, c: () => setCaps(!caps), f: fullScreen, '?': () => menu === 'help' ? closeMenu(true) : openMenu('help', true), escape: () => { if (menu) closeMenu(true); else if (over !== null && !drag) over = null; else { document.activeElement.blur(); until = 0; } } }[k];
  if (f) { e.preventDefault(); f(); }
}
addEventListener('keydown', key);
[cur, base] = locate(+query.get('t') || 0);                  // ?t=123 starts at that second
sound.volume = .5; if (sound.volume !== .5) $('vol').hidden = true;        // iPhones have only the volume keys
$('full').hidden = !(document.fullscreenEnabled || document.webkitFullscreenEnabled); $('link').hidden = !canLink; seek.setAttribute('aria-valuemax', Math.floor(total));
fit(); setSpeed(+query.get('speed') || 1); $('go').firstChild.textContent = 'Start'; $('go').disabled = false; document.fonts.load('400 20px Fira'); document.fonts.load('600 20px Fira'); document.fonts.ready.then(frame);
