window.TIMING = [
{
"id": "title",
"title": "Seam Carving Engine",
"dur": 19.638,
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
4.26,
"You all built a seam carver too, so we'll keep the problem short."
],
[
4.39,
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
]
],
"key": "2f0d6eaf5c84"
},
{
"id": "problem",
"title": "The problem",
"dur": 19.937,
"cues": {
"img": 0.0,
"cost": 3.18,
"seam": 5.531,
"repeat": 11.314,
"score": 13.675
},
"caps": [
[
0.0,
2.28,
"The chip gets a small photo, and it has to make it narrower,"
],
[
2.28,
3.05,
"without squeezing it."
],
[
3.18,
5.4,
"It looks for edges, because a cut through an edge looks bad."
],
[
5.53,
7.42,
"Then it finds the cheapest path from top to bottom."
],
[
7.55,
8.29,
"That's a seam."
],
[
8.42,
11.18,
"One pixel in every row, and each step moves at most one column."
],
[
11.31,
13.55,
"Take it out, and start again, up to 32 times."
],
[
13.68,
14.98,
"The score is chip area times time."
],
[
15.11,
18.76,
"So the chip has to be small and fast, and every pixel has to match the golden answer."
]
],
"key": "e69d23bafb28"
},
{
"id": "waste",
"title": "Only one cost in nine changes",
"dur": 23.64,
"cues": {
"v6": 0.0,
"diff": 6.76,
"bars": 13.934,
"goal": 17.134
},
"caps": [
[
0.0,
1.17,
"Here's how version 6 worked."
],
[
1.3,
4.58,
"You take out one seam, and then you run the DP over almost the whole image again."
],
[
4.71,
6.28,
"Thirty two seams, thirty two sweeps."
],
[
6.76,
8.63,
"What actually changes after one seam is gone?"
],
[
9.36,
10.21,
"Watch the bright part."
],
[
10.34,
11.44,
"Those costs got a new number."
],
[
11.57,
13.8,
"Everything in the dark is exactly the same as before."
],
[
13.93,
15.18,
"On average, that's one in nine."
],
[
15.31,
16.65,
"We computed the other eight for nothing."
],
[
17.13,
18.39,
"So we turned the question around."
],
[
18.52,
21.09,
"Can we prove that an old cost is still right, without computing it?"
],
[
21.22,
22.46,
"We needed three ideas for that."
]
],
"key": "d0f18a5aae12"
},
{
"id": "meet",
"title": "Idea 1: two DPs meet in the middle",
"dur": 37.764,
"cues": {
"cone": 0.0,
"two": 8.759,
"sum": 17.66,
"pipe": 22.012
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
7.78,
"Give it all 128 rows, and it can reach almost everything."
],
[
8.76,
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
19.98,
"In the middle, we add both costs and the step between them,"
],
[
19.98,
21.53,
"and the cheapest one gives us the seam."
],
[
22.01,
24.35,
"And the best part is, the second DP is almost free."
],
[
24.48,
26.74,
"Once a row starts, the next row has to wait six cycles."
],
[
26.87,
29.01,
"Version 6 needed that time to read the whole row."
],
[
29.14,
32.45,
"We only read a narrow strip around the seam, and in a minute you'll see why that's safe."
],
[
32.58,
34.48,
"So there's a gap, and the other half fits right in."
],
[
35.01,
36.58,
"Same 24 lanes, twice the work."
]
],
"key": "d59ffdc8bf25"
},
{
"id": "tie",
"title": "The hard part: seven bits solve every tie",
"dur": 36.297,
"cues": {
"tie": 0.0,
"geom": 10.927,
"key": 18.958,
"cmp": 24.833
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
5.44,
"But G comes from the bottom."
],
[
5.57,
7.79,
"It hasn't seen the top yet, so how can it know who wins?"
],
[
7.92,
10.45,
"In the public images, almost every seam has a tie somewhere."
],
[
10.93,
12.55,
"These are the real best paths of one image."
],
[
12.68,
14.22,
"Think of small rivers running down a hill."
],
[
14.35,
15.2,
"They never cross."
],
[
15.33,
17.78,
"And once two of them join, they stay together all the way down."
],
[
18.96,
21.22,
"So for two neighbours, we only need to remember two things."
],
[
21.35,
23.16,
"Which row they join in, and which side wins."
],
[
23.29,
24.1,
"That's seven bits."
],
[
24.83,
26.69,
"It works for any two columns, even far apart."
],
[
26.82,
29.72,
"Look at all the neighbours between them, and find the pair that joins last."
],
[
30.25,
33.3,
"That's exactly where our two rivers meet, and its winner is the golden winner."
],
[
33.43,
35.12,
"And we never had to follow a path to find out."
]
],
"key": "d37853ddbbf9"
},
{
"id": "window",
"title": "Idea 2: compute a window, check the border",
"dur": 56.874,
"cues": {
"slab": 0.0,
"win": 5.15,
"full": 7.424,
"why": 12.836,
"check": 17.736,
"fail": 29.649,
"pred": 36.676,
"wrong": 45.872
},
"caps": [
[
0.0,
1.5,
"The second idea is about the width."
],
[
1.63,
4.06,
"We cut each row into slabs of up to 24 pixels,"
],
[
4.06,
6.94,
"one for each lane, and we only compute the slabs around the last seam."
],
[
7.42,
8.73,
"But is the rest really still correct?"
],
[
8.86,
10.47,
"We could keep all the old costs and compare."
],
[
10.6,
12.36,
"That would take more than 40 extra SRAMs."
],
[
12.84,
15.31,
"So think of the window as a room with one door on each side."
],
[
15.44,
17.11,
"Nothing gets out unless it goes through a door."
],
[
17.74,
19.34,
"That means we only have to watch the doors."
],
[
19.47,
21.78,
"We keep the old border in SRAM, with the costs,"
],
[
21.78,
24.49,
"the directions, and the tie keys for G, and we check it row by row."
],
[
24.62,
27.06,
"If nothing changed at the border, nothing changed outside."
],
[
27.19,
29.17,
"That's true for any image, so it's a real proof."
],
[
29.65,
30.77,
"And if one row is different?"
],
[
30.9,
32.68,
"Here's a real case, after seam 29."
],
[
33.31,
36.55,
"Something got out on the right, so the lower half runs again with a bigger window."
],
[
36.68,
38.48,
"That's expensive, so we try to see it coming."
],
[
38.61,
39.48,
"Remember the rivers?"
],
[
39.61,
42.15,
"If all the paths from the seam to the border have already joined,"
],
[
42.15,
43.62,
"the change will probably get that far."
],
[
43.75,
45.74,
"So we open the window wider before we even start."
],
[
45.87,
46.92,
"Sometimes we guess wrong."
],
[
47.05,
47.72,
"That's fine."
],
[
47.85,
50.36,
"It costs a bit of time, but the check still protects the answer."
],
[
50.49,
53.04,
"Here are the real windows of the two public images that get scored."
],
[
53.17,
55.69,
"Out of 62 updates, only two had to run a half again."
]
],
"key": "a10bcc662f25"
},
{
"id": "hole",
"title": "Idea 3: close the hole near the seam",
"dur": 35.164,
"cues": {
"usual": 0.0,
"ours": 7.181,
"read": 13.209,
"mirror": 20.201,
"groups": 26.318,
"spread": 30.026
},
"caps": [
[
0.0,
1.32,
"The third idea is about the hole."
],
[
1.45,
4.12,
"You delete one pixel, and everything on the right has to move over."
],
[
4.25,
5.15,
"Look at all that red."
],
[
5.28,
6.7,
"Somebody has to write all of that back."
],
[
7.18,
7.91,
"We don't do that."
],
[
8.04,
10.83,
"We pick one slab close to the seam and let it get one pixel shorter."
],
[
10.96,
12.48,
"Now only this little strip has to move."
],
[
13.21,
15.28,
"And it moves while the DP is reading it anyway,"
],
[
15.28,
17.42,
"so most of the time, we don't need an extra pass."
],
[
17.55,
19.72,
"If a pixel didn't change, we don't write it back at all."
],
[
20.2,
21.48,
"This gave us a new problem, though."
],
[
21.61,
24.8,
"The top and the bottom half often want to write into the same SRAM at the"
],
[
24.8,
26.19,
"same time, and only one of them can."
],
[
26.32,
29.9,
"So we put the SRAMs into four groups of six, and their order changes from row to row."
],
[
30.03,
32.8,
"That spreads the writes out, so the write queue fills up less often,"
],
[
32.8,
33.98,
"and the next row waits less."
]
],
"key": "d777dedc41aa"
},
{
"id": "mem",
"title": "32 small SRAMs",
"dur": 15.947,
"cues": {
"img": 0.0,
"ptr": 8.072,
"bor": 13.399
},
"caps": [
[
0.0,
3.55,
"All of this fits into 32 small SRAMs, and this is where they sit on our chip."
],
[
3.68,
4.86,
"Most of them hold the image."
],
[
4.99,
7.59,
"One read gives us a whole slab, one pixel for every lane."
],
[
8.07,
9.33,
"Five of them hold the directions."
],
[
9.46,
12.48,
"We shift the order a little from row to row, so the backtrace can jump five"
],
[
12.48,
13.27,
"rows with one read."
],
[
13.4,
14.77,
"And the last three hold the borders."
]
],
"key": "784df661fc85"
},
{
"id": "gain",
"title": "The redesign gave 6%, nine small steps gave 14%",
"dur": 46.197,
"cues": {
"race": 0.0,
"left": 6.538,
"win": 11.641,
"chip": 16.501,
"small": 27.6,
"final": 35.346,
"later": 40.661
},
"caps": [
[
0.0,
0.81,
"So was it worth it?"
],
[
0.94,
2.42,
"Here are both chips on the same photo."
],
[
2.55,
6.41,
"This is a replay of the real simulation, and every flash is a read from the image memory."
],
[
6.54,
8.71,
"Our chip, on the right, only touches the part it needs."
],
[
8.84,
11.51,
"Version 6, on the left, goes over the image again and again."
],
[
11.64,
14.67,
"Our chip reads less than half as much, and it's done while version 6 still"
],
[
14.67,
16.02,
"has a third of its seams to go."
],
[
16.5,
17.84,
"But the score is area times time."
],
[
17.97,
20.15,
"The first layout was, honestly, kind of a letdown."
],
[
20.28,
22.79,
"A third of the cycles were gone, so the box gets a lot lower."
],
[
22.92,
25.08,
"But the chip also got bigger, and the clock got slower."
],
[
25.21,
27.12,
"After all that work, we were six percent better."
],
[
27.6,
29.97,
"The rest came from nine small steps in the next 17 hours."
],
[
30.1,
33.51,
"For the biggest one, we put two inverters in front of every SRAM clock pin,"
],
[
33.51,
35.22,
"and that alone gave us almost five percent."
],
[
35.35,
37.93,
"Together they gave us more than twice as much as the big redesign."
],
[
40.66,
43.42,
"And after the deadline, we kept going, down to 2.59."
]
],
"key": "30759e54e3d5"
},
{
"id": "choose",
"title": "We didn't tune for the scored images",
"dur": 20.316,
"cues": {
"fair": 0.0,
"extra": 4.475,
"train": 6.286,
"test": 8.269,
"ex": 9.845,
"photo": 14.592,
"avg": 16.727
},
"caps": [
[
0.0,
1.19,
"How do you decide what to keep?"
],
[
1.32,
4.35,
"We had one rule: never tune for the two public images that get scored."
],
[
4.48,
6.16,
"So we collected extra photos and split them."
],
[
6.29,
8.14,
"We picked our window settings on a training set,"
],
[
8.27,
9.36,
"and checked them on a test set."
],
[
9.84,
11.86,
"One setting was faster on the two scored images,"
],
[
11.86,
13.39,
"but slower on both groups of photos."
],
[
13.52,
14.46,
"So we threw it away."
],
[
14.59,
16.6,
"We beat version 6 on every photo we tested."
],
[
16.73,
19.14,
"On average, they need 37 percent fewer cycles."
]
],
"key": "216a149a32ff"
},
{
"id": "verify",
"title": "11-bit costs need one extra rule",
"dur": 21.069,
"cues": {
"nums": 0.0,
"all": 4.541,
"elev": 6.791,
"scale": 9.246,
"eq": 14.888,
"fix": 17.561
},
"caps": [
[
0.0,
2.18,
"We wrote a second program that knows the right answer,"
],
[
2.18,
3.45,
"and compared every single pixel."
],
[
3.58,
4.41,
"Not one was wrong."
],
[
6.79,
9.12,
"To save area, we cut the costs down to 11 bits."
],
[
9.25,
11.56,
"Think of a bathroom scale that stops at a hundred kilos."
],
[
11.69,
13.61,
"Two heavy people step on it, one after the other,"
],
[
13.61,
14.76,
"and it shows the same number."
],
[
14.89,
17.43,
"So at the limit, two equal costs don't mean that nothing changed."
],
[
17.56,
19.89,
"When a cost hits the limit, we always treat it as changed."
]
],
"key": "10cece8fb8df"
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
"title": "After the deadline: a 3:2 clock",
"dur": 41.937,
"cues": {
"why": 0.0,
"two": 9.029,
"ratio": 12.82,
"sram": 16.059,
"count": 19.018,
"high": 22.359,
"low": 24.189,
"both": 27.392,
"gain": 30.752,
"ring": 34.969
},
"caps": [
[
0.0,
1.63,
"After the deadline, we changed the clock."
],
[
1.76,
3.87,
"The chip we handed in has one clock for everything."
],
[
4.0,
6.4,
"Moving the image in and out takes more than a third of the time,"
],
[
6.4,
8.55,
"and all of it runs at the speed of the SRAMs."
],
[
9.03,
11.55,
"So now the outside clock ticks three times while the core ticks twice."
],
[
11.68,
12.69,
"That's a three-to-two clock."
],
[
12.82,
15.93,
"1.04 nanoseconds outside, 1.56 inside."
],
[
16.06,
18.54,
"The SRAMs need 1.536, so it just fits."
],
[
19.02,
19.85,
"Here's how we make it."
],
[
19.98,
22.23,
"A small counter goes one, two, three, again and again."
],
[
22.36,
24.06,
"On one, we let the high half of the tick through."
],
[
24.19,
26.12,
"On two, we let the low half through, upside down."
],
[
26.25,
27.26,
"And on three, nothing."
],
[
27.39,
29.07,
"Put them together, and that's the core clock."
],
[
30.75,
31.85,
"Now the pins run fast."
],
[
31.98,
34.49,
"And with all the later steps, the core finishes sooner than before."
],
[
34.97,
37.73,
"We also moved the SRAMs into a ring, with the logic in the middle."
],
[
37.86,
40.76,
"It's the same circuit, but more than two thirds of the slow paths were gone."
]
],
"key": "45da01ba2d69"
},
{
"id": "tricks",
"title": "After the deadline: three more tricks",
"dur": 36.397,
"cues": {
"back": 0.0,
"five": 3.031,
"bits": 5.378,
"eleven": 9.443,
"slow": 10.596,
"same": 14.938,
"early": 17.402,
"guess": 20.531,
"hit": 23.761,
"miss": 25.963,
"keep": 27.712
},
"caps": [
[
0.0,
2.9,
"The core clock is a bit slower now, so the rows can start closer together."
],
[
3.03,
4.9,
"A new row starts every five cycles, not six."
],
[
5.38,
6.77,
"The 11-bit costs are also back."
],
[
6.9,
9.31,
"Some costs need 14 bits, but most of them are small."
],
[
9.44,
10.47,
"So we only keep 11."
],
[
10.6,
14.81,
"And if the best path doesn't fit, we run that pass again in a slow mode, with all 14 bits."
],
[
14.94,
16.92,
"Same answer, and about six percent less logic."
],
[
17.4,
20.4,
"When we pick the best path, we also remember a runner-up that never touches it."
],
[
20.53,
22.53,
"Then the next pass starts, and while it's still running,"
],
[
22.53,
23.63,
"we already trace the runner-up."
],
[
23.76,
25.83,
"If it wins, its path is ready, and we skip the wait."
],
[
25.96,
27.58,
"If not, we trace the right one, like before."
],
[
27.71,
29.82,
"And in the last version, a border cost can go up,"
],
[
29.82,
32.9,
"and we still keep that early path, as long as it never touches that spot."
],
[
33.03,
35.22,
"So the trick works more often, and for the last seam, too."
]
],
"key": "7e61708dfca5"
},
{
"id": "more",
"title": "The score, before and after the deadline",
"dur": 21.656,
"cues": {
"score": 0.0,
"five": 3.032,
"bigger": 6.171,
"wide": 7.624,
"room": 8.616,
"write": 11.134,
"less": 15.511,
"drop": 17.727
},
"caps": [
[
0.0,
2.9,
"The three-to-two clock, the ring, and the last two tricks made the first step."
],
[
3.03,
5.69,
"A row every five cycles, and a faster clock, made the second."
],
[
6.17,
8.49,
"Then we did something that looks wrong: we made the chip bigger."
],
[
8.62,
11.0,
"The slow paths got more room, so the clock got faster."
],
[
11.13,
12.49,
"A new write-back saves cycles, too."
],
[
12.62,
15.38,
"And a row only waits for the borders when there's really something to write."
],
[
15.51,
17.6,
"Two percent more area, nine percent less time."
],
[
17.73,
20.48,
"The score multiplies them, so it goes down to 2.59."
]
],
"key": "abf89daec55f"
},
{
"id": "models",
"title": "Teamwork: which AI did what?",
"dur": 45.165,
"cues": {
"team": 0.0,
"o55": 4.752,
"opus": 11.738,
"astra": 20.991,
"lead": 33.183,
"gdp": 41.801
},
"caps": [
[
0.0,
0.88,
"So, who did all this?"
],
[
1.01,
2.84,
"AI did all of the design work on the new chip."
],
[
2.97,
4.27,
"But the models were very different."
],
[
4.75,
8.27,
"Back in November, Opus 5.5 already tried to run the DP from the bottom."
],
[
8.4,
11.26,
"It ran into the ties, not a single path was right, and it gave up."
],
[
11.74,
14.34,
"Then, on December 22, we asked Opus 5.6."
],
[
14.47,
15.77,
"It was one day old at that point."
],
[
15.9,
20.51,
"11 minutes later, we had this architecture, with a model that was right on all 394 images."
],
[
20.99,
24.98,
"GPT 6.3 Astra got the same question, and it found the same idea by itself."
],
[
25.11,
27.46,
"It even noticed some memory conflicts that Opus had missed."
],
[
27.59,
31.49,
"We had asked it to stay close to 29 SRAMs, so a lot of data went into registers,"
],
[
31.49,
32.7,
"and the chip looked too big."
],
[
33.18,
34.64,
"Then Opus 5.6 took over."
],
[
34.77,
37.72,
"It went for 32 SRAMs, it wrote the main part of the RTL,"
],
[
37.72,
39.23,
"and the next morning we had a chip."
],
[
39.36,
41.67,
"Astra wrote some of the other parts, and it caught a real bug."
],
[
41.8,
43.99,
"A public benchmark for chip design shows the same order."
]
],
"key": "322ed0566b8b"
},
{
"id": "ai",
"title": "AI usage, and what the two of us did",
"dur": 42.803,
"cues": {
"hours": 0.0,
"tokens": 5.411,
"cost": 10.438,
"human": 13.899,
"roles": 17.486,
"no": 20.335,
"try": 22.855,
"wish": 29.293,
"ask": 33.1,
"got": 37.49
},
"caps": [
[
0.0,
2.23,
"All in all, that's about 800 hours of AI work."
],
[
2.36,
5.28,
"One main agent gave out the tasks, and other agents checked the results."
],
[
5.41,
8.9,
"The models read half a billion new tokens, and 38 billion more from the cache."
],
[
9.03,
10.31,
"They wrote 110 million."
],
[
10.44,
13.42,
"At API prices, that's about fifteen and a half thousand dollars."
],
[
13.9,
15.1,
"So what did the two of us do?"
],
[
15.23,
17.36,
"We took this problem to all the big AI models together."
],
[
17.49,
18.87,
"One of us ran the AI sessions."
],
[
19.0,
20.21,
"The other one brought the ideas."
],
[
20.34,
22.38,
"And when the AI wanted to stop, we didn't let it."
],
[
22.86,
26.59,
"Opus 5.6 had just found the new architecture, and then it told us not to build it."
],
[
26.72,
27.62,
"There wasn't enough time."
],
[
27.75,
28.81,
"We said, try it anyway."
],
[
29.29,
30.46,
"And a classmate had a great tip."
],
[
30.59,
31.74,
"Don't tell Opus how to do it."
],
[
31.87,
32.97,
"Just tell it the score you want."
],
[
33.1,
34.8,
"So on the last day, we made three wishes."
],
[
34.93,
35.85,
"3.35."
],
[
35.98,
36.5,
"3.0."
],
[
36.63,
37.36,
"And 2.8."
],
[
37.49,
38.76,
"We handed in 3.11."
],
[
38.89,
41.62,
"After the deadline, our experiment even went past the last wish."
]
],
"key": "3ce13a8e7b76"
},
{
"id": "end",
"title": "What we learned",
"dur": 7.925,
"cues": {
"a": 0.0,
"c": 3.981,
"bye": 5.962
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
5.83,
"And if the AI tells you it's done, ask again."
],
[
5.96,
6.75,
"Thanks for listening."
]
],
"key": "53fb1c2ce13a"
}
];
