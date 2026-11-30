module dump; integer fd; initial fd = $fopen("out.hex", "w");
  always @(posedge testbench.clk) if (testbench.out_valid) $fdisplay(fd, "%08h", testbench.out_data);
endmodule
