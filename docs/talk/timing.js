window.TIMING = [
{
"id": "title",
"title": "Seam Carving Engine",
"dur": 21.435,
"cues": {
"names": 0.0,
"base": 8.016
},
"caps": [
[
0.0,
1.71,
"Hi everyone, we're team 055."
],
[
1.84,
4.27,
"You all built a seam carver too, so we'll keep the problem short."
],
[
4.4,
5.58,
"Oh, and this isn't a video."
],
[
5.71,
7.54,
"The browser carved those seams itself, just now."
],
[
8.02,
9.3,
"Let me show you the ending first."
],
[
9.43,
12.29,
"After five weeks we had version 6, and we thought it was pretty solid."
],
[
12.42,
15.46,
"Then, right before the deadline, we threw out the architecture and started over."
],
[
15.59,
18.46,
"Twenty nine hours later, our score was almost twenty percent better."
],
[
18.59,
20.26,
"This talk is about those twenty nine hours."
]
],
"key": "6a782fb323da"
},
{
"id": "problem",
"title": "The problem",
"dur": 21.018,
"cues": {
"img": 0.0,
"cost": 4.258,
"seam": 6.608,
"repeat": 12.397,
"score": 14.758
},
"caps": [
[
0.0,
0.95,
"So, the problem first."
],
[
1.08,
3.36,
"The chip gets a small photo, and it has to make it narrower,"
],
[
3.36,
4.13,
"without squeezing it."
],
[
4.26,
6.48,
"It looks for edges, because a cut through an edge looks bad."
],
[
6.61,
8.5,
"Then it finds the cheapest path from top to bottom."
],
[
8.63,
9.37,
"That's a seam."
],
[
9.5,
12.27,
"One pixel in every row, and each step moves at most one column."
],
[
12.4,
14.63,
"Take it out, and start again, up to 32 times."
],
[
14.76,
16.06,
"The score is chip area times time."
],
[
16.19,
19.84,
"So the chip has to be small and fast, and every pixel has to match the golden answer."
]
],
"key": "c16774a6b682"
},
{
"id": "waste",
"title": "Only one cost in nine changes",
"dur": 28.484,
"cues": {
"v6": 0.0,
"diff": 8.344,
"bars": 17.167,
"goal": 22.004
},
"caps": [
[
0.0,
2.76,
"Version 6 worked the way most designs in this class probably do."
],
[
2.89,
6.16,
"You take out one seam, and then you run the DP over almost the whole image again."
],
[
6.29,
7.86,
"Thirty two seams, thirty two sweeps."
],
[
8.34,
9.86,
"At some point we asked a simple question."
],
[
9.99,
11.87,
"What actually changes after one seam is gone?"
],
[
12.6,
13.44,
"Watch the bright part."
],
[
13.57,
14.68,
"Those costs got a new number."
],
[
14.81,
17.04,
"Everything in the dark is exactly the same as before."
],
[
17.17,
18.41,
"On average, that's one in nine."
],
[
18.54,
21.52,
"The other eight times, our hardware worked hard to get the number it already had."
],
[
22.0,
23.26,
"So we turned the question around."
],
[
23.39,
25.95,
"Can we prove that an old cost is still right, without computing it?"
],
[
26.08,
27.3,
"We needed three ideas for that."
]
],
"key": "e540f4267d11"
},
{
"id": "meet",
"title": "Idea 1: two DPs meet in the middle",
"dur": 40.013,
"cues": {
"cone": 0.0,
"two": 8.753,
"sum": 17.66,
"pipe": 23.409
},
"caps": [
[
0.0,
1.51,
"First, why is it hard to skip anything?"
],
[
1.64,
2.58,
"Because a change spreads."
],
[
2.71,
4.64,
"It can move one column to the side in every row."
],
[
4.77,
7.77,
"Give it all 128 rows, and it can reach almost everything."
],
[
8.75,
9.87,
"So we cut the height in half."
],
[
10.0,
12.08,
"One DP, we call it F, runs down from the top."
],
[
12.21,
13.91,
"A second one, G, comes up from the bottom."
],
[
14.04,
16.93,
"They stop in the middle, and a change has only half the distance to spread."
],
[
17.66,
19.06,
"These are the real costs, by the way."
],
[
19.19,
21.39,
"Where the blue and the orange side meet, we add them up,"
],
[
21.39,
22.93,
"and the lowest point gives us the seam."
],
[
23.41,
25.74,
"And the best part is, the second DP is almost free."
],
[
25.87,
28.13,
"Once a row starts, the next row has to wait six cycles."
],
[
28.26,
30.4,
"Version 6 needed that time to read the whole row."
],
[
30.53,
33.85,
"We only read a narrow strip around the seam, and in a minute you'll see why that's safe."
],
[
33.98,
35.54,
"So there's a gap, and we do nothing in it."
],
[
35.67,
36.73,
"The other half fits right in."
],
[
37.26,
38.83,
"Same 24 lanes, twice the work."
]
],
"key": "1b98b59729ea"
},
{
"id": "tie",
"title": "The hard part: seven bits solve every tie",
"dur": 39.797,
"cues": {
"tie": 0.0,
"geom": 12.327,
"key": 21.437,
"cmp": 27.324
},
"caps": [
[
0.0,
1.74,
"Okay, but there's a problem, and it's ties."
],
[
1.87,
4.12,
"You know the golden answer breaks a tie from the top down."
],
[
4.25,
5.42,
"But G comes from the bottom."
],
[
5.55,
7.77,
"It hasn't seen the top yet, so how can it know who wins?"
],
[
7.9,
9.19,
"And you can't just hope for the best."
],
[
9.32,
11.85,
"In the public images, almost every seam has a tie somewhere."
],
[
12.33,
13.31,
"What saved us is this."
],
[
13.44,
15.07,
"These are the real best paths of one image."
],
[
15.2,
16.74,
"Think of small rivers running down a hill."
],
[
16.87,
17.72,
"They never cross."
],
[
17.85,
20.26,
"And once two of them join, they stay together all the way down."
],
[
21.44,
23.71,
"So for two neighbours, we only need to remember two things."
],
[
23.84,
25.64,
"Which row they join in, and which side wins."
],
[
25.77,
26.59,
"That's seven bits."
],
[
27.32,
28.2,
"And now the nice part."
],
[
28.33,
30.2,
"It works for any two columns, even far apart."
],
[
30.33,
33.22,
"Look at all the neighbours between them, and find the pair that joins last."
],
[
33.75,
36.8,
"That's exactly where our two rivers meet, and its winner is the golden winner."
],
[
36.93,
38.62,
"And we never had to follow a path to find out."
]
],
"key": "686a1607530d"
},
{
"id": "window",
"title": "Idea 2: compute a window, check the border",
"dur": 58.575,
"cues": {
"slab": 0.0,
"win": 5.151,
"full": 7.443,
"why": 13.588,
"check": 18.455,
"fail": 30.367,
"pred": 37.199,
"wrong": 47.572
},
"caps": [
[
0.0,
1.51,
"The second idea is about the width."
],
[
1.64,
4.06,
"We cut each row into slabs of up to 24 pixels,"
],
[
4.06,
6.96,
"one for each lane, and we only compute the slabs around the last seam."
],
[
7.44,
8.75,
"But is the rest really still correct?"
],
[
8.88,
10.49,
"We could keep all the old costs and compare."
],
[
10.62,
12.37,
"That would take more than 40 extra SRAMs."
],
[
12.5,
13.11,
"No way."
],
[
13.59,
16.03,
"So think of the window as a room with one door on each side."
],
[
16.16,
17.82,
"Nothing gets out unless it goes through a door."
],
[
18.45,
20.06,
"That means we only have to watch the doors."
],
[
20.19,
22.5,
"We keep the old border in SRAM, with the costs,"
],
[
22.5,
25.21,
"the directions, and the tie keys for G, and we check it row by row."
],
[
25.34,
27.78,
"If nothing changed at the border, nothing changed outside."
],
[
27.91,
29.89,
"That's true for any image, so it's a real proof."
],
[
30.37,
31.49,
"And if one row is different?"
],
[
31.62,
33.4,
"Here's a real case, after seam 29."
],
[
34.03,
37.07,
"Something got out on the right, so we run that half again with a bigger window."
],
[
37.2,
39.01,
"That's expensive, so we try to see it coming."
],
[
39.14,
40.01,
"Remember the rivers?"
],
[
40.14,
42.76,
"If all the paths from the seam to the border have already joined,"
],
[
42.76,
43.56,
"that's like a fuse."
],
[
43.69,
45.32,
"The change will probably run right along it."
],
[
45.45,
47.44,
"So we open the window wider before we even start."
],
[
47.57,
48.62,
"Sometimes we guess wrong."
],
[
48.75,
49.42,
"That's fine."
],
[
49.55,
52.06,
"It costs a bit of time, but the check still protects the answer."
],
[
52.19,
54.74,
"Here are the real windows of the two public images that get scored."
],
[
54.87,
57.4,
"Out of 62 updates, only two had to run a half again."
]
],
"key": "ec20070cdd47"
},
{
"id": "hole",
"title": "Idea 3: close the hole near the seam",
"dur": 33.0,
"cues": {
"usual": 0.0,
"ours": 8.202,
"read": 14.23,
"mirror": 21.225
},
"caps": [
[
0.0,
1.32,
"The third idea is about the hole."
],
[
1.45,
2.34,
"You know how it goes."
],
[
2.47,
5.14,
"You delete one pixel, and everything on the right has to move over."
],
[
5.27,
6.17,
"Look at all that red."
],
[
6.3,
7.72,
"Somebody has to write all of that back."
],
[
8.2,
8.93,
"We don't do that."
],
[
9.06,
11.85,
"We pick one slab close to the seam and let it get one pixel shorter."
],
[
11.98,
13.5,
"Now only this little strip has to move."
],
[
14.23,
16.3,
"And it moves while the DP is reading it anyway,"
],
[
16.3,
18.45,
"so most of the time, we don't need an extra pass."
],
[
18.58,
20.74,
"If a pixel didn't change, we don't write it back at all."
],
[
21.22,
22.51,
"This gave us a new problem, though."
],
[
22.64,
25.84,
"The top and the bottom half often want to write into the same SRAM at the"
],
[
25.84,
27.24,
"same time, and only one of them can."
],
[
27.37,
29.41,
"So we store the bottom half flipped, like in a mirror."
],
[
29.54,
31.82,
"Now they usually want different SRAMs, and both can write."
]
],
"key": "87b6f20554c3"
},
{
"id": "mem",
"title": "32 small SRAMs, and almost no space left",
"dur": 20.058,
"cues": {
"img": 0.0,
"ptr": 9.456,
"bor": 14.78
},
"caps": [
[
0.0,
3.55,
"All of this fits into 32 small SRAMs, and this is where they sit on our chip."
],
[
3.68,
6.25,
"Most of them hold the image, and every single word is used."
],
[
6.38,
8.98,
"One read gives us a whole slab, one pixel for every lane."
],
[
9.46,
10.71,
"Five of them hold the directions."
],
[
10.84,
13.86,
"We shift the order a little from row to row, so the backtrace can jump five"
],
[
13.86,
14.65,
"rows with one read."
],
[
14.78,
16.15,
"And the last three hold the borders."
],
[
16.28,
17.14,
"Those are full, too."
],
[
17.27,
18.88,
"I mean really full, down to the last bit."
]
],
"key": "f82a57214920"
},
{
"id": "gain",
"title": "The redesign gave 6%, nine small steps gave 14%",
"dur": 43.525,
"cues": {
"race": 0.0,
"left": 6.523,
"win": 11.625,
"chip": 16.035,
"small": 27.746,
"final": 35.895
},
"caps": [
[
0.0,
0.8,
"So was it worth it?"
],
[
0.93,
2.41,
"Here are both chips on the same photo."
],
[
2.54,
6.39,
"This is a replay of the real simulation, and every flash is a read from the image memory."
],
[
6.52,
8.7,
"Our chip, on the right, only touches the part it needs."
],
[
8.83,
11.5,
"Version 6, on the left, goes over the image again and again."
],
[
11.63,
14.46,
"It reads less than half as much, and it's done while the old one still has"
],
[
14.46,
15.56,
"a third of its seams to go."
],
[
16.04,
17.37,
"But the score is area times time."
],
[
17.5,
20.29,
"When we built the first real chip, honestly, it was kind of a letdown."
],
[
20.42,
22.94,
"A third of the cycles were gone, so the box gets a lot lower."
],
[
23.07,
25.22,
"But the chip also got bigger, and the clock got slower."
],
[
25.35,
27.27,
"After all that work, we were six percent better."
],
[
27.75,
30.15,
"The rest came from nine small steps in the next 17 hours."
],
[
30.28,
31.5,
"The biggest one is almost funny."
],
[
31.63,
34.12,
"We put two inverters in front of every SRAM clock pin,"
],
[
34.12,
35.77,
"and that alone gave us almost five percent."
],
[
35.9,
36.93,
"None of them looks exciting."
],
[
37.06,
39.86,
"But together they gave us more than twice as much as the big redesign."
],
[
39.99,
42.35,
"Of course, without the redesign, there was nothing to polish."
]
],
"key": "f9faf5a3de41"
},
{
"id": "choose",
"title": "We didn't tune for the scored images",
"dur": 20.991,
"cues": {
"fair": 0.0,
"ex": 8.75,
"photo": 14.243,
"avg": 17.402
},
"caps": [
[
0.0,
1.19,
"How do you decide what to keep?"
],
[
1.32,
4.34,
"We had one rule: never tune for the two public images that get scored."
],
[
4.47,
6.76,
"So we picked our window settings on 75 photos,"
],
[
6.76,
8.27,
"and checked them on 74 others."
],
[
8.75,
11.22,
"One setting was faster on those two, and they count for the score."
],
[
11.35,
13.04,
"But it was slower on both groups of photos."
],
[
13.17,
14.11,
"So we threw it away."
],
[
14.24,
15.08,
"And it paid off."
],
[
15.21,
17.27,
"Every single photo is faster than on version 6."
],
[
17.4,
19.81,
"On average, they need 37 percent fewer cycles."
]
],
"key": "4fb6944fea85"
},
{
"id": "verify",
"title": "Every image passed, and it was still wrong",
"dur": 33.662,
"cues": {
"nums": 0.0,
"elev": 9.135,
"eq": 14.688,
"never": 28.356
},
"caps": [
[
0.0,
2.52,
"When you skip most of the work, is the result really still correct?"
],
[
2.65,
5.02,
"We compared the chip with a separate reference program,"
],
[
5.02,
7.69,
"on real images, and on thousands of nasty ones full of ties."
],
[
7.82,
8.65,
"Everything passed."
],
[
9.13,
10.14,
"But that isn't enough."
],
[
10.27,
13.17,
"At one point, we cut the costs down to 11 bits to save some area."
],
[
13.3,
14.21,
"Every image passed."
],
[
14.69,
17.48,
"Then a tiny model tried every possible case, and it found a bug."
],
[
17.61,
19.93,
"Think of a bathroom scale that stops at a hundred kilos."
],
[
20.06,
21.97,
"Two heavy people step on it, one after the other,"
],
[
21.97,
23.12,
"and it shows the same number."
],
[
23.25,
24.68,
"That's what happened to our border check."
],
[
24.81,
26.93,
"It saw two equal numbers and said, nothing changed."
],
[
27.06,
27.88,
"But something did."
],
[
28.36,
29.78,
"Luckily, that version never went out."
],
[
29.91,
32.48,
"Now, when a cost hits the limit, we always treat it as changed."
]
],
"key": "c509d6d58036"
},
{
"id": "grind",
"title": "The last 0.02 nanoseconds",
"dur": 23.008,
"cues": {
"curve": 0.0,
"stop": 11.563,
"push": 14.685,
"zero": 16.357,
"floor": 18.203
},
"caps": [
[
0.0,
1.11,
"The last fight was the clock."
],
[
1.24,
4.43,
"We wanted to go from 1.56 to 1.54 nanoseconds."
],
[
4.56,
6.55,
"Each red dot stands for a path that's still too slow."
],
[
6.68,
8.84,
"The AI changed a few cells, ran the routing again,"
],
[
8.84,
10.08,
"and looked at what was left."
],
[
10.21,
11.08,
"Again and again."
],
[
11.56,
14.21,
"Then it got stuck at 42, and it told us, that's it for today."
],
[
14.69,
16.23,
"We came back later and said, keep going."
],
[
16.36,
18.07,
"Within an hour and a half, they were all gone."
],
[
18.2,
20.15,
"Now we're almost at the limit of the SRAM itself."
],
[
20.28,
21.83,
"With this clock, there's nothing left to take."
]
],
"key": "b9e1222689fe"
},
{
"id": "after",
"title": "After the deadline: two clocks",
"dur": 44.924,
"cues": {
"why": 0.0,
"two": 11.536,
"count": 17.442,
"high": 19.815,
"low": 21.657,
"both": 24.858,
"safe": 27.671,
"gain": 33.733,
"ring": 37.946
},
"caps": [
[
0.0,
0.73,
"Or so we thought."
],
[
0.86,
2.37,
"After the deadline, we just kept going."
],
[
2.5,
4.14,
"So this part is not in our submission."
],
[
4.27,
6.38,
"The chip we handed in has one clock for everything."
],
[
6.51,
8.9,
"Moving the image in and out takes more than a third of the time,"
],
[
8.9,
11.06,
"and all of it runs at the speed of the SRAMs."
],
[
11.54,
12.52,
"So we tried two clocks."
],
[
12.65,
14.66,
"The outside ticks every 1.1 nanoseconds."
],
[
14.79,
17.31,
"That's too fast for the SRAMs, so the core needs a slower one."
],
[
17.44,
19.68,
"A small counter goes one, two, three, again and again."
],
[
19.81,
21.53,
"On one, we let the high half of the tick through."
],
[
21.66,
23.58,
"On two, we let the low half through, upside down."
],
[
23.71,
24.73,
"And on three, nothing."
],
[
24.86,
27.54,
"Put them together, and you get two even steps for every three ticks."
],
[
27.67,
30.85,
"Each step is 1.65 nanoseconds, and that's enough for the SRAMs."
],
[
30.98,
33.25,
"That clock is just a counter, two gates, and an OR."
],
[
33.73,
34.83,
"Now the pins run fast."
],
[
34.96,
37.47,
"And with the next tricks, the core is almost as fast as before."
],
[
37.95,
40.7,
"We also moved the SRAMs into a ring, with the logic in the middle."
],
[
40.83,
43.74,
"It's the same circuit, but more than two thirds of the slow paths were gone."
]
],
"key": "5f324aa72e7d"
},
{
"id": "tricks",
"title": "After the deadline: three more tricks",
"dur": 29.816,
"cues": {
"back": 0.0,
"five": 3.013,
"bits": 5.36,
"eleven": 9.425,
"slow": 10.578,
"same": 14.921,
"early": 17.386,
"guess": 21.585,
"hit": 24.814
},
"caps": [
[
0.0,
2.88,
"The core clock is a bit slower now, so the rows can start closer together."
],
[
3.01,
4.88,
"A new row starts every five cycles, not six."
],
[
5.36,
6.75,
"The 11-bit costs are also back."
],
[
6.88,
9.29,
"Some costs need 14 bits, but most of them are small."
],
[
9.42,
10.45,
"So we only keep 11."
],
[
10.58,
14.79,
"And if the best path doesn't fit, we run that pass again in a slow mode, with all 14 bits."
],
[
14.92,
16.91,
"Same answer, and about six percent less logic."
],
[
17.39,
18.33,
"And this one is new."
],
[
18.46,
21.46,
"When we pick the best path, we also remember a runner-up that never touches it."
],
[
21.59,
23.58,
"Then the next pass starts, and while it's still running,"
],
[
23.58,
24.68,
"we already trace the runner-up."
],
[
24.81,
26.89,
"If it wins, its path is ready, and we skip the wait."
],
[
27.02,
28.64,
"If not, we trace the right one, like before."
]
],
"key": "bacd7ccf92d2"
},
{
"id": "more",
"title": "After the deadline: the score",
"dur": 29.536,
"cues": {
"score": 0.0,
"bug": 4.164,
"gap": 9.395,
"fix": 11.614,
"ok": 13.728,
"total": 15.533,
"post": 21.761,
"best": 25.494
},
"caps": [
[
0.0,
3.68,
"In five more versions, our score went from 3.11 down to 2.74."
],
[
4.16,
5.63,
"All six public images were correct."
],
[
5.76,
9.26,
"But we built 301 special images, and one of them broke the last four versions."
],
[
9.4,
11.48,
"The next row came too early, and a queue ran over."
],
[
11.61,
13.25,
"So now, in that one case, the row waits."
],
[
13.73,
15.4,
"The next version got all 301 right."
],
[
15.53,
17.81,
"The newest one runs at 1.04 nanoseconds."
],
[
17.94,
21.63,
"After layout, that's 2.65, fifteen percent better than what we handed in."
],
[
21.76,
24.11,
"All 13 images we ran on that layout were right,"
],
[
24.11,
25.36,
"with no timing violations."
],
[
25.49,
26.39,
"But it's an experiment."
],
[
26.52,
28.36,
"The score we handed in is 3.11."
]
],
"key": "a2822adf341d"
},
{
"id": "models",
"title": "Teamwork: which AI did what?",
"dur": 52.005,
"cues": {
"team": 0.0,
"o55": 6.545,
"opus": 13.531,
"astra": 22.784,
"lead": 35.664,
"gdp": 46.402
},
"caps": [
[
0.0,
0.89,
"So, who did all this?"
],
[
1.02,
2.36,
"AI did all of the design work."
],
[
2.49,
4.63,
"And yes, we mean that literally, at least for the new chip."
],
[
4.76,
6.06,
"But the models were very different."
],
[
6.54,
10.06,
"Back in November, Opus 5.5 already tried to run the DP from the bottom."
],
[
10.19,
13.05,
"It ran into the ties, not a single path was right, and it gave up."
],
[
13.53,
16.14,
"Then, on December 22, we asked Opus 5.6."
],
[
16.27,
17.56,
"It was one day old at that point."
],
[
17.69,
22.3,
"11 minutes later, we had this architecture, with a model that was right on all 394 images."
],
[
22.78,
26.77,
"GPT 6.3 Astra got the same question, and it found the same idea by itself."
],
[
26.9,
29.26,
"It even noticed some memory conflicts that Opus had missed."
],
[
29.39,
32.38,
"But to be fair, we had asked it to stay close to 29 SRAMs."
],
[
32.51,
35.18,
"So a lot of data went into registers, and the chip looked too big."
],
[
35.66,
37.12,
"Then Opus 5.6 took over."
],
[
37.25,
40.2,
"It went for 32 SRAMs, it wrote the main part of the RTL,"
],
[
40.2,
41.71,
"and the next morning we had a chip."
],
[
41.84,
44.15,
"Astra wrote some of the other parts, and it caught a real bug."
],
[
44.28,
46.27,
"Opus 5.6 turned it into a finished chip."
],
[
46.4,
47.79,
"That wasn't a fair test, of course."
],
[
47.92,
49.71,
"But there's a public benchmark for chip design,"
],
[
49.71,
50.83,
"and it shows the same order."
]
],
"key": "4c9472125f17"
},
{
"id": "ai",
"title": "AI usage, and what the two of us did",
"dur": 42.958,
"cues": {
"hours": 0.0,
"tokens": 5.409,
"human": 14.058,
"roles": 17.64,
"no": 20.489,
"try": 23.009,
"wish": 29.453,
"ask": 33.257,
"got": 37.645
},
"caps": [
[
0.0,
2.22,
"All in all, that's about 800 hours of AI work."
],
[
2.35,
5.28,
"One main agent gave out the tasks, and other agents checked the results."
],
[
5.41,
9.03,
"The models read 38 billion tokens, almost all of them from the cache,"
],
[
9.03,
10.47,
"and they wrote 110 million."
],
[
10.6,
13.58,
"At API prices, that's about fifteen and a half thousand dollars."
],
[
14.06,
15.25,
"So what did the two of us do?"
],
[
15.38,
17.51,
"We took this problem to all the big AI models together."
],
[
17.64,
19.02,
"One of us ran the AI sessions."
],
[
19.15,
20.36,
"The other one brought the ideas."
],
[
20.49,
22.53,
"And when the AI wanted to stop, we didn't let it."
],
[
23.01,
26.74,
"Opus 5.6 had just found the new architecture, and then it told us not to build it."
],
[
26.87,
27.78,
"There wasn't enough time."
],
[
27.91,
28.97,
"We said, try it anyway."
],
[
29.45,
30.62,
"And a classmate had a great tip."
],
[
30.75,
31.9,
"Don't tell Opus how to do it."
],
[
32.03,
33.13,
"Just tell it the score you want."
],
[
33.26,
34.96,
"So on the last day, we made three wishes."
],
[
35.09,
36.01,
"3.35."
],
[
36.14,
36.66,
"3.0."
],
[
36.79,
37.52,
"And 2.8."
],
[
37.65,
38.91,
"We handed in 3.11."
],
[
39.04,
41.78,
"After the deadline, our experiment even went past the last wish."
]
],
"key": "472e6c331b2e"
},
{
"id": "end",
"title": "What we learned",
"dur": 9.953,
"cues": {
"a": 0.0,
"b": 3.98,
"c": 6.005,
"bye": 7.986
},
"caps": [
[
0.0,
1.06,
"So, what do we take home?"
],
[
1.19,
3.85,
"If you can prove that a number didn't change, don't compute it again."
],
[
3.98,
5.88,
"If every test passes, you can still be wrong."
],
[
6.01,
7.86,
"And if the AI tells you it's done, ask again."
],
[
7.99,
8.77,
"Thanks for listening."
]
],
"key": "e6ebbfa5f4ca"
}
];
