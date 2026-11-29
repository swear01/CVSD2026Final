#!/bin/bash
# Gate-level / post-layout simulation with the untouched TA testbench, TA *_sim.f top section and vendor SRAM model.
#
#   tools/sce303/postsim.sh gate NETLIST.v SDF [PAT ...]      # 03_GATE flow: SCE_syn.v + SCE_syn.sdf, +define+GATE
#   tools/sce303/postsim.sh post NETLIST.v SDF [PAT ...]      # 05_POST flow: SCE_pr.v  + SCE_pr.sdf,  +define+POST
#
# Env: PERIOD (ns, default 1.780; written into the run copy of testbench.sv, the only TB edit)
#      TSC    (testbench timescale, default 1ns/10ps = TA)      SRAMS (default 1024; "1024 8192" for both)
#      OUT    (run dir, default a fresh mktemp dir)            TMO (seconds per pattern, default 5400)
#      LIB    (tsmc13_neg.v; default /path/to/share/... if present, else the host4/host3 copy)
# Patterns default to PAT2 PAT5 (the scored public 32-seam pair); PAT0..PAT5 are what the TA package carries.
# Each pattern compiles its own simv like 03_run / 05_run (the PAT define is a compile-time macro) and runs in parallel.
# The repo tree (00_TB, 03_GATE, 05_POST, sram_*) is only read; everything is written under OUT.
set -euo pipefail
export LC_ALL=C
die() { echo "postsim: $*" >&2; exit 2; }
[ $# -ge 3 ] || die "usage: $0 gate|post NETLIST.v SDF [PAT ...]"
MODE=$1 NET=$(readlink -f "$2") SDF=$(readlink -f "$3"); shift 3
PATS=${*:-PAT2 PAT5}
REPO=$(cd "$(dirname "$0")/../.." && pwd)
PERIOD=${PERIOD:-1.780} TSC=${TSC:-1ns/10ps} SRAMS=${SRAMS:-1024} TMO=${TMO:-5400}
case $MODE in
  gate) D=03_GATE F=gate_sim.f DEF=GATE NV=SCE_syn.v SV=SCE_syn.sdf ;;
  post) D=05_POST F=post_sim.f DEF=POST NV=SCE_pr.v  SV=SCE_pr.sdf ;;
  *) die "mode must be gate or post" ;;
esac
[ -s "$NET" ] && [ -s "$SDF" ] || die "missing netlist or SDF"
case $PERIOD in [0-9].[0-9]|[0-9].[0-9][0-9]|[0-9].[0-9][0-9][0-9]|[0-9]*.[0-9]) ;; *) die "bad PERIOD=$PERIOD" ;; esac
case $TSC in 1ns/10ps|1ns/1ps|1ns/100fs) ;; *) die "bad TSC=$TSC" ;; esac
for p in $PATS; do case $p in PAT[0-5]) ;; *) die "pattern $p not in the TA package (PAT0..PAT5)" ;; esac; done
if [ -z "${LIB:-}" ]; then
  for L in /path/to/cell_library/Verilog/tsmc13_neg.v /path/to/cell_library/Verilog/tsmc13_neg.v; do
    [ -s "$L" ] && { LIB=$L; break; }; done
fi
[ -s "${LIB:-}" ] || die "tsmc13_neg.v not found (set LIB)"

# Half period must be exact at the TB precision, otherwise the simulated clock is not PERIOD (1.85/2 at 10ps -> 1.86).
prec=$(awk -v t=$TSC 'BEGIN{split(t,a,"/"); u=a[2]; v=u+0; s=u; sub(/[0-9.]+/,"",s); m=(s=="ps")?1e-3:(s=="fs")?1e-6:1; print v*m}')
awk -v p=$PERIOD -v q=$prec 'BEGIN{h=p/2/q; exit !(h==int(h+0.5) || (h-int(h))<1e-9 || (int(h)+1-h)<1e-9)}' \
  || die "PERIOD/2 = $(awk -v p=$PERIOD 'BEGIN{print p/2}') ns is not a multiple of $TSC precision; simulated clock would differ from PERIOD"

OUT=${OUT:-$(mktemp -d "${TMPDIR:-/tmp}/sce303-${MODE}.XXXXXX")}
[ -e "$OUT/$D" ] && die "$OUT/$D exists"
mkdir -p "$OUT/00_TB" "$OUT/$D"
ln -s "$REPO/00_TB/PATTERN" "$OUT/00_TB/PATTERN"
sed -e "s/^\`define PERIOD .*/\`define PERIOD    $PERIOD/" -e "s#^\`timescale .*#\`timescale $TSC#" \
  "$REPO/00_TB/testbench.sv" > "$OUT/00_TB/testbench.sv"
for s in 1024 8192; do mkdir -p "$OUT/sram_${s}x8_t13"; cp "$REPO/sram_${s}x8_t13/sram_${s}x8_t13.v" "$OUT/sram_${s}x8_t13/"; done
cp "$NET" "$OUT/$D/$NV"; cp "$SDF" "$OUT/$D/$SV"
# TA .f: keep the locked top section byte-for-byte except the library path (ADFP /path/to/share vs local) and +fsdbon
# (no Verdi PLI here; the TB only dumps with +define+FSDB). Bottom section: SRAM model lines uncommented per SRAMS.
sed_sram=()
for s in $SRAMS; do sed_sram+=(-e "s#^// \(\.\./sram_${s}x8_t13/sram_${s}x8_t13\.v\)#\1#"); done
sed -e '/^+fsdbon/d' -e "s#^-v .*tsmc13_neg\.v#-v $LIB#" "${sed_sram[@]}" "$REPO/$D/$F" > "$OUT/$D/$F"
diff "$REPO/$D/$F" "$OUT/$D/$F" > "$OUT/$D/$F.diff" || true

# Preflight: every cell the netlist instantiates must have a model (TA flow has no ANTENNA/filler models).
awk '/^[ \t]*[A-Za-z_][A-Za-z0-9_]*[ \t]+[A-Za-z_\\][^ \t(]*[ \t]*\(/ {print $1}' "$OUT/$D/$NV" | sort | uniq -c | sort -rn > "$OUT/$D/cells.txt"
cat "$LIB" "$OUT"/sram_*/sram_*.v "$OUT/$D/$NV" | grep -oE '^[ \t]*module[ \t]+[A-Za-z_][A-Za-z0-9_]*' | awk '{print $2}' | sort -u > "$OUT/$D/models.txt"
awk 'NR==FNR{m[$1]=1; next} !($2 in m) && $2!="module" && $2!="input" && $2!="output" && $2!="wire" && $2!="inout" && $2!="assign" && $2!="supply0" && $2!="supply1" && $2!="tri" && $2!="reg" {print}' \
  "$OUT/$D/models.txt" "$OUT/$D/cells.txt" > "$OUT/$D/unmodeled.txt"
if [ -s "$OUT/$D/unmodeled.txt" ]; then echo "postsim: cells without a simulation model (TA flow would fail to elaborate):"; cat "$OUT/$D/unmodeled.txt"; fi

set +u; source /path/to/tools/vcs.sh cur >/dev/null 2>&1 || true; set -u
command -v vcs >/dev/null || die "vcs not found"
cd "$OUT/$D"
# Violation filter: full lines for the first 200, a count for everything, and the count after the 10-cycle reset window
# (spec p.27: violations from （原文略，見課程討論區 #986454）). The TB raises rst at the first posedge
# (t = PERIOD) for RST_CYCLE cycles, so the window ends at 11 * PERIOD.
cp "$REPO/tools/sce303/filt.awk" filt.awk
# global precision = finest of TB (TSC) and the 1ns/1ps cell / SRAM models
gp=$(awk -v q=$prec 'BEGIN{print (q<1e-3)?q:1e-3}')
lim=$(awk -v p=$PERIOD -v q=$gp 'BEGIN{printf "%d", 11*p/q+0.5}')
echo "mode=$MODE period=$PERIOD tsc=$TSC srams=$SRAMS lib=$LIB" > run.cfg
sha256sum "$NV" "$SV" ../00_TB/testbench.sv "$F" >> run.cfg
# One tree per pattern (TB paths are ../00_TB and ../$D; VCS writes sdfAnnotateInfo into cwd).
for P in $PATS; do
  mkdir -p "$OUT/$P/$D"; for x in 00_TB sram_1024x8_t13 sram_8192x8_t13; do ln -s "../$x" "$OUT/$P/$x"; done
  for x in "$NV" "$SV" "$F" filt.awk; do ln -s "../../$D/$x" "$OUT/$P/$D/$x"; done
  ( cd "$OUT/$P/$D" && timeout "$TMO" vcs -full64 -R -q -f "$F" -debug_access+all +define+$P 2>&1 \
      | awk -v lim=$lim -f filt.awk > "$OUT/$D/${MODE}_$P.log"
    cp sdfAnnotateInfo "$OUT/$D/sdfAnnotateInfo_$P" 2>/dev/null || true ) &
done
wait
{ printf '%-5s %-5s %8s %13s %8s %8s %s\n' PAT RESULT CYCLES TOTAL_NS VIOL VIOL_RST SDF_ANNOT
for P in $PATS; do
  L=${MODE}_$P.log
  r=$(grep -oE "PAT[0-9] (PASS|FAIL)" $L | head -1 | awk '{print $2}' || true)
  [ -z "$r" ] && grep -q "Runtime exceeded" $L && r=MAXCYC; r=${r:-NONE}
  c=$(grep -m1 -oE 'Sim. Cycle: [0-9]+' $L | awk '{print $3}' || true); c=${c:-0}
  t=$(grep -m1 -oE 'Total Time: [0-9.]+' $L | awk '{print $3}' || true); t=${t:-0}
  v=$(awk '/^SCE303_TIMING_VIOLATIONS/{print $2}' $L); v=${v:-?}
  w=$(awk '/^SCE303_VIOLATIONS_AFTER_RESET_WINDOW/{print $2}' $L); w=${w:-?}
  a=$(awk '/No. of Pathdelays/{p=$NF} /No. of Tchecks/{k=$NF} END{print "path " p " tchk " k}' sdfAnnotateInfo_$P 2>/dev/null || echo "?")
  # unannotated async set/reset checks: Innovus RECREM vs tsmc13_neg.v $setuphold(CK, RN) leaves these at the
  # model defaults and the flop goes X at reset release (NOTES.md "Sync reset on p / dn")
  u=$(sed -n '/Design Not Annotated/,$p' sdfAnnotateInfo_$P 2>/dev/null | grep -cE '\$(setuphold|recrem|recovery|removal)\([^,]*, *(pos|neg)edge (RN|SN)' || true)
  printf '%-5s %-5s %8s %13s %8s %8s %s unannot_RN/SN %s\n' $P $r $c $t $v $w "$a" "$u"
done; } | tee summary.txt
awk '$1 ~ /^PAT[0-9]/{s+=$4} END{printf "sum Total Time (listed patterns): %.2f ns\n", s}' summary.txt | tee -a summary.txt
grep -H "^SCE303_MSG" ${MODE}_*.log > vcs_msgs.txt || true
echo "run dir: $OUT/$D"
# exit 0 only if every listed pattern printed PASS with no timing violation after the reset window
awk '$1 ~ /^PAT[0-9]/ && ($2!="PASS" || $6!="0") {b=1} END{exit b}' summary.txt
