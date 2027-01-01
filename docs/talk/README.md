# The talk, rendered live

The narrated presentation. It is a web page, not a video: `talk.js` draws every frame from the clock, and `sce.js` runs the real seam carving on the course images.

**On the web:** https://swear01.github.io/CVSD2026Final/ . Offline: open `index.html` here in Chrome.

The AI voice gives the whole talk. It takes 9:11 at 1.00×; the limit is 10 minutes.

| Plan | How |
|---|---|
| 1. The web page | open the address above |
| 2. No network, or the page fails | the offline file `cvsd-talk.html` in Chrome: the same talk with the voice inside. It is not in Git: make it before the talk (see Publish) and keep a copy on the presenting computer |
| 3. Slides | `docs/slides/slides.pdf`, with the script in `notes.pdf` |

**Start with sound:** share the tab first (see Google Meet below). On the start page check that it says `1.00×` and `Voice on` under **Start**. Then click **Start** or press Space: the voice begins at once. Before that click there is no sound. To begin again, press Home.

**No sound:** move the mouse and look at the loudspeaker in the bar at the bottom. If it is crossed out, click it; if the slider next to it is low, raise it. If the page itself says that the sound does not play, choose Try again. Then check that the Chrome tab and the computer are not muted. Still silent: press Space twice.

The speed goes from 0.50× to 2.00×, with − and + or from the number in the bar; it changes the voice and the pictures together. 0.90× is about 10 minutes. `?t=123` starts at that second of the narration, after Start.

If the voice fails for good: choose Go on without sound (or M), press P for the prompter, a second window with the script, the current line and the time, and read from it. Space waits, ← goes back one segment, − is slower. If Chrome blocks the window, allow pop-ups for the page and press P again.

The controls are those of a usual web player, written for this page (`player.js`), because the players that exist control one media file and this talk is a drawing with one sound per scene. They come with the mouse, a tap or Tab, hide after 2.5 s, and stay while the talk is paused or a control has the focus: play, 10 seconds back and forward, sound with volume, a bar to click or drag with a small picture of that moment, speed, captions, chapters, a link to this moment (web page only), the list of keys, full screen. On small screens some of them move to the menu with three dots. All times are seconds of the narration, at every speed. A click on the picture pauses, a double click is full screen. On a phone a tap shows or hides the controls, and two taps at one side jump 10 seconds. The page keeps the screen on while it plays, follows media keys, and remembers volume and captions. If the sound stops from outside, for example by a phone call, the talk pauses.

| Key | |
|---|---|
| Space, K | pause, continue; at the end: play again |
| ← → / ↑ ↓ | segment / scene. The gaps in the bar show both. Page Up and Page Down of a presenter remote also move by segment |
| J L | 10 seconds back, forward |
| 0 to 9, Home, End | 0% to 90% of the talk, start, end |
| − + | slower, faster by 0.05; < > by 0.25 |
| M | sound on, off |
| P | prompter |
| C | captions on, off |
| F | full screen |
| Tab, Esc | go to the controls, leave them |
| ? | list of the keys, with a switch to turn off the keys that are a letter, number or sign |

The keys also work in the prompter window.

**Google Meet:** open Meet and this page in two tabs of the same Chrome. Share screen → a Chrome tab → this page, with "Also share tab audio" on. After that you can go back to the Meet tab; the talk goes on. Window or full-screen sharing can lose the sound and the smooth picture, and the others could see the prompter.

## Publish

`node build.js /var/tmp/talk` writes `cvsd-talk.html`, the whole talk in one file, and `site/`, the same page for the web. `site/` is the content of the branch `gh-pages` of this repository. The QR code and the address on the last page name that page.

## Change it

- Text: edit `narration.txt`, then run `say.py`. It speaks only the changed scenes, on this machine (Kokoro-82M, Apache-2.0), and writes `audio/` and `timing.js`. `{name}` in the text is a cue; `talk.js` uses it as `c.name`. `{600}` is a pause of 600 ms. Then run `make` in `docs/slides/`, because the script in `notes.pdf` comes from the same file.
- Pictures: `talk.js`, one function per scene. The grid, the four sizes of text and the meaning of each colour are at its top: start every picture, word and number on a column (`col(1)` to `col(12)`). Numbers for the charts: `data.js`.
- Measured data: `real.js`, written by `real.py` (its head lists the inputs, which are not in Git). It holds every image read of version 6 and of the submitted chip on IMG00 (RTL simulation), the windows of both public scored images, the gain on the test photos, and the places of the SRAMs and of the slow endpoints. The small photos in the scene `choose` are scaled, gray copies: 110 from [BSDS500](https://www2.eecs.berkeley.edu/Research/Projects/CS/vision/grouping/resources.html) (Berkeley; free for non-commercial research and teaching only, so do not use them for anything else) and 18 from the [Kodak Lossless True Color Image Suite](https://r0k.us/graphics/kodak/).
- The two images that the talk carves are `img.js`. IMG00, the tower: Broadway Tower by Newton2, cropped by Yummifruitbat, CC BY 2.5, scaled and converted to grayscale. [Photo](https://commons.wikimedia.org/wiki/File:Broadway_tower_edit.jpg), [licence](https://creativecommons.org/licenses/by/2.5). The credit stands on the last page of the talk and of the slides: keep it there. IMG01, the pagoda: the second image comes from the course test patterns; its original source is unknown to us.
- Tokens and cost in the scene `ai`: counted from the Claude Code and Codex session logs of this project, Nov. 17 to Dec. 23 (Taipei), every request once (`message.id` + `requestId`, `response_id`). In the table, `read` is new input plus cache writes. Codex $9,593, Opus 5.5 $2,957, Opus 5.6 $2,189, others $812 (Fable 5.2, Sonnet 5.5, Haiku 5.5), total $15,551; the rounded token numbers do not add up exactly. List prices of Dec. 29, 2026 from the price pages of Anthropic and OpenAI, with cache reads, cache writes and the higher price for prompts over 272,000 tokens. The automatic reviewer of Codex has no list price and is not in the cost; Gemini, Grok, Cursor and Pi (5 of 810 hours) are not counted.
- Work from after the deadline: the scenes `after`, `tricks` and `more`, the dashed boxes at the end of `gain`, the last score in `ai` and on the last page. Every picture with that score says "after the deadline"; the user does not want "not submitted" on top of that. Shown are v28.1 (2.99), v28.7 (2.79) and the last version, v28.11 (2.59, 1.04 ns). v28.2 to v28.5 give wrong output on a special legal image and are left out. v28.1 to v28.6 break three course rules: `o_in_ready` and `o_out_valid` become 0 after the second rising edge of `i_clk` in reset (A162), the hold fix was done in a second synthesis session (A178, A180), and `syn.tcl` is changed outside the allowed part (A172, A173); v28.7 repairs them. v28.8 had a defect in a queue; v28.9 repairs it, with the same score. v28.10 needs 1.3% fewer cycles, with the same clock and die size, and is not submitted. An independent audit by a separate AI session, not by the course staff, cleared it. Its timing was signed off by the tool at 3.50 ns; at 1.04 ns the simulation after layout has zero timing violations. v28.11 is the final version: same clock and die, 1.05% lower score than v28.10 (69,765 cycles), not submitted, cleared by the same kind of audit. It keeps the early trace until the join is checked and uses it for the last seam too (`keep` in `tricks`), and a row start is held back only when a border word is really written (`write` in `more`). It is also signed off at 3.50 ns only. No version has a closed timing analysis at 1.04 ns (with crosstalk, no CPPR and the default 2 iterations, 4 end points fail in v28.11 and 13 in v28.10), so do not claim one. Do not say that the wall queue cannot overflow: 493 of 494 window pairs are proven. There was no ICV DRC or LVS. Sources: the notes of Releases v28.1 to v28.11, and the team's working notes for the effect of single changes (`AFTER` in `data.js`).
- **To change the last version**, edit `last.json` and run `last.py` (with the placement picture for the scene `gain`), then `say.py`, `make` in `docs/slides` and `build.js`. `last.py` lists every number that follows from it. It does not touch this file.
- The order of the SRAMs in `hole` (`slot` and `groups` in `talk.js`) is the one used since v28.8, so the picture says "after the deadline": a row is 24 pixels in 4 groups of 6, and group q sits in group q XOR row XOR slab, XOR 2 in the lower half (`pmk` in `top.v`). The chip we handed in (v16) stores the lower half flipped instead. All measured numbers in the scenes after it (the replay, −19%, −37%) are from v16 and do not contain this change. The two writes in the picture have the same row bits and slab, where they never meet; other pairs can still meet, so the voice says "less often".
- `layouts.js`: the real cell placement of each version (pictures only), used in `gain` at one scale. The boxes there split the time into the 22,016 cycles that move the images in and out and the rest.
- `node test.js <PATTERN directory>` (the course's patterns are not in this repo) checks the live algorithm against the course's golden images, the "1 in 9" figure, the measured windows, and that the two halves with the 7-bit tie keys give the golden seam.
- Speed and pauses of the voice: top of `say.py`.
- The QR code on the last page (`QR` in `data.js`, `qrCode` in `talk.js`) opens the public page.
- When a number changes, change `docs/slides/slides.tex` too.

Fonts: Fira Sans (SIL Open Font License 1.1), subset. Icons of the player: [Material Icons](https://github.com/google/material-design-icons) by Google (Apache License 2.0), in `icons.js`.
