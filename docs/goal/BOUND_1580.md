> Historical paths (`exp/...`, `legacy_v7/`, `~/.local/state/r1540x/...`) no longer exist in this tree; see tag `archive/pre-cleanup-1218:<old path>`. Moved docs are referenced by their new paths.

# BOUND_1580 — a14c at 1.580: clock lever and the moved bottleneck (O3, 12/17)

Scope: the a14c netlist (v22.1 line, SI on + A76). The question is whether a clock-side change can close the iqr wall at 1.580. Detail and raw numbers are in `exp/o3/a14cdraw/README.md`, `steer.tsv`, `screen.tsv` and `skew_rs_draws.tsv`.

## Crux
- **The iqr wall.** SRAM CLK→Q fall is about 1.49 ns, and HQX8 setup at the iqr capture flop is [lib value]–[lib value] ps. Together that is more than 1.580 at zero skew; this is fixed by the library. The 15 direct15 iqr captures therefore need capture skew (iqr CK − source SRAM CLK) of **≥ +15 ps** (the earlier +50 upper end is withdrawn, see the STA section), and the SRAMs need **low@1.580 ≥ 890** (pulse width) at the same time. Only 8710 has ever hit this window (+14/+18), with low 905.
- **An untouched tree misses the window.** Across 18 SI-off draws, direct15 p50 is +80..+272, with 8710 at +14 as the only exception. Across 6 SI-on + A76 draws it is +171..+209, and all six fail. The cause: after `create_ccopt_clock_tree_spec`, CCOpt gives each SRAM CLK an automatic pin insertion_delay of 0.10–0.27 ns and balances against it, so the SRAMs are clocked early relative to iqr.

## Levers measured (all on fixed 8765/8795 places)
| lever | where | direct15 | side effect | verdict |
|---|---|---|---|---|
| post-CTS forced delay +15/+25 (A1, 8710 tree) | ECO | +62/+25 | r2r −133, PAT0 fails at 1.560–1.600 | NO |
| pin insertion_delay, SRAM side 35 (sks35) | CCOpt | CTS −2 → route +51 | low 880, r2r −0.309 | NO |
| pin insertion_delay, iqr side 20 (ski20) | CCOpt | CTS +72 | SRAMs pushed late, ctsopt r2r −0.296 | NO |
| exclusive group, absolute TID (iqr 1.06; iqr 1.08 + 5 SRAM 1.145; + main TID) | CCOpt | on target (+38..+43) | **main group +125..+200**, minlow 0.857, r2r −0.150/−0.756 | NO |
| exclusive group, all 28 SRAMs locked | CCOpt | +92 | main +167, all 23 other SRAMs lose 11–41 ps of low | NO |
| one floating pair group {15 iqr + 5 SRAM} (lever A) | CCOpt | +37 | main +187, minlow 0.858 | NO |
| upsize private leaf chains (C1, EXPLORATORY, needs user exception) | ECO | pre-route +41 → route **+76** | only 8 of 15 pins reachable; low 885; r2r −0.398 (unrelated paths) | NO |

- Pin offsets set inside the 10k-sink default group get absorbed: CCOpt moves the other side.
- Any exclusive group deepens the rest of the tree by +125..+200 ps on both places, and a TID on the default group does not pull it back (reported unmet).
- Private chains reach only the 8 pins under `00057`. The other 7 hang under shared grandparents, which is a CK-tree change and banned.
- No measured lever puts all 15 pins in +15..+50 while keeping low ≥ 890 and the rest of the tree in place.

## Verdict (revised 12/17 after the STA census, MAIN)
- **Clock steering is closed.** Every allowed CCOpt mechanism (pin offsets; absolute, floating and all-SRAM exclusive groups) and the one exploratory ECO (private-chain sizing) were measured. None is needed: the natural large-skew tree already clears the iqr wall.
- **1.580 is not stopped. Its bottleneck has moved** from the iqr wall to two other conditions:
  - low@1.580 ≥ 890 (SRAM pulse width);
  - general draw quality close to 8710 in the winbase, rdA and cwr families.
- a14c stays at 1.600 (v22.1) until a draw meets both.

## Read-only STA @1.580 (12/17, MAIN): what the large natural skew breaks
- **Setup:** g2per 1.580 (setup uncertainty 0, propagated clocks, av_max), SI on + A76, same prep as the G2 score. All violating r2r endpoints were collected (nworst 1, unique pins), with each endpoint's launch and capture family recorded. Files: `exp/o3/sta1580/` (census.tcl, s8795.tsv, s8710.tsv, fam.py, fam.txt).
- **Databases:** 8795 si76 pr_trim (direct15 +190) and the a14c 8710 SI-on + A76 pr_trim (v22.1 base before the e6 ECO, direct15 +18).

  | metric | 8795 (+190) | 8710 (+18) |
  |---|---|---|
  | r2r n / tns / wns | 513 / −10.97 / −0.132 | 273 / −2.93 / −0.043 |
  | (a) launched by iqr | **0** | 23 / −0.335 (11%) |
  | SRAM Q → iqr (the wall) | 1 / −0.075 (0.7%) | 31 / −0.539 (18%), wns −0.043 (G_IMG_23) |
  | winbase (sU_r/sR_r/sL_r launch) | 168 / −3.49 (32%), wns −0.118 | 51 / −0.40 (14%) |
  | other large families | rdA −1.58 (→R_, orec, ia), cwr −1.37 (→qcu, qdl), Ur −0.63, cuB −0.61 (→bs, wns −0.132), R_ −0.43 | sL_r −0.29, cwr −0.20, cXinR −0.19, R_ −0.14, w −0.14 |
- **Reading:**
  - (a) is not the main part. Large skew does not hurt iqr-launched paths: there are 0 violators at +190.
  - It also clears the SRAM→iqr wall. So the +50 upper end of the window in the Crux above is not supported by data; only the lower end (≥ about +15) holds.
  - 8795 fails at 1.580 on families unrelated to iqr: winbase, rdA, cwr, cuB/bs. That is ordinary draw quality.
  - 8795 also fails on low 885 (SRAM pulse width), which does not depend on direct15 skew.
- **Consequence:** there is no iqr→X retime to hand to O2. Reaching 1.580 would need, at the same time, a closed SRAM→iqr wall (natural large-skew trees already give that), low ≥ 890, and a draw whose winbase/rdA/cwr families close. None of the 24 measured a14c draws has all three. So 1.580 needs **low ≥ 890 and 8710-class general quality**; skew needs no upper limit.

## 1.580 screen (12/17, MAIN) — applied to every 97r draw alongside the 1.600 screen
1. direct15 skew p50 ≥ **+15**, with no upper limit (measure.py on the G2 SDF).
2. **low@1.580 ≥ 890**, where low@1.580 = G2 low + 0.020.
3. G2 r2r is judged mainly by the winbase, rdA and cwr families, using the STA census at 1.580 (`exp/o3/sta1580/census.tcl` + `fam.py`).
   - Families: winbase = capture winbase; rdA and cwr = launch family (cuB is also reported).
   - Reference 8710 (+18): winbase 50 / −0.40 / −0.026; rdA 2 / −0.01 / −0.009; cwr 28 / −0.20 / −0.025; cuB 10 / −0.10 / −0.024; total 273 / −2.93 / −0.043 (n / tns / wns).
   - Failing example 8795: winbase 154 / −3.17 / −0.118; rdA 55 / −1.58 / −0.055; cwr 77 / −1.37 / −0.052; cuB 19 / −0.61 / −0.132.
   - Provisional bar (O3): each of winbase, rdA and cwr has wns ≥ −0.045, i.e. 8710 class. Final call by MAIN.
- Every 97r draw is scored at both 1.580 (this screen) and 1.600 (O2's screen: G2 @1.560 r2r ≥ −60, low@1.600 ≥ 890, icgE/tbout ≥ 0).
- O2 runs the census on its 97r 8710 TA DB (low@1.600 965, the best candidate so far); O3 runs it on 8660 and 8650.

## Next change and owner (O3 recommendation)
1. **AT on a14c now comes from area, not period.**
   - The 97r rows route (NL50/NU47) is running. O2 has 8700 (host4) and 8710 (host3); O3 has 8660 → 8650 (host2), a seed list agreed with O2.
   - The screen is G2 @1.560 r2r ≥ −60, low@1.600 ≥ 890 and icgE/tbout ≥ 0, then TA @1.600.
   - Owner: O2 + O3.
2. **(Done 12/17, see the read-only STA section: iqr-launched paths are not the problem, so there is no RTL retime topic. 1.580 moves to the low + family screen above.)** Original proposal: make the wall tolerate the natural skew instead of steering the tree.
   - Step one (O3, a cheap read-only STA on an existing large-skew DB, e.g. 8795 si76 pr_trim): find out what a large +80..+270 skew actually breaks. Candidates are paths launched by iqr (iqr → consumer) and the low budget.
   - If it is the iqr-launched paths, the change is RTL/DC: shorten or retime the logic after iqr so it carries the extra ~150 ps of launch lateness. Owner: O2 (RTL/DC), with O3 measuring.
   - A user exception to the CK-tree ban would not by itself be enough: sizing only reaches 8 of 15 pins, and the shared levels sit on top of the main tree.
