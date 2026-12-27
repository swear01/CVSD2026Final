window.TIMING = [
{
"id": "title",
"title": "Seam Carving Engine",
"dur": 23.072,
"cues": {
"names": 0.0,
"base": 9.654
},
"caps": [
[
0.0,
1.69,
"Hi everyone, we're team 055."
],
[
1.82,
4.83,
"You all spent weeks on the same seam carver, so we'll skip the rules and go"
],
[
4.83,
5.9,
"straight to how ours works."
],
[
6.03,
7.21,
"Oh, and this isn't a video."
],
[
7.34,
9.17,
"The browser carved those seams itself, just now."
],
[
9.65,
10.94,
"Let me show you the ending first."
],
[
11.07,
13.92,
"After five weeks we had version 6, and we thought it was pretty solid."
],
[
14.05,
17.1,
"Then, right before the deadline, we threw out the architecture and started over."
],
[
17.23,
20.09,
"Twenty nine hours later, our score was almost twenty percent better."
],
[
20.22,
21.89,
"This talk is about those twenty nine hours."
]
],
"key": "ce1f509357fb"
},
{
"id": "waste",
"title": "Only one cost in nine changes",
"dur": 27.941,
"cues": {
"v6": 0.0,
"diff": 8.346,
"bars": 16.567,
"goal": 21.439
},
"caps": [
[
0.0,
2.76,
"Version 6 worked the way most designs in this class probably do."
],
[
2.89,
6.17,
"You take out one seam, and then you run the DP over almost the whole image again."
],
[
6.3,
7.87,
"Thirty two seams, thirty two sweeps."
],
[
8.35,
9.86,
"At some point we asked a simple question."
],
[
9.99,
11.87,
"What actually changes after one seam is gone?"
],
[
12.0,
12.84,
"Watch the bright part."
],
[
12.97,
14.08,
"Those costs got a new number."
],
[
14.21,
16.44,
"Everything in the dark is exactly the same as before."
],
[
16.57,
17.81,
"On average, that's one in nine."
],
[
17.94,
20.96,
"The other eight times, our hardware worked hard to get the number it already had."
],
[
21.44,
22.7,
"So we turned the question around."
],
[
22.83,
25.39,
"Can we prove that an old cost is still right, without computing it?"
],
[
25.52,
26.76,
"We needed three ideas for that."
]
],
"key": "8ca89891aa94"
},
{
"id": "meet",
"title": "Idea 1: two DPs meet in the middle",
"dur": 37.675,
"cues": {
"cone": 0.0,
"two": 8.253,
"sum": 16.557,
"pipe": 22.306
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
8.25,
9.37,
"So we cut the height in half."
],
[
9.5,
11.58,
"One DP, we call it F, runs down from the top."
],
[
11.71,
13.4,
"A second one, G, comes up from the bottom."
],
[
13.53,
16.43,
"They stop in the middle, and a change has only half the distance to spread."
],
[
16.56,
17.96,
"These are the real costs, by the way."
],
[
18.09,
20.29,
"Where the blue and the orange side meet, we add them up,"
],
[
20.29,
21.83,
"and the lowest point gives us the seam."
],
[
22.31,
24.64,
"And the best part is, the second DP is almost free."
],
[
24.77,
27.0,
"Once a row starts, the next row has to wait six cycles."
],
[
27.13,
29.54,
"Version 6 was busy reading the whole row in that time."
],
[
29.67,
32.38,
"But now our rows are short, so there's a gap, and we do nothing in it."
],
[
32.51,
33.59,
"You can see where this is going."
],
[
33.72,
34.79,
"The other half fits right in."
],
[
34.92,
36.49,
"Same 24 lanes, twice the work."
]
],
"key": "56edcb4d9961"
},
{
"id": "tie",
"title": "The hard part: seven bits solve every tie",
"dur": 38.216,
"cues": {
"tie": 0.0,
"geom": 12.349,
"key": 20.809,
"cmp": 26.406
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
9.21,
"And you can't just hope for the best."
],
[
9.34,
11.87,
"In the public images, almost every seam has a tie somewhere."
],
[
12.35,
13.33,
"What saved us is this."
],
[
13.46,
15.09,
"These are the real best paths of one image."
],
[
15.22,
16.77,
"Think of small rivers running down a hill."
],
[
16.9,
17.75,
"They never cross."
],
[
17.88,
20.33,
"And once two of them join, they stay together all the way down."
],
[
20.81,
23.08,
"So for two neighbours, we only need to remember two things."
],
[
23.21,
25.32,
"In which row do they join, and which side wins there."
],
[
25.45,
26.28,
"That's seven bits."
],
[
26.41,
27.29,
"And now the nice part."
],
[
27.42,
29.02,
"Take any two columns, even far apart."
],
[
29.15,
32.04,
"Look at all the neighbours between them, and find the pair that joins last."
],
[
32.17,
35.22,
"That's exactly where our two rivers meet, and its winner is the golden winner."
],
[
35.35,
37.04,
"And we never had to follow a path to find out."
]
],
"key": "7acab22941f8"
},
{
"id": "window",
"title": "Idea 2: compute a window, check the border",
"dur": 52.695,
"cues": {
"slab": 0.0,
"win": 5.155,
"full": 7.417,
"why": 13.56,
"check": 17.961,
"fail": 29.919,
"pred": 34.04,
"wrong": 44.404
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
6.94,
"one for each lane, and we only compute the slabs around the last seam."
],
[
7.42,
8.72,
"But is the rest really still correct?"
],
[
8.85,
10.47,
"We could keep all the old costs and compare."
],
[
10.6,
12.35,
"That would take more than 40 extra SRAMs."
],
[
12.48,
13.08,
"No way."
],
[
13.56,
16.04,
"So think of the window as a room with one door on each side."
],
[
16.17,
17.83,
"Nothing gets out unless it goes through a door."
],
[
17.96,
19.57,
"That means we only have to watch the doors."
],
[
19.7,
22.38,
"We keep the old border in SRAM, the cost, the direction,"
],
[
22.38,
24.76,
"and for G also the tie key, and we compare it row by row."
],
[
24.89,
27.33,
"If nothing changed at the border, nothing changed outside."
],
[
27.46,
29.44,
"That's true for any image, so it's a real proof."
],
[
29.92,
31.05,
"And if one row is different?"
],
[
31.18,
33.91,
"Then something got out, and we run that half again with a bigger window."
],
[
34.04,
35.84,
"That's expensive, so we try to see it coming."
],
[
35.97,
36.84,
"Remember the rivers?"
],
[
36.97,
39.6,
"If all the paths from the seam to the border have already joined,"
],
[
39.6,
40.39,
"that's like a fuse."
],
[
40.52,
42.15,
"The change will probably run right along it."
],
[
42.28,
44.27,
"So we open the window wider before we even start."
],
[
44.4,
45.45,
"Sometimes we guess wrong."
],
[
45.58,
46.25,
"That's fine."
],
[
46.38,
48.89,
"It costs a bit of time, but the check still protects the answer."
],
[
49.02,
51.51,
"In both scored images together, it only failed four times."
]
],
"key": "3f7fa71816a4"
},
{
"id": "hole",
"title": "Idea 3: close the hole near the seam",
"dur": 32.517,
"cues": {
"usual": 0.0,
"ours": 8.319,
"read": 13.746,
"mirror": 20.741
},
"caps": [
[
0.0,
1.32,
"The third idea is about the hole."
],
[
1.45,
2.35,
"You know how it goes."
],
[
2.48,
5.14,
"You delete one pixel, and everything on the right has to move over."
],
[
5.27,
6.29,
"Look at all that orange."
],
[
6.42,
7.84,
"Somebody has to write all of that back."
],
[
8.32,
9.05,
"We don't do that."
],
[
9.18,
11.97,
"We pick one slab close to the seam and let it get one pixel shorter."
],
[
12.1,
13.62,
"Now only this little strip has to move."
],
[
13.75,
15.82,
"And it moves while the DP is reading it anyway,"
],
[
15.82,
17.96,
"so most of the time, we don't need an extra pass."
],
[
18.09,
20.26,
"If a pixel didn't change, we don't write it back at all."
],
[
20.74,
22.02,
"This gave us a new problem, though."
],
[
22.15,
25.36,
"The top and the bottom half often want to write into the same SRAM at the"
],
[
25.36,
26.76,
"same time, and only one of them can."
],
[
26.89,
28.93,
"So we store the bottom half flipped, like in a mirror."
],
[
29.06,
31.34,
"Now they usually want different SRAMs, and both can write."
]
],
"key": "1cefbd2fb762"
},
{
"id": "mem",
"title": "32 small SRAMs, and almost no space left",
"dur": 18.468,
"cues": {
"img": 0.0,
"ptr": 7.869,
"bor": 13.191
},
"caps": [
[
0.0,
1.96,
"All of this fits into 32 small SRAMs."
],
[
2.09,
4.66,
"Most of them hold the image, and every single word is used."
],
[
4.79,
7.39,
"One read gives us a whole slab, one pixel for every lane."
],
[
7.87,
9.13,
"Five of them hold the directions."
],
[
9.26,
12.27,
"We shift the order a little from row to row, so the backtrace can jump five"
],
[
12.27,
13.06,
"rows with one read."
],
[
13.19,
14.56,
"And the last three hold the borders."
],
[
14.69,
15.55,
"Those are full, too."
],
[
15.68,
17.29,
"I mean really full, down to the last bit."
]
],
"key": "4da7a61e2e5c"
},
{
"id": "gain",
"title": "The redesign gave 6%, nine small steps gave 14%",
"dur": 35.916,
"cues": {
"abl": 0.0,
"chip": 5.069,
"small": 15.333,
"final": 28.309
},
"caps": [
[
0.0,
0.81,
"So was it worth it?"
],
[
0.94,
3.54,
"In our model, each idea took a big piece out of the cycles."
],
[
3.67,
4.59,
"We were pretty happy."
],
[
5.07,
6.08,
"Then we built the real chip."
],
[
6.21,
7.87,
"And honestly, it was kind of a letdown."
],
[
8.0,
10.51,
"A third of the cycles were gone, so the box gets a lot lower."
],
[
10.64,
12.8,
"But the chip also got bigger, and the clock got slower."
],
[
12.93,
14.85,
"After all that work, we were six percent better."
],
[
15.33,
17.73,
"The rest came from nine small steps in the next 17 hours."
],
[
17.86,
19.07,
"The biggest one is almost funny."
],
[
19.2,
21.7,
"We put two inverters in front of every SRAM clock pin,"
],
[
21.7,
23.34,
"and that alone gave us almost five percent."
],
[
23.47,
26.2,
"Then we started the first DP while the image was still coming in,"
],
[
26.2,
28.18,
"and we stopped writing pixels that didn't change."
],
[
28.31,
29.35,
"None of them looks exciting."
],
[
29.48,
32.25,
"But together they gave us more than twice as much as the big redesign."
],
[
32.38,
34.74,
"Of course, without the redesign, there was nothing to polish."
]
],
"key": "caa069307589"
},
{
"id": "choose",
"title": "We didn't tune for the public images",
"dur": 36.928,
"cues": {
"fair": 0.0,
"ex": 10.239,
"photo": 17.436,
"dead": 22.493,
"left": 30.036
},
"caps": [
[
0.0,
2.03,
"With so little time, how do you decide what to keep?"
],
[
2.16,
2.96,
"We had one rule."
],
[
3.09,
4.58,
"Don't tune for the two public images."
],
[
4.71,
5.83,
"You know how tempting that is."
],
[
5.96,
8.25,
"So we picked our window settings on 75 photos,"
],
[
8.25,
9.76,
"and checked them on 74 others."
],
[
10.24,
11.32,
"Here's where that rule hurt."
],
[
11.45,
14.42,
"One setting was faster on the public images, and those count for the score."
],
[
14.55,
16.23,
"But it was slower on both groups of photos."
],
[
16.36,
17.31,
"So we threw it away."
],
[
17.44,
18.27,
"And it paid off."
],
[
18.4,
20.05,
"The gain isn't only there for two pictures."
],
[
20.18,
22.01,
"On all the photos together, it's just as big."
],
[
22.49,
23.81,
"A lot of other ideas died, too."
],
[
23.94,
25.45,
"Two seams at once made the chip too big."
],
[
25.58,
27.11,
"Shorter gaps between rows broke the clock."
],
[
27.24,
29.56,
"And with fewer SRAMs, the score got worse in our model."
],
[
30.04,
31.53,
"Could a smarter window still save a lot?"
],
[
31.66,
32.34,
"We checked."
],
[
32.47,
34.81,
"Even if we always guessed right, we'd save less than two percent."
],
[
34.94,
35.75,
"So we stopped there."
]
],
"key": "97a0fd06b278"
},
{
"id": "verify",
"title": "Every image passed, and it was still wrong",
"dur": 36.335,
"cues": {
"nums": 0.0,
"elev": 10.419,
"eq": 17.361,
"never": 31.03
},
"caps": [
[
0.0,
2.51,
"When you skip most of the work, there's one question you keep asking."
],
[
2.64,
3.73,
"Is it really still correct?"
],
[
3.86,
6.34,
"So we compared the chip with a separate reference program,"
],
[
6.34,
8.97,
"on real images, and on thousands of nasty ones full of ties."
],
[
9.1,
9.94,
"Everything passed."
],
[
10.42,
11.95,
"But we also learned that this isn't enough."
],
[
12.08,
14.98,
"At one point, we cut the costs down to 11 bits to save some area."
],
[
15.11,
16.02,
"Every image passed."
],
[
16.15,
16.88,
"It looked great."
],
[
17.36,
20.15,
"Then a tiny model tried every possible case, and it found a bug."
],
[
20.28,
22.6,
"Think of a bathroom scale that stops at a hundred kilos."
],
[
22.73,
24.65,
"Two heavy people step on it, one after the other,"
],
[
24.65,
25.79,
"and it shows the same number."
],
[
25.92,
27.35,
"That's what happened to our border check."
],
[
27.48,
29.61,
"It saw two equal numbers and said, nothing changed."
],
[
29.74,
30.55,
"But something did."
],
[
31.03,
32.45,
"Luckily, that version never went out."
],
[
32.58,
35.15,
"Now, when a cost hits the limit, we always treat it as changed."
]
],
"key": "192e39170b6d"
},
{
"id": "grind",
"title": "The last 0.02 nanoseconds",
"dur": 23.412,
"cues": {
"curve": 0.0,
"stop": 11.557,
"push": 14.676,
"zero": 16.348,
"floor": 18.836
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
14.2,
"Then it got stuck at 42, and it told us, that's it for today."
],
[
14.68,
16.22,
"We came back later and said, keep going."
],
[
16.35,
18.71,
"And less than an hour and a half after that, they were all gone."
],
[
18.84,
20.78,
"Now we're almost at the limit of the SRAM itself."
],
[
20.91,
22.23,
"There's really nothing left to take."
]
],
"key": "0bd34b9516bf"
},
{
"id": "models",
"title": "Teamwork: which AI did what?",
"dur": 59.23,
"cues": {
"team": 0.0,
"o55": 7.601,
"opus": 14.587,
"astra": 26.352,
"lead": 39.546,
"gdp": 52.42
},
"caps": [
[
0.0,
0.88,
"So, who did all this?"
],
[
1.01,
2.08,
"That's our teamwork slide."
],
[
2.21,
3.55,
"AI did all of the design work."
],
[
3.68,
5.69,
"And yes, we mean that sentence, at least for the new chip."
],
[
5.82,
7.12,
"But the models were very different."
],
[
7.6,
11.12,
"Back in November, Opus 5.5 already tried to run the DP from the bottom."
],
[
11.25,
14.11,
"It ran into the ties, not a single path was right, and it gave up."
],
[
14.59,
18.81,
"Then, on December 22, we heard that another team was going for 55 thousand cycles."
],
[
18.94,
21.0,
"Opus 5.6 was one day old at that point."
],
[
21.13,
23.62,
"We asked it, and 11 minutes later we had this architecture,"
],
[
23.62,
25.87,
"with a model that was right on every image we tried."
],
[
26.35,
29.15,
"GPT 6.3 Astra worked on the same question by itself,"
],
[
29.15,
30.65,
"and it found the same idea."
],
[
30.78,
33.14,
"It even noticed some memory conflicts that Opus had missed."
],
[
33.27,
36.26,
"But to be fair, we had asked it to stay close to 29 SRAMs."
],
[
36.39,
39.07,
"So a lot of data went into registers, and the chip looked too big."
],
[
39.55,
40.99,
"Then Opus 5.6 took over."
],
[
41.12,
44.07,
"It went for 32 SRAMs, it wrote the main part of the RTL,"
],
[
44.07,
45.58,
"and the next morning we had a chip."
],
[
45.71,
48.0,
"Astra wrote some of the other parts, and it caught a real bug."
],
[
48.13,
49.45,
"So both of them had the idea."
],
[
49.58,
52.29,
"Opus 5.6 is the one that turned it into a finished chip."
],
[
52.42,
53.81,
"That wasn't a fair test, of course."
],
[
53.94,
55.73,
"But there's a public benchmark for chip design,"
],
[
55.73,
56.84,
"and it shows the same order."
],
[
56.97,
58.05,
"And the gap is not small."
]
],
"key": "062ac8ab4083"
},
{
"id": "ai",
"title": "We said no twice",
"dur": 25.661,
"cues": {
"hours": 0.0,
"human": 6.772,
"try": 12.754,
"again": 20.288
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
6.29,
"Look at the last day."
],
[
6.77,
7.73,
"So what was left for us?"
],
[
7.86,
8.77,
"Mostly two things."
],
[
8.9,
9.75,
"We set the goals."
],
[
9.88,
12.27,
"And twice, when the AI wanted to stop, we didn't let it."
],
[
12.75,
14.07,
"The first time was right at the start."
],
[
14.2,
17.93,
"Opus 5.6 had just found the new architecture, and then it told us not to build it."
],
[
18.06,
18.97,
"There wasn't enough time."
],
[
19.1,
20.16,
"We said, try it anyway."
],
[
20.29,
22.24,
"The second time was at those last 42 paths."
],
[
22.37,
23.23,
"We said, keep going."
],
[
23.36,
24.48,
"And both times, it worked."
]
],
"key": "2234c7ca0010"
},
{
"id": "end",
"title": "What we learned",
"dur": 11.67,
"cues": {
"a": 0.0,
"b": 3.981,
"c": 6.006,
"d": 8.335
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
8.34,
9.12,
"Thanks for listening."
],
[
9.25,
10.49,
"We're happy to take your questions."
]
],
"key": "04f373f356b7"
}
];
