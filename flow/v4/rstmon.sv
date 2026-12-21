`timescale 1ns/1ps
module rstmon2;
  wire clk=testbench.clk; wire rst=testbench.rst; integer n=0;
  always @(posedge clk) begin n=n+1;
    if(n<=10) $display("RM edge=%0d t=%0.3f pre-edge: rst=%b in_ready=%b out_valid=%b", n,$realtime,$sampled(rst),$sampled(testbench.in_ready),$sampled(testbench.out_valid));
  end
endmodule
module srammon(input CLK,CEN,WEN,input [9:0] A);
  integer c=0, bw=0, ba=0;
  always @(posedge CLK) if(testbench.rst===1'b0) begin c=c+1;
    if(CEN!==1'b1) begin
      if((WEN^WEN)!==1'b0) begin bw=bw+1; if(bw<=3) $display("SM WEN=X t=%0.3f c=%0d %m",$realtime,c); end
      if((^A)===1'bx) begin ba=ba+1; if(ba<=3) $display("SM ADDR=X wen=%b t=%0.3f c=%0d %m",WEN,$realtime,c); end
    end end
  final $display("SMSUM %m edges=%0d wenx=%0d addrx=%0d",c,bw,ba);
endmodule
bind sram_1024x8_t13 srammon u_sm(.CLK(CLK),.CEN(CEN),.WEN(WEN),.A(A));
