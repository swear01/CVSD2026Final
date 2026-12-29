# The talk, rendered live

The narrated presentation. It is a web page, not a video: `talk.js` draws every frame from the clock, and `sce.js` runs the real seam carving on the course images.

**On the web:** https://swear01.github.io/cvsd-final-sce/ (public). Offline: open `index.html` here in Chrome.

The AI voice gives the whole talk. It takes 9:49 at 1.00×; the limit is 10 minutes.

| Plan | How |
|---|---|
| 1. The web page | open the address above |
| 2. No network, or the page fails | the offline file `cvsd-talk.html` in Chrome: the same talk with the voice inside. It is not in Git: make it before the talk (see Publish) and keep a copy on the presenting computer |
| 3. Slides | `docs/slides/slides.pdf`, with the script in `notes.pdf` |

**Start with sound:** share the tab first (see Google Meet below). On the start page check that it says `1.00×` and `Voice on` under **Start**. Then click **Start** or press Space: the voice begins at once. Before that click there is no sound. To begin again, reload the page.

**No sound:** move the mouse and read the voice button in the bar at the bottom. If it does not say `Voice on`, click it. Then check that the Chrome tab and the computer are not muted. Still silent: press Space twice.

The speed goes from 0.50× to 2.00× with − and +; it changes the voice and the pictures together. A click on the number goes back to 1.00×; 0.95× is already over 10 minutes. `?t=123` starts at that second of the narration, after Start.

If the voice fails for good: turn it off (M), press P for the prompter, a second window with the script, the current line and the time, and read from it. Space waits, ← goes back one segment, − is slower. If Chrome blocks the window, allow pop-ups for the page and press P again.

| Key | |
|---|---|
| Space | pause, continue |
| ← → / ↑ ↓ | segment / scene. The bar at the bottom shows the segments; click one to go there |
| − + | slower, faster |
| M | voice on, off |
| P | prompter |
| C | captions on, off |
| F | full screen |

The keys also work in the prompter window.

**Google Meet:** open Meet and this page in two tabs of the same Chrome. Share screen → a Chrome tab → this page, with "Also share tab audio" on. After that you can go back to the Meet tab; the talk goes on. Window or full-screen sharing can lose the sound and the smooth picture, and the others could see the prompter.

## Publish

`node build.js /var/tmp/talk` writes `cvsd-talk.html`, the whole talk in one file, and `site/`, the same page for the web. `site/` is the content of the branch `gh-pages`. The site is public, although this repository is private.

## Change it

- Text: edit `narration.txt`, then run `say.py`. It speaks only the changed scenes, on this machine (Kokoro-82M, Apache-2.0), and writes `audio/` and `timing.js`. `{name}` in the text is a cue; `talk.js` uses it as `c.name`. `{600}` is a pause of 600 ms. Then run `make` in `docs/slides/`, because the script in `notes.pdf` comes from the same file.
- Pictures: `talk.js`, one function per scene. The grid, the four sizes of text and the meaning of each colour are at its top: start every picture, word and number on a column (`col(1)` to `col(12)`). Numbers for the charts: `data.js`.
- Measured data: `real.js`, written by `real.py` (its head lists the inputs, which are not in Git). It holds every image read of version 6 and of the submitted chip on IMG00 (RTL simulation), the windows of both public scored images, the gain on the test photos, and the places of the SRAMs and of the slow endpoints. The photos come from BSDS500 (free for non-commercial research and teaching) and Kodak.
- Tokens and cost in the scene `ai`: counted from the Claude Code and Codex session logs of this project, Nov. 17 to Dec. 23 (Taipei), every request once (`message.id` + `requestId`, `response_id`). Claude: 14.9 billion tokens, 68 million of them output, $5,958. Codex: 23.5 billion, 43 million output, $9,593. List prices of Dec. 29, 2026 from the price pages of Anthropic and OpenAI, with cache reads, cache writes and the higher price for prompts over 272,000 tokens. The automatic reviewer of Codex has no list price and is not in the cost; Gemini, Grok, Cursor and Pi (5 of 810 hours) are not counted.
- The scenes `after`, `tricks` and `more` and the dashed boxes at the end of `gain` show work that was not submitted; the submitted chip has one clock and 3.11. v28.2 to v28.5 give wrong output on a special legal image, so the talk shows their scores only as the way there. v28.1 to v28.6 break three course rules (list in `data.js`); the talk does not say so, and never write that they meet the rules. The score at the end is v28.8 (2.65, 1.04 ns). Say only that the 13 images are right after layout, without timing violations. v28.8 has a known defect (see its Release), and the audit did not clear it: never say that every image is right, that all checks passed, or that it passed the audit. The 4,301 special images and the audit belong to v28.7. Every picture with 2.65 says "after the deadline"; the user does not want "not submitted" on top of that. 2.65 does not stand on the last page. Sources: the notes of Releases v28.1 to v28.8, and the team's working notes for the effect of single changes (`AFTER` in `data.js`, the scene `tricks` in `talk.js`, and the three slides).
- `node test.js` checks the live algorithm against the course's golden images, the "1 in 9" figure, the measured windows, and that the two halves with the 7-bit tie keys give the golden seam.
- Speed and pauses of the voice: top of `say.py`.
- The QR code on the last page (`QR` in `data.js`, `qrCode` in `talk.js`) opens the public page, not this private repository.
- When a number changes, change `docs/slides/slides.tex` too.

Fonts: Fira Sans (SIL Open Font License 1.1), subset.
