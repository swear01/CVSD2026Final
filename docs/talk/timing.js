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
"dur": 38.09,
"cues": {
"tie": 0.0,
"geom": 12.325,
"key": 20.758,
"cmp": 26.022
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
11.84,
"In the public images, almost every seam has a tie somewhere."
],
[
12.32,
13.31,
"What saved us is this."
],
[
13.44,
15.06,
"These are the real best paths of one image."
],
[
15.19,
16.75,
"Think of small rivers running down a hill."
],
[
16.88,
17.73,
"They never cross."
],
[
17.86,
20.28,
"And once two of them join, they stay together all the way down."
],
[
20.76,
23.02,
"So for two neighbours, we only need to remember two things."
],
[
23.15,
24.96,
"Which row they join in, and which side wins."
],
[
25.09,
25.89,
"That's seven bits."
],
[
26.02,
26.9,
"And now the nice part."
],
[
27.03,
28.89,
"It works for any two columns, even far apart."
],
[
29.02,
31.91,
"Look at all the neighbours between them, and find the pair that joins last."
],
[
32.04,
35.09,
"That's exactly where our two rivers meet, and its winner is the golden winner."
],
[
35.22,
36.91,
"And we never had to follow a path to find out."
]
],
"key": "7fd7b7eaa679"
},
{
"id": "window",
"title": "Idea 2: compute a window, check the border",
"dur": 57.584,
"cues": {
"slab": 0.0,
"win": 5.151,
"full": 7.413,
"why": 13.562,
"check": 17.963,
"fail": 29.877,
"pred": 36.209,
"wrong": 46.573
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
6.93,
"one for each lane, and we only compute the slabs around the last seam."
],
[
7.41,
8.72,
"But is the rest really still correct?"
],
[
8.85,
10.46,
"We could keep all the old costs and compare."
],
[
10.59,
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
22.01,
"We keep the old border in SRAM, with the costs,"
],
[
22.01,
24.71,
"the directions, and the tie keys for G, and we check it row by row."
],
[
24.84,
27.29,
"If nothing changed at the border, nothing changed outside."
],
[
27.42,
29.4,
"That's true for any image, so it's a real proof."
],
[
29.88,
31.0,
"And if one row is different?"
],
[
31.13,
32.91,
"Here's a real case, after seam 29."
],
[
33.04,
36.08,
"Something got out on the right, so we run that half again with a bigger window."
],
[
36.21,
38.01,
"That's expensive, so we try to see it coming."
],
[
38.14,
39.01,
"Remember the rivers?"
],
[
39.14,
41.77,
"If all the paths from the seam to the border have already joined,"
],
[
41.77,
42.56,
"that's like a fuse."
],
[
42.69,
44.32,
"The change will probably run right along it."
],
[
44.45,
46.44,
"So we open the window wider before we even start."
],
[
46.57,
47.62,
"Sometimes we guess wrong."
],
[
47.75,
48.42,
"That's fine."
],
[
48.55,
51.06,
"It costs a bit of time, but the check still protects the answer."
],
[
51.19,
53.75,
"Here are the real windows of the two public images that get scored."
],
[
53.88,
56.4,
"Out of 62 updates, only two had to run a half again."
]
],
"key": "d0b5509dcc1f"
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
"dur": 48.337,
"cues": {
"race": 0.0,
"left": 6.54,
"win": 11.642,
"chip": 16.054,
"small": 27.752,
"final": 40.73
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
14.48,
"It reads less than half as much, and it's done while the old one still has"
],
[
14.48,
15.57,
"a third of its seams to go."
],
[
16.05,
17.39,
"But the score is area times time."
],
[
17.52,
20.31,
"When we built the first real chip, honestly, it was kind of a letdown."
],
[
20.44,
22.94,
"A third of the cycles were gone, so the box gets a lot lower."
],
[
23.07,
25.23,
"But the chip also got bigger, and the clock got slower."
],
[
25.36,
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
31.49,
"The biggest one is almost funny."
],
[
31.62,
34.12,
"We put two inverters in front of every SRAM clock pin,"
],
[
34.12,
35.76,
"and that alone gave us almost five percent."
],
[
35.89,
38.62,
"Then we started the first DP while the image was still coming in,"
],
[
38.62,
40.6,
"and we stopped writing pixels that didn't change."
],
[
40.73,
41.77,
"None of them looks exciting."
],
[
41.9,
44.67,
"But together they gave us more than twice as much as the big redesign."
],
[
44.8,
47.16,
"Of course, without the redesign, there was nothing to polish."
]
],
"key": "8e22123c6df6"
},
{
"id": "choose",
"title": "We didn't tune for the public images",
"dur": 39.066,
"cues": {
"fair": 0.0,
"ex": 10.854,
"photo": 17.551,
"avg": 21.738,
"dead": 24.629,
"left": 32.185
},
"caps": [
[
0.0,
2.03,
"With so little time, how do you decide what to keep?"
],
[
2.16,
5.19,
"We had one rule: never tune for the two public images that get scored."
],
[
5.32,
6.45,
"You know how tempting that is."
],
[
6.58,
8.86,
"So we picked our window settings on 75 photos,"
],
[
8.86,
10.37,
"and checked them on 74 others."
],
[
10.85,
11.93,
"Here's where that rule hurt."
],
[
12.06,
14.53,
"One setting was faster on those two, and they count for the score."
],
[
14.66,
16.35,
"But it was slower on both groups of photos."
],
[
16.48,
17.42,
"So we threw it away."
],
[
17.55,
18.38,
"And it paid off."
],
[
18.51,
20.16,
"The gain isn't only there for two pictures."
],
[
20.29,
21.61,
"Every single photo got faster."
],
[
21.74,
24.15,
"On average, they need 37 percent fewer cycles."
],
[
24.63,
25.95,
"A lot of other ideas died, too."
],
[
26.08,
27.59,
"Two seams at once made the chip too big."
],
[
27.72,
29.26,
"Shorter gaps between rows broke the clock."
],
[
29.39,
31.7,
"And with fewer SRAMs, the score got worse in our model."
],
[
32.18,
33.68,
"Could a smarter window still save a lot?"
],
[
33.81,
34.48,
"We checked."
],
[
34.61,
36.95,
"Even if we always guessed right, we'd save less than two percent."
],
[
37.08,
37.89,
"So we stopped there."
]
],
"key": "df3328c88176"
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
"dur": 44.395,
"cues": {
"why": 0.0,
"two": 11.548,
"count": 17.455,
"high": 19.828,
"low": 21.658,
"both": 24.278,
"safe": 27.083,
"gain": 33.185,
"ring": 37.426
},
"caps": [
[
0.0,
0.75,
"Or so we thought."
],
[
0.88,
2.38,
"After the deadline, we just kept going."
],
[
2.51,
4.15,
"So this part is not in our submission."
],
[
4.28,
6.39,
"The chip we handed in has one clock for everything."
],
[
6.52,
8.92,
"Moving the image in and out takes more than a third of the time,"
],
[
8.92,
11.07,
"and all of it runs at the speed of the SRAMs."
],
[
11.55,
12.53,
"So we tried two clocks."
],
[
12.66,
14.67,
"The outside ticks every 1.1 nanoseconds."
],
[
14.8,
17.33,
"That's too fast for the SRAMs, so the core needs a slower one."
],
[
17.46,
19.7,
"A small counter goes one, two, three, again and again."
],
[
19.83,
21.53,
"On one, we let the high half of the tick through."
],
[
21.66,
23.0,
"On two, we let the low half through."
],
[
23.13,
24.15,
"And on three, nothing."
],
[
24.28,
26.95,
"Put them together, and you get two even steps for every three ticks."
],
[
27.08,
30.3,
"Each step is 1.65 nanoseconds, and that's enough for the SRAMs."
],
[
30.43,
32.71,
"That clock is just a counter, two gates, and an OR."
],
[
33.19,
34.28,
"Now the pins run fast."
],
[
34.41,
36.95,
"And with the next tricks, the core is almost as fast as before."
],
[
37.43,
40.18,
"We also moved the SRAMs into a ring, with the logic in the middle."
],
[
40.31,
43.21,
"It's the same circuit, but more than two thirds of the slow paths were gone."
]
],
"key": "573139846e9e"
},
{
"id": "tricks",
"title": "After the deadline: three more tricks",
"dur": 32.867,
"cues": {
"back": 0.0,
"five": 6.15,
"bits": 8.496,
"eleven": 12.476,
"slow": 13.629,
"same": 17.971,
"early": 20.436,
"guess": 24.636,
"hit": 27.865
},
"caps": [
[
0.0,
1.52,
"Then we went back to some failed ideas."
],
[
1.65,
4.08,
"Remember the shorter gaps between rows, that broke our clock?"
],
[
4.21,
6.02,
"The core clock is a bit slower now, so they fit."
],
[
6.15,
8.02,
"A new row starts every five cycles, not six."
],
[
8.5,
9.8,
"The 11-bit costs are back, too."
],
[
9.93,
12.35,
"Some costs need 14 bits, but most of them are small."
],
[
12.48,
13.5,
"So we only keep 11."
],
[
13.63,
17.84,
"And if the best path doesn't fit, we run that pass again in a slow mode, with all 14 bits."
],
[
17.97,
19.96,
"Same answer, and about six percent less logic."
],
[
20.44,
21.38,
"And this one is new."
],
[
21.51,
24.51,
"When we pick the best path, we also remember a runner-up that never touches it."
],
[
24.64,
26.63,
"Then the next pass starts, and while it's still running,"
],
[
26.63,
27.74,
"we already trace the runner-up."
],
[
27.87,
29.94,
"If it wins, its path is ready, and we skip the wait."
],
[
30.07,
31.69,
"If not, we trace the right one, like before."
]
],
"key": "ae57c80ce032"
},
{
"id": "more",
"title": "After the deadline: the score",
"dur": 31.715,
"cues": {
"score": 0.0,
"open": 3.814,
"bug": 5.76,
"gap": 10.248,
"fix": 14.066,
"ok": 16.18,
"total": 19.483,
"allowed": 22.978,
"rules": 24.252,
"best": 28.422
},
"caps": [
[
0.0,
3.68,
"In five more versions, our score went from 3.11 down to 2.74."
],
[
3.81,
5.28,
"All six public images were correct."
],
[
5.76,
6.65,
"But it happened again."
],
[
6.78,
10.12,
"We built 301 special images, and one of them broke the last four versions."
],
[
10.25,
11.72,
"It was the shorter gap between rows."
],
[
11.85,
13.94,
"The next row came too early, and a queue ran over."
],
[
14.07,
15.7,
"So now, in that one case, the row waits."
],
[
16.18,
19.35,
"Now every one of the 301 is right, and so are four thousand more."
],
[
19.48,
22.85,
"On paper, that's 2.79, ten percent better than what we handed in."
],
[
22.98,
24.12,
"This kind of clock is allowed."
],
[
24.25,
26.18,
"But all six versions break three course rules,"
],
[
26.18,
28.29,
"one of them because the outside clock is so fast."
],
[
28.42,
30.53,
"So what we handed in is still our best valid chip."
]
],
"key": "2a1838f8616b"
},
{
"id": "models",
"title": "Teamwork: which AI did what?",
"dur": 59.398,
"cues": {
"team": 0.0,
"o55": 7.74,
"opus": 14.726,
"astra": 26.493,
"lead": 39.688,
"gdp": 52.587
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
3.56,
"AI did all of the design work."
],
[
3.69,
5.83,
"And yes, we mean that literally, at least for the new chip."
],
[
5.96,
7.26,
"But the models were very different."
],
[
7.74,
11.26,
"Back in November, Opus 5.5 already tried to run the DP from the bottom."
],
[
11.39,
14.25,
"It ran into the ties, not a single path was right, and it gave up."
],
[
14.73,
18.95,
"Then, on December 22, we heard that another team was going for 55 thousand cycles."
],
[
19.08,
21.14,
"Opus 5.6 was one day old at that point."
],
[
21.27,
23.76,
"We asked it, and 11 minutes later we had this architecture,"
],
[
23.76,
26.01,
"with a model that was right on every image we tried."
],
[
26.49,
29.29,
"GPT 6.3 Astra worked on the same question by itself,"
],
[
29.29,
30.79,
"and it found the same idea."
],
[
30.92,
33.28,
"It even noticed some memory conflicts that Opus had missed."
],
[
33.41,
36.4,
"But to be fair, we had asked it to stay close to 29 SRAMs."
],
[
36.53,
39.21,
"So a lot of data went into registers, and the chip looked too big."
],
[
39.69,
41.14,
"Then Opus 5.6 took over."
],
[
41.27,
44.22,
"It went for 32 SRAMs, it wrote the main part of the RTL,"
],
[
44.22,
45.73,
"and the next morning we had a chip."
],
[
45.86,
48.17,
"Astra wrote some of the other parts, and it caught a real bug."
],
[
48.3,
49.62,
"So both of them had the idea."
],
[
49.75,
52.46,
"Opus 5.6 is the one that turned it into a finished chip."
],
[
52.59,
53.98,
"That wasn't a fair test, of course."
],
[
54.11,
55.89,
"But there's a public benchmark for chip design,"
],
[
55.89,
57.01,
"and it shows the same order."
],
[
57.14,
58.22,
"And the gap is not small."
]
],
"key": "30d2597a7cf9"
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
