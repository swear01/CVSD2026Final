window.TIMING = [
{
"id": "title",
"title": "Seam Carving Engine",
"dur": 12.859,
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
"key": "b8ef915d4ed4"
},
{
"id": "model",
"title": "Teamwork distribution",
"dur": 32.842,
"cues": {
"mir": 0.0,
"claude": 3.477,
"five": 7.552,
"twelve": 18.028,
"day": 28.372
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
6.92,
"Everything is a miracle of Claude Opus 5.6."
],
[
7.55,
8.44,
"Here is why."
],
[
8.62,
14.42,
"With Opus 5.5 and GPT 6, we optimized our old design for five weeks,"
],
[
14.42,
17.85,
"and reached an area-time product of 3.86."
],
[
18.03,
20.13,
"Then we switched to Opus 5.6."
],
[
20.31,
24.74,
"Only 12 hours after the old design, we submitted a new one,"
],
[
24.74,
28.19,
"and its first version was already better: 3.63."
],
[
28.37,
31.41,
"After 29 hours, we had 3.11."
]
],
"key": "619a2c684dc3"
},
{
"id": "bench",
"title": "Why we upgraded the model",
"dur": 68.484,
"cues": {
"rel": 0.0,
"gdp": 6.948,
"old": 20.968,
"new": 28.799,
"before": 31.809,
"hint": 42.355,
"after": 46.911,
"gpt": 56.017
},
"caps": [
[
0.0,
5.12,
"Opus 5.6 came out on December 21, two days before the deadline."
],
[
5.3,
6.77,
"Why did we switch at once?"
],
[
6.95,
11.26,
"Look at GDPx, a public benchmark from SemiAnalysis."
],
[
11.44,
15.89,
"Its chip design part tests verification, RTL design for power,"
],
[
15.89,
18.8,
"performance and area, and physical design."
],
[
18.98,
20.79,
"This is exactly our project."
],
[
20.97,
23.35,
"Opus 5.5 scores 5 percent."
],
[
23.53,
28.62,
"GPT 6.3 Astra, the best model we had before, scores 29."
],
[
28.8,
31.18,
"Opus 5.6 scores 61."
],
[
31.81,
34.35,
"We saw this difference in our own project, too."
],
[
34.53,
39.6,
"Weeks earlier, an Opus 5.5 agent tried to run the DP from the bottom."
],
[
39.78,
42.18,
"The ties came out different, so it gave up."
],
[
42.36,
46.73,
"Later, we heard that another team was aiming at 55 thousand cycles."
],
[
46.91,
48.74,
"We asked Opus 5.6."
],
[
48.92,
55.84,
"After 11 minutes, it had a new architecture, and a model that was exact on 394 images."
],
[
56.02,
63.06,
"GPT 6.3 found the same idea, but it expected a worse area-time product than our old design."
],
[
63.24,
67.05,
"Opus 5.6 then turned the idea into a better chip."
]
],
"key": "e5ef25221d11"
},
{
"id": "problem",
"title": "Problem: remove 32 seams, one after another",
"dur": 40.664,
"cues": {
"img": 0.0,
"dp": 10.542,
"par": 15.076,
"trace": 17.957,
"cut": 20.25,
"again": 25.378,
"hard": 28.754,
"goal": 34.957
},
"caps": [
[
0.0,
1.05,
"Now, the problem."
],
[
1.23,
6.98,
"The input is a grey image, with 188 columns and 128 rows."
],
[
7.16,
9.91,
"We must remove up to 32 vertical seams."
],
[
10.54,
14.9,
"For each seam, dynamic programming runs from the top row to the bottom row."
],
[
15.08,
17.78,
"Every pixel takes the cheapest of three parents."
],
[
17.96,
20.07,
"Then we trace the best path back to the top."
],
[
20.25,
21.61,
"This path is the seam."
],
[
21.79,
25.2,
"We remove it, and the image becomes one column narrower."
],
[
25.38,
28.12,
"Then we do it again, up to 32 times."
],
[
28.75,
31.52,
"Each seam needs the image left by the one before."
],
[
31.7,
34.78,
"And the output must be bit exact, even for ties."
],
[
34.96,
39.23,
"The goal is the lowest product of die area, clock period, and cycles."
]
],
"key": "fa96f2967d37"
},
{
"id": "repeat",
"title": "The old design did almost the same work 32 times",
"dur": 28.866,
"cues": {
"v6": 0.0,
"diff": 6.132,
"bars": 13.024,
"ask": 20.128
},
"caps": [
[
0.0,
5.5,
"Our old design, version 6, ran the DP on almost all pixels, for every seam."
],
[
6.13,
7.88,
"But look at what really changes."
],
[
8.06,
9.92,
"On the left, we remove the seams."
],
[
10.1,
12.84,
"On the right, the bright cells are the costs that changed."
],
[
13.02,
15.92,
"On average, it is only about one cost in nine."
],
[
16.1,
19.5,
"All the others are computed again, and give the same value."
],
[
20.13,
22.85,
"So the big question is: can we prove, cheaply,"
],
[
22.85,
24.74,
"which old costs are still valid?"
],
[
24.92,
27.44,
"The new architecture does this with three ideas."
]
],
"key": "f61c7965c9ee"
},
{
"id": "meet",
"title": "Big change 1: two DPs that meet in the middle",
"dur": 61.501,
"cues": {
"two": 0.0,
"sum": 7.075,
"cone": 12.603,
"pipe": 28.324,
"tie": 40.425,
"key": 49.501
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
11.97,
"There, we add F and G for every column, and the smallest sum gives the best seam."
],
[
12.6,
13.88,
"Why is this useful?"
],
[
14.06,
18.28,
"After a seam is removed, a change can move only one column per row."
],
[
18.46,
22.09,
"Over 128 rows, it can reach the whole width."
],
[
22.27,
25.51,
"With half the height, it can spread only half as far,"
],
[
25.51,
27.69,
"so much less must be computed again."
],
[
28.32,
29.52,
"It is also cheap."
],
[
29.7,
31.76,
"Both halves use the same arithmetic."
],
[
31.94,
34.55,
"A row must wait six cycles for the row before it."
],
[
34.73,
39.79,
"The other half fills this gap, so both halves share one datapath with 24 lanes."
],
[
40.42,
42.04,
"The difficult part is ties."
],
[
42.22,
47.06,
"The golden result decides them from the top, but G runs in the reverse direction."
],
[
47.24,
49.32,
"This is where the earlier attempt stopped."
],
[
49.5,
53.3,
"So for each pair of neighbouring columns, we store a 7-bit key."
],
[
53.48,
57.44,
"It says in which row their best paths merge, and which side wins there."
],
[
57.62,
60.07,
"With this key, the result is bit exact."
]
],
"key": "971fabbfc5fa"
},
{
"id": "window",
"title": "Big change 2: recompute a window, then check its border",
"dur": 57.35,
"cues": {
"slab": 0.0,
"win": 5.505,
"why": 8.793,
"cmp": 14.682,
"fail": 24.119,
"pred": 28.519,
"wrong": 39.355,
"tune": 48.734
},
"caps": [
[
0.0,
1.14,
"Second, the window."
],
[
1.32,
5.32,
"We divide each row into eight slabs of up to 24 pixels,"
],
[
5.5,
8.16,
"and recompute only the slabs near the last seam."
],
[
8.79,
11.1,
"How do we know that the outside is still correct?"
],
[
11.28,
14.5,
"It depends on the inside only through the border column."
],
[
14.68,
20.64,
"So we store the old border values in SRAM, and compare them with the new ones, row by row."
],
[
20.82,
23.94,
"If they are equal, everything outside is still valid."
],
[
24.12,
26.73,
"If one is different, we repeat only that half,"
],
[
26.73,
27.89,
"with a wider window."
],
[
28.52,
31.44,
"A repeat is expensive, so we also predict it."
],
[
31.62,
35.72,
"When the best paths between the seam and a border have already merged,"
],
[
35.72,
39.17,
"the check will probably fail, so we widen the window first."
],
[
39.35,
42.98,
"A wrong guess costs cycles, but it never changes the result,"
],
[
42.98,
44.89,
"because the check still decides."
],
[
45.07,
48.1,
"In the two scored images, only four checks fail."
],
[
48.73,
53.76,
"We chose the margins on 75 photographs, and checked them on 74 others,"
],
[
53.76,
55.92,
"not on the two scored images."
]
],
"key": "36bb973934a2"
},
{
"id": "hole",
"title": "Big change 3: close the hole near the seam",
"dur": 31.876,
"cues": {
"usual": 0.0,
"ours": 8.624,
"read": 16.429,
"first": 21.774
},
"caps": [
[
0.0,
1.84,
"Third, the hole that the seam leaves."
],
[
2.02,
5.45,
"The usual way moves every pixel to the right of the seam,"
],
[
5.45,
7.99,
"and writes back a large part of the image."
],
[
8.62,
12.96,
"Instead, we choose one slab near the seam, and make it one pixel shorter."
],
[
13.14,
16.25,
"Only the pixels between the seam and that slab move."
],
[
16.43,
19.47,
"This happens during the read that feeds the DP,"
],
[
19.47,
21.14,
"so we need no extra pass."
],
[
21.77,
23.66,
"The first seam is a special case."
],
[
23.84,
28.01,
"We have no old costs yet, so we run one DP from top to bottom,"
],
[
28.01,
30.45,
"while the image is still being loaded."
]
],
"key": "706a1d9ce8cf"
},
{
"id": "hw",
"title": "The three changes together: one third fewer cycles",
"dur": 52.17,
"cues": {
"mem": 0.0,
"ptr": 5.355,
"bor": 9.407,
"flow": 12.946,
"abl": 21.614,
"abl2": 30.817,
"trade": 35.383,
"cost": 40.429,
"net": 46.849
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
18.35,
20.98,
"The backtrace then decides the next window."
],
[
21.61,
23.31,
"How much does each idea give?"
],
[
23.49,
27.55,
"In our early model, the old design needs 90 thousand cycles."
],
[
27.73,
30.64,
"With the window alone, it is 74 thousand."
],
[
30.82,
34.75,
"With two DPs that meet in the middle, it is 59 thousand."
],
[
35.38,
40.25,
"The first real chip, version 7, needed 32 percent fewer cycles."
],
[
40.43,
46.67,
"But the die grew by 28 percent, and the clock period went up to 1.74 nanoseconds."
],
[
46.85,
50.74,
"So at first, the area-time product was only 6 percent better."
]
],
"key": "b4a1b38d6f88"
},
{
"id": "result",
"title": "Then nine smaller steps: another 14%",
"dur": 35.358,
"cues": {
"chart": 0.0,
"steps": 4.211,
"clk": 7.844,
"first": 13.84,
"better": 16.494,
"final": 19.23,
"photo": 28.213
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
7.84,
13.66,
"For example, a pair of inverting cells before each SRAM clock pin gave a shorter period."
],
[
13.84,
16.31,
"Words that did not change are not written back."
],
[
16.49,
18.6,
"And better windows save more cycles."
],
[
19.23,
22.33,
"Together, the small steps gave another 14 percent."
],
[
22.51,
28.03,
"The final version has 3.11, which is 19 percent lower than version 6."
],
[
28.21,
33.93,
"And on 149 photographs, the mean cycle count is 37 percent lower."
]
],
"key": "e8012d1ffa51"
},
{
"id": "grind",
"title": "How AI ground out the small steps",
"dur": 25.348,
"cues": {
"curve": 0.0,
"stop": 13.842,
"push": 15.559,
"zero": 17.135,
"floor": 18.468
},
"caps": [
[
0.0,
5.35,
"This is the last small step, from 1.56 to 1.54 nanoseconds."
],
[
5.53,
9.96,
"Each point is a routed layout, and shows how many endpoints still miss the timing."
],
[
10.14,
13.66,
"After each one, the AI changed a few cells, and routed again."
],
[
13.84,
15.38,
"At 42, it gave up."
],
[
15.56,
18.29,
"We told it to keep going, and it reached zero."
],
[
18.47,
19.77,
"Now we are at the floor."
],
[
19.95,
23.92,
"The SRAM itself needs 1.536 nanoseconds."
]
],
"key": "39a791c6358b"
},
{
"id": "verify",
"title": "Passing images is not a proof",
"dur": 46.028,
"cues": {
"nums": 0.0,
"lesson": 10.444,
"eq": 17.851,
"limits": 29.032,
"lvs": 35.104,
"slow": 40.006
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
10.44,
12.62,
"But passing images is not a proof."
],
[
12.8,
15.97,
"We once cut the costs to 11 bits, to save area."
],
[
16.15,
17.67,
"Every image test passed."
],
[
17.85,
19.71,
"Then a small model found an error."
],
[
19.89,
26.32,
"From 2,047 on, all costs look the same, so the border check can miss a real change."
],
[
26.5,
28.4,
"We never submitted this version."
],
[
29.03,
30.87,
"Our design also has limits."
],
[
31.05,
34.92,
"There is no setup margin left at 1.54 nanoseconds."
],
[
35.1,
39.83,
"The raw LVS result fails, but only on the SRAM black-box ports."
],
[
40.01,
44.6,
"And on difficult images, the final version can be slower than version 13."
]
],
"key": "c458ba016985"
},
{
"id": "ai",
"title": "AI usage: AI did all the design work",
"dur": 50.285,
"cues": {
"all": 0.0,
"hours": 7.653,
"models": 18.817,
"org": 23.192,
"human": 29.837,
"try": 33.99,
"again": 43.007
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
7.65,
13.6,
"That is about 810 hours of agent working time, in 535 sessions."
],
[
13.78,
18.64,
"About 60 percent was Claude, and 40 percent was Codex with GPT 6."
],
[
18.82,
22.56,
"The new architecture was mostly made with Opus 5.6."
],
[
23.19,
24.98,
"One main agent split the work."
],
[
25.16,
29.21,
"Other agents ran experiments, and separate agents checked the results."
],
[
29.84,
31.39,
"So what did the humans do?"
],
[
31.57,
33.81,
"We set the targets, and we said: try it."
],
[
33.99,
38.71,
"Opus 5.6 first advised us not to build the new architecture,"
],
[
38.71,
41.26,
"because only 26 hours were left."
],
[
41.44,
42.83,
"We said, try it anyway."
],
[
43.01,
47.38,
"And when it gave up at 1.54 nanoseconds, we said, keep going."
],
[
47.56,
48.85,
"Both times, it worked."
]
],
"key": "23b6c1e9e531"
},
{
"id": "end",
"title": "What we learned",
"dur": 14.265,
"cues": {
"a": 0.0,
"b": 4.02,
"c": 7.342,
"d": 10.017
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
7.16,
"Do not trust a result only because the tests pass."
],
[
7.34,
9.39,
"And when the AI gives up, ask again."
],
[
10.02,
10.8,
"Thank you."
],
[
10.98,
12.84,
"We are happy to take your questions."
]
],
"key": "e1a49e678cda"
}
];
