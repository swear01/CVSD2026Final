# render ICV DRC/LVS excerpts of v26.1 (t6_97) from exp/v232/e3sign/ev_v6_t6_97/phy
import sys, textwrap
from PIL import Image, ImageDraw, ImageFont
def render(lines, out, title):
    lines = [w for l in lines for w in (textwrap.wrap(l, 84, subsequent_indent="    ") if len(l) > 84 else [l])]
    title = title if len(title) <= 84 else title.replace(" on team055", "\non team055", 1).split("\n")[0]
    f = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf", 22)
    fb = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf", 24)
    lh = 30; w = 40 + max(len(l) for l in lines + [title]) * 14; h = 90 + lh * len(lines)
    im = Image.new("RGB", (w, h), "white"); d = ImageDraw.Draw(im)
    d.text((20, 20), title, font=fb, fill="black"); d.line((20, 60, w - 20, 60), fill="gray")
    for i, l in enumerate(lines): d.text((20, 75 + i * lh), l, font=f, fill="black")
    im.save(out)
E, O = sys.argv[1], sys.argv[2]
def rd(p): return open(f"{E}/{p}").read().splitlines()
r = rd("drc_results.txt"); i = next(k for k, l in enumerate(r) if l.startswith("Results Summary"))
drc = [rd("drc_summary.txt")[0].strip(), ""] + [l for l in r[i:i+12] if not l.startswith("- -")]
render(drc, f"{O}/drc_result.png", "IC Validator DRC (ICV13S_8M.drc.rs) on team055 v26.1 SCE.gds")
e = rd("lvs_errors.txt"); j = next(k for k, l in enumerate(e) if l.startswith("> SCE != SCE"))
b = next(k for k, l in enumerate(e) if l.startswith("Blackbox summary"))
c = rd("classify.txt")[0].split(". 28/28")
lvs = [l.rstrip().replace("\t", "    ") for l in e[j:j+18]] + ["", "Blackbox (expected, SRAM has no transistor view):"] + \
      [l.rstrip().replace("\t", "    ") for l in e[b:b+7]] + ["", c[0].strip() + ".", "28/28" + c[1]]
render(lvs, f"{O}/lvs_result.png", "IC Validator LVS (SRAM black box), team055 v26.1, SCE.gds vs SCE_pg.v")
