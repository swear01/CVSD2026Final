# sourced by run_rtl.sh / img_run.sh / img_all.sh / trace_cmp.sh
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd); TBD=$ROOT/v7/tb
SCR=${SCRATCH:-/var/tmp/v7}/sim; BIN=${SCRATCH:-/var/tmp/v7}/bin; mkdir -p "$SCR" "$BIN"
# DUT: RTL="a.v b.v" overrides v7/rtl/*.v ; gate/post: NETLIST=<file> SDF=<file> PERIOD=<ns>
if [ -n "${NETLIST:-}" ]; then
  GATEMODE=1; DUT=$(readlink -f "$NETLIST"); [ -n "${SDF:-}" ] && [ -n "${PERIOD:-}" ] || { echo "gate mode needs NETLIST, SDF and PERIOD (never run gate sims without SDF)"; exit 2; }
  SDF=$(readlink -f "$SDF")
else
  GATEMODE=0; DUT=${RTL:-$(python3 -I "$TBD/ver/rtlfiles.py" "$ROOT/v7/rtl")}
  [ -n "${DUT// /}" ] || { echo "no RTL: v7/rtl/*.v is empty (set RTL=\"files\")"; exit 2; }
  DUT=$(for f in $DUT; do readlink -f "$f"; done | tr '\n' ' ')
fi
CBDK=$(ls -d /path/to/cell_library /path/to/cell_library 2>/dev/null | head -1)
SRAMV=$ROOT/sram_1024x8_t13/sram_1024x8_t13.v
setup_vcs() { type vcs >/dev/null 2>&1 || source /path/to/tools/vcs.sh cur >/dev/null 2>&1; }
dutkey() { { echo "$DUT $GATEMODE ${DEF:-} ${PERIOD:-}"; cat $DUT "$TBD/tb_img.sv"; } | md5sum | cut -c1-10; }
vcs_flags() { # -> common VCS flags for RTL (default) or gate mode
  echo -full64 -sverilog +v2k -q +libext+.v+.sv+.vlib -y /path/to/tools/sim_ver +incdir+/path/to/tools/sim_ver
  if [ $GATEMODE = 1 ]; then echo +maxdelays -negdelay +neg_tchk -diag=sdf:verbose +define+SDFEN; else echo +notimingcheck; fi
}
build_gold() { [ "$BIN/gold" -nt "$TBD/gold.cpp" ] || g++ -O2 -std=c++17 "$TBD/gold.cpp" -o "$BIN/gold"; }
# build_img -> sets IMGD (cache dir), ENG; engine vcs (default) | verilator
build_img() {
  ENG=${ENGINE:-vcs}; IMGD=$SCR/img_${ENG}_$(dutkey); [ -f "$IMGD/.done" ] && return 0
  mkdir -p "$IMGD"; exec 9>"$IMGD/.lock"; flock 9; [ -f "$IMGD/.done" ] && return 0
  local s=$SECONDS
  if [ $ENG = vcs ]; then setup_vcs
    echo "\`define SDF_FILE \"$SDF\"" > "$IMGD/sdf.vh"
    ( cd "$IMGD" && vcs $(vcs_flags) +incdir+"$IMGD" ${DEF:-} -Mdir=csrc -o simv "$TBD/tb_img.sv" $DUT $SRAMV -v $CBDK/Verilog/tsmc13_neg.v > build.log 2>&1 ) || { echo "BUILD FAIL, see $IMGD/build.log"; tail -15 "$IMGD/build.log"; exit 3; }
  else
    [ $GATEMODE = 0 ] || { echo "verilator route is RTL only"; exit 2; }
    python3 -I "$TBD/mkcells.py" "$IMGD/cells.v" "$CBDK/Verilog/tsmc13_neg.v" $DUT > "$IMGD/build.log" 2>&1
    ( cd "$IMGD" && verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -O3 -j 8 --top-module testbench --Mdir obj -o simv ${DEF:-} "$TBD/tb_img.sv" $DUT "$TBD/sram_beh.v" cells.v >> build.log 2>&1 && cp obj/simv simv ) || { echo "BUILD FAIL, see $IMGD/build.log"; tail -15 "$IMGD/build.log"; exit 3; }
  fi
  echo "built $ENG in $((SECONDS-s))s: $IMGD" >&2; touch "$IMGD/.done"
}
