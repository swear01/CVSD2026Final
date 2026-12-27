window.TIMING = [
{
"id": "title",
"title": "Seam Carving Engine",
"dur": 12.56,
"cues": {
"names": 0.0,
"live": 5.261
},
"caps": [
[
0.0,
5.08,
"Hello everyone, we are team 055, and this is our seam carving engine."
],
[
5.26,
6.88,
"What you see is not a video."
],
[
7.06,
11.43,
"The animation runs live in the browser, and the seam carving in it is real."
]
],
"key": "00508aa3e358"
},
{
"id": "model",
"title": "Teamwork distribution",
"dur": 55.574,
"cues": {
"mir": 0.0,
"claude": 3.484,
"five": 7.459,
"twelve": 17.934,
"day": 28.279,
"before": 31.849,
"hint": 40.965,
"after": 45.521
},
"caps": [
[
0.0,
1.91,
"First, the teamwork distribution."
],
[
2.09,
3.3,
"It is very simple."
],
[
3.48,
6.93,
"Everything is a miracle of Claude Opus 5.6."
],
[
7.46,
8.35,
"Here is why."
],
[
8.53,
14.33,
"With Opus 5.5 and GPT 6, we optimized our old design for five weeks,"
],
[
14.33,
17.75,
"and reached an area-time product of 3.86."
],
[
17.93,
20.04,
"Then we switched to Opus 5.6."
],
[
20.22,
24.65,
"Only 12 hours after the old design, we submitted a new one,"
],
[
24.65,
28.1,
"and its first version was already better: 3.63."
],
[
28.28,
31.32,
"After 29 hours, we had 3.11."
],
[
31.85,
32.96,
"What was different?"
],
[
33.14,
38.21,
"Weeks earlier, an Opus 5.5 agent tried to run the DP from the bottom."
],
[
38.39,
40.78,
"The ties came out different, so it gave up."
],
[
40.96,
45.34,
"Later, we heard that another team was aiming at 55 thousand cycles."
],
[
45.52,
47.35,
"We asked Opus 5.6."
],
[
47.53,
54.44,
"After 11 minutes, it had a new architecture, and a model that was exact on 394 images."
]
],
"key": "3bb1318eef98"
},
{
"id": "problem",
"title": "Problem: remove 32 seams, one after another",
"dur": 40.155,
"cues": {
"img": 0.0,
"dp": 10.432,
"par": 14.967,
"trace": 17.848,
"cut": 20.141,
"again": 25.268,
"hard": 28.549,
"goal": 34.748
},
"caps": [
[
0.0,
1.04,
"Now, the problem."
],
[
1.22,
6.97,
"The input is a grey image, with 188 columns and 128 rows."
],
[
7.15,
9.9,
"We must remove up to 32 vertical seams."
],
[
10.43,
14.79,
"For each seam, dynamic programming runs from the top row to the bottom row."
],
[
14.97,
17.67,
"Every pixel takes the cheapest of three parents."
],
[
17.85,
19.96,
"Then we trace the best path back to the top."
],
[
20.14,
21.5,
"This path is the seam."
],
[
21.68,
25.09,
"We remove it, and the image becomes one column narrower."
],
[
25.27,
28.02,
"Then we do it again, up to 32 times."
],
[
28.55,
31.31,
"Each seam needs the image left by the one before."
],
[
31.49,
34.57,
"And the output must be bit exact, even for ties."
],
[
34.75,
39.02,
"The goal is the lowest product of die area, clock period, and cycles."
]
],
"key": "4f76cd58cf30"
},
{
"id": "repeat",
"title": "The old design did almost the same work 32 times",
"dur": 28.368,
"cues": {
"v6": 0.0,
"diff": 6.031,
"bars": 12.928,
"ask": 19.932
},
"caps": [
[
0.0,
5.5,
"Our old design, version 6, ran the DP on almost all pixels, for every seam."
],
[
6.03,
7.78,
"But look at what really changes."
],
[
7.96,
9.82,
"On the left, we remove the seams."
],
[
10.0,
12.75,
"On the right, the bright cells are the costs that changed."
],
[
12.93,
15.83,
"On average, it is only about one cost in nine."
],
[
16.01,
19.4,
"All the others are computed again, and give the same value."
],
[
19.93,
22.65,
"So the big question is: can we prove, cheaply,"
],
[
22.65,
24.55,
"which old costs are still valid?"
],
[
24.73,
27.24,
"The new architecture does this with three ideas."
]
],
"key": "9556ea58b5c0"
},
{
"id": "meet",
"title": "Big change 1: two DPs that meet in the middle",
"dur": 43.442,
"cues": {
"two": 0.0,
"sum": 7.076,
"cone": 10.679,
"pipe": 18.149,
"tie": 27.913,
"key": 34.37
},
"caps": [
[
0.0,
1.8,
"First, we run two DPs."
],
[
1.98,
4.98,
"F starts from the top, and G starts from the bottom."
],
[
5.16,
6.9,
"They meet at row 64."
],
[
7.08,
10.15,
"There, the smallest sum of F and G gives the best seam."
],
[
10.68,
11.96,
"Why is this useful?"
],
[
12.14,
14.55,
"A change can move only one column per row."
],
[
14.73,
17.62,
"With half the height, it can spread only half as far."
],
[
18.15,
19.34,
"It is also cheap."
],
[
19.52,
22.13,
"A row must wait six cycles for the row before it."
],
[
22.31,
27.38,
"The other half fills this gap, so both halves share one datapath with 24 lanes."
],
[
27.91,
31.93,
"The difficult part is ties, because G runs in the reverse direction."
],
[
32.11,
34.19,
"This is where the earlier attempt stopped."
],
[
34.37,
38.17,
"So for each pair of neighbouring columns, we store a 7-bit key."
],
[
38.35,
42.31,
"It says in which row their best paths merge, and which side wins there."
]
],
"key": "ae2dc30dda6f"
},
{
"id": "window",
"title": "Big change 2: recompute a window, then check its border",
"dur": 42.095,
"cues": {
"slab": 0.0,
"win": 3.491,
"why": 6.679,
"cmp": 12.568,
"fail": 21.138,
"pred": 25.438,
"wrong": 30.064,
"tune": 33.78
},
"caps": [
[
0.0,
1.14,
"Second, the window."
],
[
1.32,
6.15,
"We divide each row into eight slabs, and recompute only the slabs near the last seam."
],
[
6.68,
8.98,
"How do we know that the outside is still correct?"
],
[
9.16,
12.39,
"It depends on the inside only through the border column."
],
[
12.57,
17.65,
"So we store the old border values, and compare them with the new ones, row by row."
],
[
17.83,
20.96,
"If they are equal, everything outside is still valid."
],
[
21.14,
23.74,
"If one is different, we repeat only that half,"
],
[
23.74,
24.91,
"with a wider window."
],
[
25.44,
29.88,
"A repeat is expensive, so we also predict it, and widen the window first."
],
[
30.06,
33.6,
"A wrong guess costs cycles, but it never changes the result."
],
[
33.78,
38.81,
"We chose the margins on 75 photographs, and checked them on 74 others,"
],
[
38.81,
40.97,
"not on the two scored images."
]
],
"key": "05f5f377814e"
},
{
"id": "hole",
"title": "Big change 3: close the hole near the seam",
"dur": 21.313,
"cues": {
"usual": 0.0,
"ours": 7.664,
"read": 15.469
},
"caps": [
[
0.0,
0.98,
"Third, the hole."
],
[
1.16,
4.59,
"The usual way moves every pixel to the right of the seam,"
],
[
4.59,
7.13,
"and writes back a large part of the image."
],
[
7.66,
11.99,
"Instead, we choose one slab near the seam, and make it one pixel shorter."
],
[
12.17,
15.29,
"Only the pixels between the seam and that slab move."
],
[
15.47,
18.51,
"This happens during the read that feeds the DP,"
],
[
18.51,
20.18,
"so we need no extra pass."
]
],
"key": "3384724e4288"
},
{
"id": "hw",
"title": "The big step: one third fewer cycles",
"dur": 34.297,
"cues": {
"mem": 0.0,
"ptr": 5.355,
"bor": 9.409,
"flow": 12.948,
"trade": 18.697,
"cost": 23.633,
"net": 30.053
},
"caps": [
[
0.0,
1.4,
"This is the hardware."
],
[
1.58,
5.17,
"24 image SRAMs give one full slab in each read."
],
[
5.35,
9.23,
"Five pointer SRAMs give five rows per read for the backtrace,"
],
[
9.41,
12.77,
"and three border SRAMs keep the values for the window check."
],
[
12.95,
18.17,
"The pixels pass the hole-closing logic, the DP with 24 lanes, and the join."
],
[
18.7,
23.45,
"This first version, version 7, needed 32 percent fewer cycles."
],
[
23.63,
29.87,
"But the die grew by 28 percent, and the clock period went up to 1.74 nanoseconds."
],
[
30.05,
33.17,
"So the area-time product was only 6 percent better."
]
],
"key": "e42b920d13c2"
},
{
"id": "result",
"title": "Then nine smaller steps: another 14%",
"dur": 53.225,
"cues": {
"chart": 0.0,
"steps": 4.211,
"clk": 8.194,
"first": 19.989,
"better": 29.128,
"tiny": 32.0,
"final": 38.021,
"photo": 46.38
},
"caps": [
[
0.0,
1.79,
"Here is the area-time product."
],
[
1.97,
4.03,
"The new architecture is the first step."
],
[
4.21,
7.66,
"Then the AI made nine more versions in 17 hours."
],
[
8.19,
10.27,
"The biggest one was a layout trick."
],
[
10.45,
16.53,
"A pair of inverting cells before each SRAM clock pin made the clock-low time"
],
[
16.53,
19.81,
"longer, and the period went from 1.74 to 1.64."
],
[
19.99,
23.44,
"Next, we run the first DP while the image is still loading,"
],
[
23.44,
26.42,
"and we do not write back words that did not change."
],
[
26.6,
28.95,
"That saved more than one thousand cycles."
],
[
29.13,
31.82,
"Better windows saved 17 hundred more."
],
[
32.0,
35.71,
"Other steps were tiny, for example, two rows of cells less,"
],
[
35.71,
37.49,
"or one cycle less per seam."
],
[
38.02,
40.5,
"Together, they gave another 14 percent."
],
[
40.68,
46.2,
"The final version has 3.11, which is 19 percent lower than version 6."
],
[
46.38,
52.1,
"And on 149 photographs, the mean cycle count is 37 percent lower."
]
],
"key": "6319f333f145"
},
{
"id": "grind",
"title": "How AI ground out the small steps",
"dur": 41.908,
"cues": {
"loop": 0.0,
"l1": 3.445,
"l2": 6.922,
"l3": 8.558,
"l4": 9.938,
"curve": 12.056,
"stop": 21.752,
"push": 23.804,
"zero": 25.405,
"edits": 28.995,
"floor": 35.331
},
"caps": [
[
0.0,
2.21,
"How did the AI find these small gains?"
],
[
2.39,
3.26,
"With a loop."
],
[
3.44,
6.74,
"Make several layouts of the same netlist, and keep the best."
],
[
6.92,
8.38,
"Read the paths that fail."
],
[
8.56,
9.76,
"Change a few cells."
],
[
9.94,
11.53,
"Route again, and check again."
],
[
12.06,
16.96,
"This is the last step, from 1.56 to 1.54 nanoseconds."
],
[
17.14,
21.57,
"Each point is a routed layout, and shows how many endpoints still miss the timing."
],
[
21.75,
23.62,
"At 42, the AI gave up."
],
[
23.8,
25.23,
"We told it to keep going."
],
[
25.41,
28.47,
"And with many small batches of edits, it reached zero."
],
[
29.0,
35.15,
"In total, 243 cells got a new size, and about one thousand cells moved a little."
],
[
35.33,
36.64,
"Now we are at the floor."
],
[
36.82,
40.78,
"The SRAM itself needs 1.536 nanoseconds."
]
],
"key": "8248e9658917"
},
{
"id": "verify",
"title": "Passing images is not a proof",
"dur": 45.53,
"cues": {
"nums": 0.0,
"lesson": 10.344,
"eq": 17.75,
"limits": 28.833,
"lvs": 34.905,
"slow": 39.809
},
"caps": [
[
0.0,
5.7,
"For verification, we compared the RTL with a separate reference program,"
],
[
5.7,
9.81,
"on more than 1,400 images and 20,000 generated ones."
],
[
10.34,
12.52,
"But passing images is not a proof."
],
[
12.7,
15.87,
"We once cut the costs to 11 bits, to save area."
],
[
16.05,
17.57,
"Every image test passed."
],
[
17.75,
19.61,
"Then a small model found an error."
],
[
19.79,
26.22,
"From 2,047 on, all costs look the same, so the border check can miss a real change."
],
[
26.4,
28.3,
"We never submitted this version."
],
[
28.83,
30.67,
"Our design also has limits."
],
[
30.85,
34.72,
"There is no setup margin left at 1.54 nanoseconds."
],
[
34.9,
39.63,
"The raw LVS result fails, but only on the SRAM black-box ports."
],
[
39.81,
44.4,
"And on difficult images, the final version can be slower than version 13."
]
],
"key": "cd70ca33aa74"
},
{
"id": "ai",
"title": "AI usage: AI did all the design work",
"dur": 49.689,
"cues": {
"all": 0.0,
"hours": 7.554,
"models": 18.718,
"org": 22.993,
"human": 29.537,
"try": 33.691,
"again": 42.707
},
"caps": [
[
0.0,
3.46,
"AI did all the design work: the algorithm, the RTL,"
],
[
3.46,
7.02,
"the layout, the verification, the report, and this talk."
],
[
7.55,
13.5,
"That is about 810 hours of agent working time, in 535 sessions."
],
[
13.68,
18.54,
"About 60 percent was Claude, and 40 percent was Codex with GPT 6."
],
[
18.72,
22.46,
"The new architecture was mostly made with Opus 5.6."
],
[
22.99,
24.78,
"One main agent split the work."
],
[
24.96,
29.01,
"Other agents ran experiments, and separate agents checked the results."
],
[
29.54,
31.09,
"So what did the humans do?"
],
[
31.27,
33.51,
"We set the targets, and we said: try it."
],
[
33.69,
38.41,
"Opus 5.6 first advised us not to build the new architecture,"
],
[
38.41,
40.96,
"because only 26 hours were left."
],
[
41.14,
42.53,
"We said, try it anyway."
],
[
42.71,
47.08,
"And when it gave up at 1.54 nanoseconds, we said, keep going."
],
[
47.26,
48.56,
"Both times, it worked."
]
],
"key": "9058288c45b1"
},
{
"id": "end",
"title": "What we learned",
"dur": 13.877,
"cues": {
"a": 0.0,
"b": 4.017,
"c": 7.348,
"d": 9.923
},
"caps": [
[
0.0,
1.54,
"So, our lessons are these."
],
[
1.72,
3.84,
"Do not repeat work that did not change."
],
[
4.02,
7.17,
"Do not trust a result only because the tests pass."
],
[
7.35,
9.39,
"And when the AI gives up, ask again."
],
[
9.92,
10.71,
"Thank you."
],
[
10.89,
12.75,
"We are happy to take your questions."
]
],
"key": "430429ae79cc"
}
];
