# The talk, rendered live

A 10-minute narrated version of the presentation. It is a web page, not a video: `talk.js` draws every frame from the audio time, and `sce.js` runs the real seam carving on the course images. The Beamer slides in `docs/slides/` are the backup for speaking ourselves.

Open `index.html` in Chrome; no server or network is needed. `?t=123` starts at that second.

| Key | |
|---|---|
| Space | pause, continue |
| ← → / ↑ ↓ | scene / step |
| M | voice off, to speak over the animation |
| C | captions on, off |
| F | full screen |

**Google Meet:** open Meet and this page in two tabs of the same Chrome. Share screen → a Chrome tab → this page, with "Also share tab audio" on. Window or full-screen sharing can lose the sound and the smooth picture.

## Change it

- Text: edit `narration.txt`, then run `say.py`. It speaks only the changed scenes, on this machine (Kokoro-82M, Apache-2.0), and writes `audio/` and `timing.js`. `{name}` in the text is a cue; `talk.js` uses it as `c.name`.
- Pictures: `talk.js`, one function per scene. Numbers for the charts: `data.js`.
- `node test.js` checks the live algorithm against the course's golden images, and the "1 in 9" figure.
- When a number or a sentence changes, change `docs/slides/slides.tex` too.

Fonts: Fira Sans (SIL Open Font License 1.1), subset.
