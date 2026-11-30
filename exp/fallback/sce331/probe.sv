// SCE331 read-only per-pass phase probe for B (n13ri A2 RTL). Hierarchical refs only.
module probe;
  integer cs [0:15]; integer crd, cwr, cboth, cidle, tot, k, seg, rdoc;
  integer lastp;
  reg [3:0] pst;
  initial begin for (k=0;k<16;k=k+1) cs[k]=0; crd=0;cwr=0;cboth=0;cidle=0;tot=0;seg=0;pst=0; rdoc=0; end
  wire [3:0] st = testbench.u_SCE.st;
  always @(posedge testbench.u_SCE.i_clk) if (!testbench.u_SCE.i_rst) begin
    tot = tot + 1;
    cs[st] = cs[st] + 1;
    if (st == 4'd2) begin
      if (testbench.u_SCE.img_rd && testbench.u_SCE.dp_wr) cboth = cboth + 1;
      else if (testbench.u_SCE.img_rd) crd = crd + 1;
      else if (testbench.u_SCE.dp_wr) cwr = cwr + 1;
      else cidle = cidle + 1;
    end
    if (testbench.u_SCE.rdg) rdoc = rdoc + 1;
    if (st == 4'd4 && pst != 4'd4) begin
      $display("PASS p=%0d w=%0d wrp=%0d lk=%0d pend=%0d IN=%0d TAIL=%0d PRE=%0d PREP=%0d DP=%0d rd=%0d wr=%0d both=%0d idle=%0d DRN=%0d ARG=%0d BTprev=%0d OUT=%0d redo=%0d t=%0d",
        testbench.u_SCE.p, testbench.u_SCE.w_img, testbench.u_SCE.wrp, testbench.u_SCE.lk, testbench.u_SCE.pend,
        cs[0], cs[7], cs[9], cs[1], cs[2], crd, cwr, cboth, cidle, cs[8], cs[3], cs[4], cs[5], rdoc, tot);
      for (k=0;k<16;k=k+1) if (k!=4) cs[k]=0; crd=0;cwr=0;cboth=0;cidle=0; rdoc=0;
    end
    if (st != 4'd4 && pst == 4'd4) begin $display("BT p=%0d bcol=%0d cyc=%0d", testbench.u_SCE.p, testbench.u_SCE.bcol, cs[4]); cs[4]=0; end
    pst = st;
  end
  final $display("FINAL IN=%0d TAIL=%0d PRE=%0d PREP=%0d DP=%0d rd=%0d wr=%0d both=%0d idle=%0d DRN=%0d ARG=%0d BT=%0d OUT=%0d END=%0d tot=%0d",
        cs[0], cs[7], cs[9], cs[1], cs[2], crd, cwr, cboth, cidle, cs[8], cs[3], cs[4], cs[5], cs[6], tot);
endmodule
