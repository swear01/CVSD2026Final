cd /var/tmp/v5/post/t6_97_1.6_1ps/05_POST; source /path/to/tools/vcs.sh cur >/dev/null 2>&1
cat > /var/tmp/v5/smrst6.sv <<'V'
`timescale 1ns/1ps
module smr(input CLK,CEN,WEN,input [9:0] A);
  always @(posedge CLK) if($realtime<14) $display("SR t=%0.3f rst=%b cen=%b wen=%b ax=%b %m",$realtime,testbench.rst,CEN,WEN,(^A)===1'bx);
endmodule
bind sram_1024x8_t13 smr u_sr(.CLK(CLK),.CEN(CEN),.WEN(WEN),.A(A));
V
sed 's#^\./rstmon.sv#/var/tmp/v5/smrst6.sv#' f > fsr; rm -rf psr; mkdir psr
vcs -full64 -q -f fsr +define+PAT0 -top testbench -Mdir=psr/csrc -o psr/simv > psr/comp.log 2>&1; timeout 600 ./psr/simv > psr/sim.log 2>&1
grep "^SR" psr/sim.log | awk '{split($2,a,"="); printf "edge~%d %s %s %s %s\n", int((a[2]-0.85)/1.6),$3,$4,$5,$6}' | sort | uniq -c; grep PASS psr/sim.log
