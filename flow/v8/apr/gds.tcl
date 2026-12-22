restoreDesign DBS/final.dat SCE; setMultiCpuUsage -localCpu 2
saveNetlist tmp/chk.v -excludeCellInst {FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1 ANTENNA}
streamOut out/SCE.gds -mapFile library/streamOut.map -libName DesignLib -merge {library/gds/tsmc13gfsg_fram.gds sram_1024x8_t13/sram_1024x8_t13.gds} -units 1000 -mode ALL
exit
