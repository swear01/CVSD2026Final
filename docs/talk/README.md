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

## Build

`node build.js <directory>` writes `cvsd-talk.html`, the whole talk in one file, and `site/`, the same page for the web. `site/` is the content of the branch `gh-pages`.

## Change it

- Text: edit `narration.txt`, then run `say.py`. It speaks only the changed scenes, on this machine (Kokoro-82M, Apache-2.0), and writes `audio/` and `timing.js`. `{name}` in the text is a cue that `talk.js` uses as `c.name`; `{600}` is a pause of 600 ms. Then run `make` in `docs/slides/`, because `notes.pdf` uses the same text.
- Pictures: `talk.js`, one function per scene. The grid, the sizes of text and the meaning of each colour are at its top. Numbers for the charts: `data.js`.
- Measured data: `real.js` holds the image reads and the windows of the chip, taken from RTL simulation, the gain on the test photos, and the places of the SRAMs. Its inputs are not in Git.
- `layouts.js`: the cell placement of each version, pictures only.
- `node test.js <directory>` checks the live algorithm against the course's reference images, which are not in this repository.

The numbers from the replay to the photo statistics belong to the submitted version. Scenes marked "after the deadline" belong to the final version.

## Sources

- Tower photo: Broadway Tower by Newton2, cropped by Yummifruitbat, CC BY 2.5, scaled and converted to grayscale. [Photo](https://commons.wikimedia.org/wiki/File:Broadway_tower_edit.jpg), [licence](https://creativecommons.org/licenses/by/2.5). The credit also stands on the last page of the talk and of the slides.
- Pagoda photo: from the course test patterns; its original source is unknown to us.
- Small photos in the scene about the photo tests, scaled gray copies: 110 from [BSDS500](https://www2.eecs.berkeley.edu/Research/Projects/CS/vision/grouping/resources.html) (Berkeley; free for non-commercial research and teaching only) and 18 from the [Kodak Lossless True Color Image Suite](https://r0k.us/graphics/kodak/).
- Font: Fira Sans (SIL Open Font License 1.1), subset. Player icons: [Material Icons](https://github.com/google/material-design-icons) by Google (Apache License 2.0), in `icons.js`.
- Tokens and cost of the AI models: counted from our session logs, Nov. 17 to Dec. 23, 2026, at the list prices of Dec. 29.
