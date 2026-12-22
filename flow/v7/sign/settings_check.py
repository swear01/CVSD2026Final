# settings_check.py <DBS/final.dat> <apr.log>: settings of the saved final database and of the final timing (TA rulings in /var/tmp/v7rules/CTS_SETTINGS.md), one PASS / FAIL line
import re,sys,glob,os
d,lg=sys.argv[1:3]; bad=[]; rd=lambda p: open(p,errors="ignore").read()
sdc="\n".join(rd(x) for x in glob.glob(d+"/mmmc/modes/*/*.sdc")); lat="\n".join(rd(x) for x in glob.glob(d+"/mmmc/views/*/latency.sdc")); mode=rd(d+"/SCE.mode"); vw=rd(d+"/viewDefinition.tcl")
def need(c,t):
    if not c: bad.append(t)
need("-source" not in lat and not re.search(r"set_clock_latency.*-source",sdc),"clock source latency set by hand or by the tool")
need(re.search(r"set_propagated_clock",sdc),"clock not propagated")
io=re.findall(r"set_(?:input|output)_delay\s+(.*)",sdc); need(len(io)>70 and all(re.search(r"(^|\s)1(\.0+)?\s",x) for x in io),f"I/O delays not 1 ns ({len(io)})")
need(re.search(r"SIAware true",mode),"SI off"); need(not re.search(r"derate",sdc+vw+mode),"derate")
need(re.search(r"set_analysis_view -setup \[list av_max\] -hold \[list av_min av_max\]",vw),"views are not setup av_max, hold av_min + av_max")
need(re.search(r"lib_max.*?slow\.lib.*?sram_1024x8_t13_slow",vw,re.S),"slow library missing in av_max")
L=rd(lg).split("\n"); w=[i for i,l in enumerate(L) if l.startswith("<CMD> write_sdf")]; u=[i for i,l in enumerate(L) if l.startswith("<CMD> update_constraint_mode")]
if not w or not u: bad.append("no final timing in the log")
else:
    a=max([i for i in u if i<w[-1]],default=0); v=[l for l in L[a:w[-1]] if l.startswith("<CMD> set_analysis_view")]
    need(len(set(v))==1 and "-hold {av_min av_max}" in v[0],"different views for reports, database and SDF: "+" | ".join(sorted(set(v))))
io=re.findall(r"update_io_latency: (\d)",rd(lg)); need("1" not in io,"update_io_latency on")
rs=[l for l in L if l.startswith("<CMD> reset_clock_latency -source")]
print(("FAIL " if bad else "PASS ")+"final settings: "+("; ".join(bad) if bad else f"no source latency, propagated, I/O 1 ns, SI on, no derate, same views for reports, database and SDF")+(f" (old script: reset_clock_latency -source ran {len(rs)} time(s); update_io_latency was {'off, so nothing was removed' if io and '1' not in io else 'not logged'})" if rs else ""))
