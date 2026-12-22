// outputs around every rising edge of i_clk: after the first edge that samples i_rst=1 both must be 0; ready after the last accepted word
`timescale 1ns/1ps
module rstmon; int n=0, acc=0; bit s=0; int late=0; int bad=0;
 always @(posedge testbench.clk) begin
  if (s && (testbench.in_ready!==0 || testbench.out_valid!==0) && testbench.rst) begin bad++; $display("MON BAD t=%0t rdy %b val %b", $time, testbench.in_ready, testbench.out_valid); end
  if (n<8) begin $display("MON edge %0d t=%0t rst %b before-edge rdy %b val %b", n, $time, testbench.rst, testbench.in_ready, testbench.out_valid); n++; end
  if (testbench.rst===1) s=1;
  if (testbench.in_valid && testbench.in_ready) acc++;
  if (acc==6016 && !testbench.in_valid && testbench.in_ready===1) late++;
 end
 final $display("MON bad %0d words %0d cycles with ready=1 after the last word %0d", bad, acc, late);
endmodule
