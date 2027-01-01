#!/usr/bin/env python3
"""Reference model of the seam carving engine, in plain Python.

usage: seam_carving.py in.pgm SEAMS out.pgm     (binary PGM, 8 bit, any size)
       seam_carving.py --demo in.pgm            write a 188 x 128 test image

Forward energy. Removing pixel (y, x) costs |right - left|, plus |up - left| or |up - right|
when the path comes from the upper left or the upper right. The neighbours wrap around at the
image border, the path does not. Ties: straight up, upper left, upper right. The seam ends at
the leftmost minimum of the last row.
"""
import math
import re
import sys


def find_seam(img):
    """img: list of rows. Returns the column to remove in each row."""
    w = len(img[0])
    cost, back = [0] * w, [[0] * w]
    for up, row in zip(img, img[1:]):
        new, step = [], []
        for x in range(w):
            left, right = row[x - 1], row[(x + 1) % w]
            base = abs(right - left)
            ways = [(cost[x] + base, 0, 0)]
            if x > 0:
                ways.append((cost[x - 1] + base + abs(up[x] - left), 1, -1))
            if x < w - 1:
                ways.append((cost[x + 1] + base + abs(up[x] - right), 2, 1))
            best = min(ways)
            new.append(best[0])
            step.append(best[2])
        cost = new
        back.append(step)
    x = cost.index(min(cost))
    seam = []
    for step in reversed(back):
        seam.append(x)
        x += step[x]
    return seam[::-1]


def carve(img, seams):
    img = [list(row) for row in img]
    for _ in range(seams):
        for row, x in zip(img, find_seam(img)):
            del row[x]
    return img


def read_pgm(name):
    with open(name, "rb") as f:
        data = f.read()
    head = re.match(rb"P5" + 3 * rb"(?:\s+|#[^\n]*\n)+(\d+)" + rb"\s", data)
    w, h, top = map(int, head.groups()) if head else (0, 0, 0)
    px = data[head.end():] if head else b""
    if top != 255 or w < 1 or h < 1 or len(px) != w * h:
        sys.exit(f"{name}: not a binary 8-bit PGM")
    return [list(px[y * w:(y + 1) * w]) for y in range(h)]


def write_pgm(name, img):
    with open(name, "wb") as f:
        f.write(b"P5\n%d %d\n255\n" % (len(img[0]), len(img)))
        f.write(bytes(v for row in img for v in row))


def demo(w=188, h=128):
    """A sky, a ridge and a tower, drawn from formulas."""
    img = []
    for y in range(h):
        row = []
        for x in range(w):
            ridge = 88 + 9 * math.sin(x / 17) + 4 * math.sin(x / 5)
            v = 190 - 0.5 * y + 9 * math.sin(x / 23 + y / 9) if y < ridge else 70 + 14 * math.sin(x * 1.7 + y * 2.3)
            if 120 <= x < 144 and 30 <= y < 104:
                v = 45 if (x // 6 + y // 8) % 2 else 225
            row.append(max(0, min(255, round(v))))
        img.append(row)
    return img


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--demo":
        write_pgm(sys.argv[2], demo())
    elif len(sys.argv) == 4:
        image, seams = read_pgm(sys.argv[1]), int(sys.argv[2])
        if not 0 <= seams < len(image[0]):
            sys.exit("SEAMS must be at least 0 and smaller than the width")
        write_pgm(sys.argv[3], carve(image, seams))
    else:
        sys.exit(__doc__)
