// SCE300 observation-only per-pass accounting (read-only hierarchical refs; drives nothing).
module sce300_pass_obs;
  int cnt [0:32][0:15]; int fused[0:32]; int skip[0:32]; int wide[0:32]; int rst_n[0:32]; int hm[0:32]; int mir[0:32]; int nmir=0, nmrst=0;
  bit began, fin; int outw; reg prs, phm;
  wire clk = testbench.clk;
  always @(posedge clk) begin : acc
    int p;
    if (testbench.rst === 1'b1) begin began=0; fin=0; outw=0; prs=0; phm=0;
      foreach (cnt[i,j]) cnt[i][j]=0; foreach (fused[i]) begin fused[i]=0; skip[i]=0; mir[i]=0; wide[i]=0; rst_n[i]=0; hm[i]=0; end
    end else if (!fin) begin
      if (testbench.in_valid === 1'b1 && testbench.in_ready === 1'b1) began=1;
      if (began) begin
        p = 188 - int'(testbench.u_SCE.u_scan.width);
        if (testbench.u_SCE.state != 2) p = (testbench.u_SCE.state==0) ? 0 : p;
        if (p<0) p=0; if (p>32) p=32;
        if (testbench.u_SCE.state == 2) begin
          if (testbench.u_SCE.u_scan.fused_wb && (testbench.u_SCE.u_scan.state==1 || testbench.u_SCE.u_scan.state==2 || testbench.u_SCE.u_scan.state==5)) cnt[p][15]++;
          else cnt[p][testbench.u_SCE.u_scan.state]++;
          if (testbench.u_SCE.u_scan.fused_wb) fused[p]=1;
        end else cnt[p][0]++; // ingress / startup (state code 0 slot)
        if (testbench.u_SCE.u_scan.cut_retire === 1'b1) begin skip[p]=testbench.u_SCE.u_scan.checkpoint_skip; mir[p]=testbench.u_SCE.u_scan.checkpoint_mirror; if (testbench.u_SCE.u_scan.checkpoint_mirror) nmir++; wide[p]=testbench.u_SCE.u_scan.checkpoint_wide; end
        if (testbench.u_SCE.u_scan.checkpoint_restart === 1'b1 && !prs) begin rst_n[p]++; if (testbench.u_SCE.u_scan.checkpoint_mirror) nmrst++; end
        if (testbench.u_SCE.u_scan.hint_miss === 1'b1 && !phm) hm[p]++;
        prs = testbench.u_SCE.u_scan.checkpoint_restart === 1'b1; phm = testbench.u_SCE.u_scan.hint_miss === 1'b1;
        if (testbench.out_valid === 1'b1) outw++;
      end
    end
  end
  final begin
    $display("MIRROR passes=%0d restarts=%0d", nmir, nmrst);
    $display("PASSHDR p mir fused skip wide restarts hintmiss outer READ DP BOTTOM WRITE OUTPUT INGRESSROW WBBOTTOM MAPSTART MAPWAIT G4START G4WAIT FUSEDWB");
    for (int i=0;i<=32;i++)
      $display("PASS %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d", i, mir[i], fused[i], skip[i], wide[i], rst_n[i], hm[i],
        cnt[i][0], cnt[i][1], cnt[i][2], cnt[i][3], cnt[i][5], cnt[i][6], cnt[i][8], cnt[i][9], cnt[i][11], cnt[i][12], cnt[i][13], cnt[i][14], cnt[i][15]);
  end
endmodule
