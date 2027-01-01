// 1.5x clock: pulse A = i_clk high phase of every third cycle (edges 0,3,6 P), pulse B = i_clk low phase 1.5 P later. core rises every 1.5 P, high 0.5 P.
module ckgen (input i_clk, input i_rst, output core_clk, output r1);
  // r1: one i_clk ahead of the ring position whose next edge is aligned; the only phase reference for the crossing logic
  wire ck0, n1, ca, cb, ga, gb, na, nb, enA, enB, ckr;
  CLKBUFX20 u_root (.A(i_clk), .Y(ck0));
  CLKINVX8  u_a1 (.A(ck0), .Y(n1));
  CLKINVX8  u_a2 (.A(n1),  .Y(ca));
  CLKINVX4  u_b1 (.A(ck0), .Y(cb));
  TLATNCAX8 u_ia (.E(enA), .CK(ca), .ECK(ga));
  TLATNCAX8 u_ib (.E(enB), .CK(cb), .ECK(gb));
  OR2X8     u_or (.A(ga), .B(gb), .Y(core_clk));
  // the ring clock is about 0.15 ns later than ck0: i_rst changes 1 ns after the edge, only 40 ps before the next one at P = 1.04.
  // limits (from ck0): late enough for i_rst, early enough for enB (0.5 P)
  CLKBUFX4  u_rb (.A(ck0), .Y(ckr));
  // one-hot ring: r0 -> r1 -> r2; enA high during (2P,3P), enB during (P,2P). Reset stops both gates (no short pulse) and restarts the phase.
  // synopsys sync_set_reset "i_rst"
  reg [2:0] r;
  always @(posedge ckr) if (i_rst) r <= 3'b001; else r <= {r[1:0], r[2]};
  assign enA = r[2]; assign enB = r[1]; assign r1 = r[1];
endmodule
