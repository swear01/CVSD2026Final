#!/usr/bin/env python3 -I
"""summary.tsv (layer, tag, ADV_RESULT line, TCHK line) -> markdown rows. usage: mk_table.py res/summary.tsv cases/"""
import sys, re, pathlib
rows = {}
for l in open(sys.argv[1]):
    p = l.rstrip("\n").split("\t")
    if len(p) < 4: continue
    layer, tag, res, tc = p[:4]
    m = re.search(r"(PASS|FAIL|TIMEOUT).*?(?:cycles[>=]*=?(\d+))?", res)
    st = re.search(r"ADV_RESULT \S+ (\w+)", res); cy = re.search(r"cycles>?=(\d+)", res); er = re.search(r"err=(\d+)", res)
    t = re.search(r"TCHK_TOTAL (\d+) TCHK_AFTER_RESET (\d+)", tc)
    rows[(layer, tag)] = (st.group(1) if st else "NORUN", cy.group(1) if cy else "-", er.group(1) if er else "-",
                          t.group(1) if t else "-", t.group(2) if t else "-")
cases = pathlib.Path(sys.argv[2])
def seam(tag):
    base = re.sub(r"_(st\d+|pf\d|pf1st35|pw\d|idly0|pw3|m\d+|min|max)$", "", tag)
    f = cases / base / "meta"
    return re.search(r"seam=(\d+)", f.read_text()).group(1) if f.exists() else "?"
print("| layer | case | seams | result | cycles | out err | tchk total | tchk after reset |\n|---|---|---|---|---|---|---|---|")
for (layer, tag), v in sorted(rows.items(), key=lambda kv: (kv[0][1], kv[0][0])):
    print(f"| {layer} | {tag} | {seam(tag)} | {v[0]} | {v[1]} | {v[2]} | {v[3]} | {v[4]} |")
