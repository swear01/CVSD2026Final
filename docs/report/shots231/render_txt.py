# O3 12/18: render ICV DRC/LVS excerpts (v23.1 tar GDS, O1 FINAL_v231/ev/phy) to PNG for the report.
import sys
from PIL import Image, ImageDraw, ImageFont
def render(lines, out, title):
    f = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf", 22)
    fb = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf", 24)
    lh = 30; w = 40 + max(len(l) for l in lines + [title]) * 14; h = 90 + lh * len(lines)
    im = Image.new("RGB", (w, h), "white"); d = ImageDraw.Draw(im)
    d.text((20, 20), title, font=fb, fill="black"); d.line((20, 60, w - 20, 60), fill="gray")
    for i, l in enumerate(lines): d.text((20, 75 + i * lh), l, font=f, fill="black")
    im.save(out)
E = sys.argv[1]
def rd(p): return open(f"{E}/{p}").read().splitlines()
r = rd("drc/drc_results.txt"); i = next(k for k, l in enumerate(r) if l.startswith("Results Summary"))
drc = [rd("drc/drc_summary.txt")[0].strip(), ""] + [l for l in r[i:i+12] if not l.startswith("- -")]
render(drc, "drc_result.png", "IC Validator DRC (ICV13S_8M.drc.rs) on team055 v23.1 SCE.gds")
e = rd("lvs/lvs_errors.txt"); j = next(k for k, l in enumerate(e) if l.startswith("> SCE != SCE"))
lvs = [l.rstrip().replace("\t", "    ") for l in e[j:j+18]] + ["", "Blackbox (expected, SRAM has no transistor view):"] + \
      [l.rstrip().replace("\t", "    ") for l in e[72:79]] + ["", *[x.strip()+"." for x in rd("classify.txt")[0].split(". 28/28")[0:1]], "28/28"+rd("classify.txt")[0].split(". 28/28")[1]]
render(lvs, "lvs_result.png", "IC Validator LVS (ICV_LVS.rs, SRAM black box) on team055 v23.1 SCE.gds vs SCE_pr.v")
