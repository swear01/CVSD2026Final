# Performance history (compliant releases on 12/16, plus v20)

AT = (PAT2 + PAT5 cycles) × declared period × area, as in `reports/design.spec` (COOL A85). Area is the die (2016.18 × 1331.68 = 2,684,906.582 µm², 98 rows) for every row below. All AT values were recomputed from the columns and match the ledger.

| Version | Declared period (ns) | PAT2 cycles | PAT5 cycles | PAT2+PAT5 | Time (ns) | Area (µm²) | AT | vs v22.1 | What changed | Ledger |
|---|---|---|---|---|---|---|---|---|---|---|
| v20 *(withdrawn)* | 1.560 | 42,894 | 48,261 | 91,155 | 142,201.80 | 2,684,906.582 | 3.81799e11 | −1.28% | ECO1550b f1g. Withdrawn 12/16: STA/SDF ran with SI off and custom path groups (A70/A80) | 8573–8575, 10424–10425 |
| v20.1 | 1.780 | 42,894 | 48,261 | 91,155 | 162,255.90 | 2,684,906.582 | 4.35642e11 | +12.65% | v20 DB, SI on, groups removed, setSIMode 3/3 (A76) | 10461–10462 |
| v20.2 | 1.720 | 42,894 | 48,261 | 91,155 | 156,786.60 | 2,684,906.582 | 4.20957e11 | +8.85% | + D2 BUFX8 data ECO | 10470, 10677–10683 |
| v21 | 1.720 | 42,894 | 47,132 | 90,026 | 154,844.72 | 2,684,906.582 | 4.15744e11 | +7.50% | New RTL a14c (f0022377, −1,129 cycles), seed 8700 holdmx QN | 10471–10472 |
| v21.1 | 1.680 | 42,894 | 47,132 | 90,026 | 151,243.68 | 2,684,906.582 | 4.06075e11 | +5.00% | + BUF + plq reroute | 10476, 10693 |
| v22 | 1.620 | 42,894 | 47,132 | 90,026 | 145,842.12 | 2,684,906.582 | 3.91572e11 | +1.25% | a14c re-run with the SI-on flow from placement, seed 8710 | 10480 |
| **v22.1 (PRIMARY)** | **1.600** | **42,894** | **47,132** | **90,026** | **144,041.60** | **2,684,906.582** | **3.86738e11** | — | + e6 data ECO (BUFX16, NAND pin swap, X2→X4, Q reroutes) | 10483–10486 |

Notes:
- PAT0 is 18,464 cycles for all versions. The hidden PAT7 is not scored here; the proxy run is 50,789 (a14c) / 51,168 (v20 line).
- v20 → v22.1 is the only like-for-like compliant comparison worth stating: v20.1 (first SI-on v20) 4.35642e11 → v22.1 3.86738e11 = −11.2%.
- The 1.600 floor for this RTL: 1.580 fails on SRAM Q → iqr capture flops by 7–15 ps on every pattern (SRAM CLK→Q ≈ [lib value] ns + setup [lib value] ps). Ledger 10487, 10518.
- Machine-readable copy: `performance.csv`.
