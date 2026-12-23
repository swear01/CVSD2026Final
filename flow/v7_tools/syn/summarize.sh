#!/bin/bash
# summary of a finished DC run (cwd = 02_SYN)
echo "== $(cat DONE)"; echo "-- period: $(grep -m1 'create_clock\|set CYCLE' SCE_dc.sdc)"
for v in max min; do echo "-- $v: $(grep -m1 'slack' Report/SCE_syn.timing_$v)"; done
grep -E "Design WNS|Total Negative Slack|No\. of Violating|Hold Violation|Cell Area|Sequential Cell|Macro/Black" Report/qor.rpt | head -20
grep -E "Total cell area|Combinational area|Noncombinational|Macro/Black Box area" Report/SCE_syn.area | head
echo "-- hierarchical area (instances other than ICGs, top 15) / ICG total"; awk '/^[A-Za-z_][A-Za-z0-9_\/\.\[\]]* +[0-9]/ && !/^clk_gate_/ {print}' Report/SCE_syn.area | sort -k2 -g -r | head -15
awk '/^clk_gate_/ {n++; a+=$2} END {printf "ICG instances %d area %.0f\n", n, a}' Report/SCE_syn.area
echo "-- std-cell area (total - macro): $(awk '/Total cell area/ {t=$4} /Macro\/Black Box area/ {m=$4} END {printf "%.0f", t-m}' Report/SCE_syn.area)"
echo "-- top-20 endpoints"; sed -n '/Endpoint/,$p' Report/top20_endpoints.rpt | head -30
echo "-- registers: $(grep -c ' DFF\| EDFF\| SDFF' Netlist/SCE_syn.v) flop-ish lines; ICG: $(grep -c TLATNCA Netlist/SCE_syn.v)"
