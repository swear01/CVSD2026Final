// SCE317 observation only: per-cycle hash of the CAP request/grant/Q stream and the SRAM bank port.
module sce317_stream;
  `define U317 testbench.u_SCE.u_scan
  localparam logic [63:0] P=64'h100000001b3;
  logic [63:0] hc, hb; int n;
  wire [575:0] cv={`U317.cap.o_r_valid,`U317.cap.o_r_addr,`U317.cap.i_r_grant,`U317.cap.i_q_valid,`U317.cap.i_r_ready,248'd0};
  wire [511:0] bv={`U317.o_bank_valid,`U317.o_bank_write,`U317.o_bank_addr,`U317.o_bank_data,32'd0};
  initial begin hc=64'hcbf29ce484222325; hb=hc; n=0; end
  always @(posedge `U317.i_clk) if (!`U317.i_rst) begin : h
    bit [575:0] c2; bit [511:0] b2; c2=cv; b2=bv;  // X/Z -> 0
    for (int i=0;i<9;i++) hc=(hc^c2[64*i+:64])*P;
    for (int i=0;i<8;i++) hb=(hb^b2[64*i+:64])*P;
    n++;
  end
  final $display("K317S n=%0d cap=%016h bank=%016h", n, hc, hb);
endmodule
