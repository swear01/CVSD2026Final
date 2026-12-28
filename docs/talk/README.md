# The talk, rendered live

The narrated presentation. It is a web page, not a video: `talk.js` draws every frame from the clock, and `sce.js` runs the real seam carving on the course images.

**On the web:** https://swear01.github.io/cvsd-final-sce/ (public). Offline: open `index.html` here in Chrome.

| Plan | How |
|---|---|
| 1. The page speaks | **Start** |
| 2. We speak, the same animation runs | the same, with **Voice off** (M) and a lower speed, 0.95× = 9:39 (0.90× = 10:11 is over the limit) |
| 3. Slides | `docs/slides/slides.pdf` |

The speed goes from 0.50× to 2.00× with − and +, on the start page, in the bar at the bottom, or on the keyboard. It changes the voice and the pictures together, and the clock shows the new length. 1.00× is 9:10.

For plan 2, press P for the prompter, a second window: it shows the script, the current line and the time. Keep it on your own screen. If Chrome blocks it, allow pop-ups for the page and press P again. Fall behind: ↑ goes back one segment, Space waits. `?speed=0.8` sets the speed at the start, `?t=123` starts at that second of the narration.

| Key | |
|---|---|
| Space | pause, continue |
| ← → / ↑ ↓ | scene / segment. The bar at the bottom shows the segments; click one to go there |
| − + | slower, faster |
| M | voice on, off |
| P | prompter |
| C | captions on, off |
| F | full screen |

The keys also work in the prompter window.

**Google Meet:** open Meet and this page in two tabs of the same Chrome. Share screen → a Chrome tab → this page, with "Also share tab audio" on. Window or full-screen sharing can lose the sound and the smooth picture, and the others could see the prompter.

## Publish

`node build.js /var/tmp/talk` writes `cvsd-talk.html`, the whole talk in one file, and `site/`, the same page for the web. `site/` is the content of the branch `gh-pages`. The site is public, although this repository is private.

## Change it

- Text: edit `narration.txt`, then run `say.py`. It speaks only the changed scenes, on this machine (Kokoro-82M, Apache-2.0), and writes `audio/` and `timing.js`. `{name}` in the text is a cue; `talk.js` uses it as `c.name`. Then run `make` in `docs/slides/`, because the script in `notes.pdf` comes from the same file.
- Pictures: `talk.js`, one function per scene. Numbers for the charts: `data.js`.
- Measured data: `real.js`, written by `real.py` (its head lists the inputs, which are not in Git). It holds every image read of version 6 and of the submitted chip on IMG00 (RTL simulation), the windows of both public scored images, the gain on the test photos, and the places of the SRAMs and of the slow endpoints. The photos come from BSDS500 (free for non-commercial research and teaching) and Kodak.
- The scenes `after` and `more` show work that was not submitted. v28.2 to v28.5 give wrong output on a special legal image, so the talk shows their scores only as the way there. v28.6 has the fix. But v28.1 to v28.6 all break three course rules (list in `data.js`), so their scores are shown as experiments, never as valid results, and not on the last page. The scores come from the notes of Releases v28.1 to v28.6 (Dec. 28), the effect of single changes from the team's working notes (`AFTER` in `data.js`, the three cards in `talk.js`, and the two slides).
- `node test.js` checks the live algorithm against the course's golden images, the "1 in 9" figure, the measured windows, and that the two halves with the 7-bit tie keys give the golden seam.
- Speed and pauses of the voice: top of `say.py`.
- When a number changes, change `docs/slides/slides.tex` too.

Fonts: Fira Sans (SIL Open Font License 1.1), subset.
