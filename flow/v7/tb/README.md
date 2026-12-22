# v7/tb: simulation scripts (all scratch under /var/tmp/v7/sim, no FSDB)
- `run_rtl.sh [PATn..]`  official 00_TB/testbench.sv, VCS, 6 patterns in parallel. Env: RTL="files" (default v7/rtl/*.v), DEF="+define+DBG", MAXC.
  Gate/post: `NETLIST=n.v SDF=n.sdf PERIOD=1.6 run_rtl.sh` (1 ps TB copy, PERIOD/SDF patched in a scratch copy).
- `img_run.sh image.raw [seams]`  any 188x128 raw vs C++ golden (gold.cpp), cached simv per DUT; same env + ENGINE=verilator (best effort, RTL only, needs plain RTL: no UDP cells, no mixed =/<= on one reg; v6 does not build), DBG=1, KEEP=1.
- `img_all.sh dir|list|files [-s seams]`  batch, J jobs (default 24), summary line.
- `trace_cmp.sh image.raw [seams]`  RTL (+define+DBG) vs `dump_arch -m 12` (separate file, includes arch.cpp unmodified); `trace_cmp.py ref other` compares any two trace files.
  Trace line: `SEAM n t zf zg so : d0..d127`, n 1-based, d = slab*32+lane decimal, zf/zg decimal masks; seam 1 (cold pass): t=-1, zf=zg=15, so=0 and ignored by the compare unless --strict.
