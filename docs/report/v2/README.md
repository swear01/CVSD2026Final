# team055 report v2 (v23.2, TA A105 reset fix)

Source of the submitted v1 report: git branch `report-draft`, commit `c32e9375` (2026-12-18 14:33), files `reports/team055_report.tex` and `reports/fig/*.png`. That commit's PDF is the submitted file (sha256 `06966fcf…`, 5 pages).

- `team055_report_v1.tex`: byte-identical copy of the original. `./build.sh v1` rebuilds it on host2 (TeX Live 2025, pdfTeX 1.40.28, the same version as the original). The result is text-identical and pixel-identical on all 5 pages to the submitted PDF. Only the sha differs, because of the PDF /ID and timestamps.
- `team055_report.tex`: the v2 version, made with the smallest possible edits (`diff team055_report_v1.tex team055_report.tex`). Every number that the route (B) seal can change is a red `\TBD{..}` placeholder. No value other than a v23.1 value is hard-coded.
- `fig/`: the original figures (v23.1). Replace them with (B) screenshots, or keep them if the die and floorplan are unchanged and the captions say so.
- Build: `./build.sh v2` writes `out/team055_report_v2.pdf` (5 pages with placeholders, 0 overfull boxes). The `out/` directory is git-ignored.

## v2 text edits
1. Abstract: `v23.1` → `v23.2`. Added one sentence: v23.2 changes only the `o_in_ready` reset behaviour (TA A105), and every output after reset is cycle-identical.
2. §2.2 bullet, renamed "X-State Elimination, Reset, ICGs, & Synthesis". Added that `o_in_ready` is registered with `i_rst` through one OAI21, is 0 from the first `i_clk` rising edge with `i_rst` high, and rises one cycle after release.
3. §2.2 ICG correction. v1 said "yielding 74 TLATNCAX12 ICGs", which was wrong. The DC netlist has 299 `TLATNCAX12` (v23.1 and every v23.2 DC candidate). The 74 was the post-CCOpt count (X2–X8). The new text reads "299 in the synthesized netlist, merged by CCOpt into [n] ICGs".
4. §2.2 and Table 2: DC `timing_max`/`timing_min` are placeholders. Candidate u31 has +0.03/+0.07, but it is not written in until (B) seals on it.
5. ECO summary, rows, period, die area/W×H, std LEF area, density, leaf count, post-route WNS, LEC points, adversarial test count, cycles, sim times, A×T and the margin-probe sentence are all placeholders.
6. Table 3: the v23.1 row becomes "First Submission", and a new "A105 Reset Fix (v23.2)" row is added. §4.1 gains one sentence.
7. §4.2: one sentence on the reset monitor (RTL and gate).
8. §4.2: one sentence giving the PAT2+PAT5 time for each simulation stage (RTL 10.0, GATE 2.60, POST), required by TA announcement 559221 (12/19). v1 had only the post-layout time.

## Filling in after the (B) seal
- Replace every `\TBD{..}`; `grep -n 'TBD{' team055_report.tex` must return 0 lines except the macro definition.
- Rebuild.
- Pass the PDF to `flow/pack/pack232.sh` as `PDF=`.
