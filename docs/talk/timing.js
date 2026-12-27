window.TIMING = [
{
"id": "title",
"title": "Seam Carving Engine",
"dur": 23.485,
"cues": {
"names": 0.0,
"idea": 5.601,
"live": 13.013
},
"caps": [
[
0.0,
5.42,
"Hello everyone, we are team 055, and this is our seam carving engine."
],
[
5.6,
9.47,
"Our design has one main idea: after we remove a seam,"
],
[
9.47,
12.38,
"we recompute only what that seam changed."
],
[
13.01,
15.36,
"By the way, this is not a video file."
],
[
15.54,
20.17,
"The animation runs live in the browser, the seam carving in it is real,"
],
[
20.17,
21.95,
"and the voice is synthetic."
]
],
"key": "a3c78a23b0f1"
},
{
"id": "problem",
"title": "Problem: remove 32 seams, one after another",
"dur": 60.171,
"cues": {
"img": 0.0,
"dp": 10.349,
"par": 16.8,
"trace": 26.745,
"cut": 31.706,
"again": 37.513,
"hard": 41.477,
"goal": 54.11
},
"caps": [
[
0.0,
6.04,
"The input is a grey image, with 188 columns and 128 rows."
],
[
6.22,
9.72,
"We must remove between 8 and 32 vertical seams."
],
[
10.35,
14.26,
"For each seam, we run dynamic programming with forward energy,"
],
[
14.26,
16.62,
"from the top row to the bottom row."
],
[
16.8,
20.04,
"Every pixel takes the cheapest of three parents:"
],
[
20.04,
21.91,
"top, top-left, or top-right."
],
[
22.09,
26.11,
"The cost comes from the pixels that become neighbours after the removal."
],
[
26.74,
31.53,
"At the bottom, we take the smallest cost, and trace the best path back to the top."
],
[
31.71,
33.16,
"This path is the seam."
],
[
33.34,
36.88,
"We remove it, and the image becomes one column narrower."
],
[
37.51,
40.85,
"Then we do the same again, up to 32 times."
],
[
41.48,
43.02,
"Two things make this hard."
],
[
43.2,
48.37,
"The seams are sequential, because each one needs the image left by the one before."
],
[
48.55,
53.48,
"And the output must be bit exact, so even ties must follow the given order."
],
[
54.11,
58.64,
"The goal is the lowest product of die area, clock period, and cycles."
]
],
"key": "b1ecaaaa44ce"
},
{
"id": "repeat",
"title": "Version 6 did almost the same work 32 times",
"dur": 38.654,
"cues": {
"v6": 0.0,
"diff": 9.785,
"bars": 18.532,
"ask": 29.787
},
"caps": [
[
0.0,
2.79,
"Our earlier design, version 6, was simple."
],
[
2.97,
7.72,
"For every seam, it read the image, ran the DP on almost all pixels,"
],
[
7.72,
9.15,
"and traced the seam."
],
[
9.78,
11.64,
"But look at what really changes."
],
[
11.82,
15.25,
"On the left, we remove the seams from the first test image."
],
[
15.43,
18.35,
"On the right, the bright cells are the costs that changed."
],
[
18.53,
19.98,
"Each bar is one seam."
],
[
20.16,
25.36,
"On average, over both test images, only about one cost in nine changes."
],
[
25.54,
29.16,
"All the others are computed again, and give the same value."
],
[
29.79,
34.3,
"So the question is: can we prove, cheaply, which old costs are still valid?"
],
[
34.48,
37.12,
"Our final design does this with three ideas."
]
],
"key": "afd5efdad14a"
},
{
"id": "meet",
"title": "Idea 1: two DPs that meet in the middle",
"dur": 55.114,
"cues": {
"two": 0.0,
"sum": 8.15,
"cone": 13.912,
"pipe": 25.753,
"tie": 38.662,
"key": 45.369
},
"caps": [
[
0.0,
2.66,
"The first idea is to run two DPs."
],
[
2.84,
5.95,
"F starts from the top, and G starts from the bottom."
],
[
6.13,
7.97,
"They meet at row 64."
],
[
8.15,
13.28,
"There, we add F and G for every column, and the smallest sum gives the best seam."
],
[
13.91,
15.21,
"Why is this useful?"
],
[
15.39,
17.9,
"A change can move only one column per row."
],
[
18.08,
21.82,
"Over 128 rows, it can spread very far."
],
[
22.0,
25.12,
"With half the height, it can spread only half as far."
],
[
25.75,
26.99,
"It is also cheap."
],
[
27.17,
32.73,
"Both halves use the same arithmetic, so they share one datapath with 24 lanes."
],
[
32.91,
35.94,
"A row must wait six cycles for the row before it,"
],
[
35.94,
38.03,
"and the other half fills this gap."
],
[
38.66,
40.33,
"The difficult part is ties."
],
[
40.51,
45.19,
"G runs in the reverse direction, so a local rule gives wrong answers."
],
[
45.37,
49.13,
"For each pair of neighbouring columns, we store a 7-bit key."
],
[
49.31,
53.58,
"It says in which row their best paths merge, and which side wins there."
]
],
"key": "f24f5261fc6e"
},
{
"id": "window",
"title": "Idea 2: recompute a window, then check its border",
"dur": 58.576,
"cues": {
"slab": 0.0,
"win": 6.601,
"why": 10.123,
"cmp": 16.874,
"fail": 26.832,
"pred": 31.514,
"tune": 48.779
},
"caps": [
[
0.0,
1.98,
"The second idea is the window."
],
[
2.16,
6.42,
"We divide each row into eight slabs of up to 24 pixels."
],
[
6.6,
9.49,
"We recompute only the slabs near the last seam."
],
[
10.12,
12.55,
"How do we know that the outside is still correct?"
],
[
12.73,
16.69,
"The outside depends on the inside only through the border column."
],
[
16.87,
23.18,
"So we store the old border values in SRAM, and compare them with the new ones, row by row."
],
[
23.36,
26.65,
"If they are equal, everything outside is still valid."
],
[
26.83,
29.63,
"If one is different, we repeat only that half,"
],
[
29.63,
30.88,
"with a wider window."
],
[
31.51,
34.63,
"A repeat is expensive, so we also predict it."
],
[
34.81,
38.84,
"When the paths between the seam and a border have already merged,"
],
[
38.84,
42.52,
"the check will probably fail, so we widen the window first."
],
[
42.7,
44.15,
"The check still decides."
],
[
44.33,
48.15,
"A wrong guess costs cycles, but it never changes the result."
],
[
48.78,
52.37,
"We chose the margins on 75 natural photographs,"
],
[
52.37,
57.05,
"and checked them on 74 others, not on the two scored images."
]
],
"key": "51065d166b5e"
},
{
"id": "hole",
"title": "Idea 3: close the hole near the seam",
"dur": 38.15,
"cues": {
"usual": 0.0,
"ours": 9.934,
"read": 18.325,
"first": 27.527
},
"caps": [
[
0.0,
2.81,
"The third idea is how we remove the pixel."
],
[
2.99,
6.56,
"The usual way moves every pixel to the right of the seam."
],
[
6.74,
9.3,
"That writes back a large part of the image."
],
[
9.93,
14.65,
"Instead, we choose one slab near the seam, and make it one pixel shorter."
],
[
14.83,
18.15,
"Only the pixels between the seam and that slab move."
],
[
18.33,
22.18,
"Normally, this happens during the read that feeds the DP,"
],
[
22.18,
23.97,
"so we need no extra pass."
],
[
24.15,
26.9,
"And words that did not change are not written back."
],
[
27.53,
29.54,
"The first seam is a special case."
],
[
29.72,
34.08,
"We have no old costs yet, so we run one DP from top to bottom,"
],
[
34.08,
36.62,
"while the image is still being loaded."
]
],
"key": "55a95186db64"
},
{
"id": "hw",
"title": "Hardware: four more SRAMs pay for fewer cycles",
"dur": 43.741,
"cues": {
"mem": 0.0,
"ptr": 9.726,
"bor": 14.987,
"flow": 19.179,
"trade": 30.399
},
"caps": [
[
0.0,
1.46,
"This is the hardware."
],
[
1.64,
3.79,
"We use 32 small SRAMs."
],
[
3.97,
9.55,
"24 image SRAMs give one full slab of 24 pixels in each read."
],
[
9.73,
13.25,
"Five pointer SRAMs give five rows in one read,"
],
[
13.25,
14.81,
"so the backtrace is fast."
],
[
14.99,
18.55,
"Three border SRAMs keep the values for the window check."
],
[
19.18,
24.49,
"The pixels pass the hole-closing logic, then the DP with 24 lanes,"
],
[
24.49,
26.88,
"and then the join at row 64."
],
[
27.06,
29.77,
"The backtrace also decides the next window."
],
[
30.4,
35.41,
"Compared with version 6, we have four more SRAMs and more logic,"
],
[
35.41,
37.62,
"so the die is 31 percent larger."
],
[
37.8,
42.21,
"But the cycles go down by 36 percent, so it is a good trade."
]
],
"key": "d0f668dc2e58"
},
{
"id": "layout",
"title": "Layout: the SRAM sets the limit",
"dur": 48.54,
"cues": {
"chip": 0.0,
"limit": 1.501,
"inv": 10.24,
"reg": 23.967,
"multi": 31.816,
"eco": 37.086
},
"caps": [
[
0.0,
1.32,
"This is the layout."
],
[
1.5,
3.37,
"Here, the SRAM sets the limit."
],
[
3.55,
9.61,
"Its minimum period is 1.536 nanoseconds, and we reached 1.54."
],
[
10.24,
11.52,
"Four things helped."
],
[
11.7,
16.06,
"First, we put a pair of inverting cells before each SRAM clock pin."
],
[
16.24,
18.29,
"This makes the clock-low time longer."
],
[
18.47,
23.79,
"With the same netlist, the period went from 1.74 to 1.64."
],
[
23.97,
27.9,
"Second, every SRAM output goes directly into a register,"
],
[
27.9,
31.64,
"because the SRAM alone needs almost the whole cycle."
],
[
31.82,
34.81,
"Third, we ran several layouts for each netlist,"
],
[
34.81,
36.91,
"because the results differ a lot."
],
[
37.09,
41.9,
"Fourth, when the automatic optimization stopped at 42 failing endpoints,"
],
[
41.9,
47.01,
"we fixed them with small batches of edits, and rerouted after every batch."
]
],
"key": "1b3212a1ae08"
},
{
"id": "result",
"title": "Result: 19% lower area × time",
"dur": 39.882,
"cues": {
"chart": 0.0,
"new": 6.767,
"steps": 10.547,
"final": 15.558,
"photo": 20.832,
"left": 30.806
},
"caps": [
[
0.0,
2.6,
"Here are the results for the two scored patterns."
],
[
2.78,
6.59,
"Version 6 had an area-time product of 3.86."
],
[
6.77,
10.37,
"The new algorithm, in version 7, was the big step."
],
[
10.55,
15.38,
"After that, each version added a small gain in cycles, area, or period."
],
[
15.56,
20.2,
"The final version has 3.11, which is 19 percent lower."
],
[
20.83,
23.53,
"The gain is not only on the scored patterns."
],
[
23.71,
30.18,
"On 149 natural photographs, the mean cycle count is 37 percent lower."
],
[
30.81,
31.84,
"What is left?"
],
[
32.02,
36.1,
"Input and output alone now take 38 percent of all cycles,"
],
[
36.1,
38.35,
"so there is less left to save."
]
],
"key": "95287947396d"
},
{
"id": "verify",
"title": "Passing images is not a proof",
"dur": 63.581,
"cues": {
"nums": 0.0,
"lesson": 16.785,
"eq": 26.361,
"limits": 42.595
},
"caps": [
[
0.0,
6.15,
"For verification, we compared the RTL with a separate reference program,"
],
[
6.15,
10.58,
"on more than 1,400 images and 20,000 generated ones."
],
[
10.76,
16.15,
"We also used induction, to prove that values are always written before they are read."
],
[
16.78,
20.72,
"One lesson was important: passing images is not a proof."
],
[
20.9,
24.34,
"We once cut the costs to 11 bits, to save area."
],
[
24.52,
26.18,
"Every image test passed."
],
[
26.36,
28.26,
"But a small model found an error."
],
[
28.44,
32.17,
"From 2,047 on, all costs look the same."
],
[
32.35,
35.55,
"So the old value and the new value can look equal,"
],
[
35.55,
39.78,
"even when the real cost changed, and then the border check is wrong."
],
[
39.96,
41.96,
"We never submitted this version."
],
[
42.59,
44.53,
"Our design also has limits."
],
[
44.71,
48.83,
"There is no setup margin left at 1.54 nanoseconds."
],
[
49.01,
53.99,
"The raw LVS result fails, but only on the SRAM black-box ports."
],
[
54.17,
59.1,
"And on difficult images, the final version can be slower than version 13,"
],
[
59.1,
62.05,
"because we tuned it for natural photographs."
]
],
"key": "00aae62dbbda"
},
{
"id": "team",
"title": "Teamwork distribution",
"dur": 34.934,
"cues": {
"mir": 0.0,
"claude": 3.602,
"five": 7.878,
"twelve": 17.962,
"day": 30.122
},
"caps": [
[
0.0,
1.91,
"Now, the teamwork distribution."
],
[
2.09,
3.42,
"It is very simple."
],
[
3.6,
7.25,
"Everything is a miracle of Claude Opus 5.6."
],
[
7.88,
9.46,
"Here is why we say this."
],
[
9.64,
17.78,
"With Opus 5.5 and GPT 6, we optimized the old design for five weeks, and reached 3.86."
],
[
17.96,
20.11,
"Then Opus 5.6 came out."
],
[
20.29,
26.07,
"Its first, simple version of the new algorithm was submitted only 12 hours"
],
[
26.07,
29.94,
"after version 6, and it was already better: 3.63."
],
[
30.12,
33.4,
"After 29 hours, we had 3.11."
]
],
"key": "9fbea9cb5d87"
},
{
"id": "ai",
"title": "AI usage: AI did all the design work",
"dur": 57.07,
"cues": {
"all": 0.0,
"hours": 9.417,
"models": 21.981,
"org": 34.618,
"human": 41.624
},
"caps": [
[
0.0,
3.7,
"AI did all the design work: the algorithm, the RTL,"
],
[
3.7,
6.94,
"the scripts, the timing fixes, the verification,"
],
[
6.94,
8.79,
"the report, and this talk."
],
[
9.42,
16.26,
"Our records show about 810 hours of agent working time, in 535 sessions."
],
[
16.44,
21.8,
"About 60 percent was Claude, and 40 percent was Codex with GPT 6."
],
[
21.98,
29.82,
"Until December 21, we mostly used Opus 5.5, and GPT 6.2 and 6.3."
],
[
30.0,
33.99,
"The new algorithm was mostly made with Opus 5.6."
],
[
34.62,
36.53,
"One main agent split the work."
],
[
36.71,
40.99,
"Other agents ran experiments, and separate agents checked the results."
],
[
41.62,
45.51,
"Humans set the targets, and decided what to continue or stop."
],
[
45.69,
51.78,
"For example, in an earlier version, the AI gave up on an idea to skip unchanged columns."
],
[
51.96,
55.54,
"We asked it to try again, and it gave about one percent."
]
],
"key": "389f541fc0ba"
},
{
"id": "end",
"title": "What we learned",
"dur": 13.113,
"cues": {
"a": 0.0,
"b": 4.476,
"c": 8.559
},
"caps": [
[
0.0,
1.89,
"So, our main lessons are these."
],
[
2.07,
4.3,
"Do not repeat work that did not change."
],
[
4.48,
7.93,
"And do not trust a result only because the tests pass."
],
[
8.56,
9.41,
"Thank you."
],
[
9.59,
11.58,
"We are happy to take your questions."
]
],
"key": "9670533ff5cf"
}
];
