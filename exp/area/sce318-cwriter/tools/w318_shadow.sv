// SCE318 lockstep shadow: the 77938b9 writer (old_compact63_write) runs beside the
// live writer on the same inputs; every output is compared every cycle.
// Mismatches are split into accepted-group cycles (fire) and the rest.
`define W testbench.u_SCE.u_scan.map_write
module w318_shadow;
  wire ra, qa, da; wire [2:0] ba; wire [7:0] aa, fa, ha; wire [23:0] va; wire [239:0] wa; wire [191:0] xa, ta; wire [31:0] la;
  old_compact63_write #(24) S(`W.i_clk, `W.i_rst, `W.i_cancel, `W.i_s3_valid, ra, `W.i_s3_row, `W.i_s3_x, `W.i_width, `W.i_s3_dirs,
      `W.i_skip, `W.i_left_seed, `W.i_anchor_x, aa, va, wa, xa, `W.i_w_grant, qa, da, ba, ta, fa,
      `W.i_wide_boundary, `W.i_mirror, `W.i_mk, `W.i_mseed, `W.i_mesel, `W.i_mcount, ha, la, `W.i_s3_last);
  integer cyc=0, fires=0, m_fire[0:11], m_other[0:11], tag_ok_fire=0, tag_any_other=0;
  initial for (int i=0;i<12;i++) begin m_fire[i]=0; m_other[i]=0; end
  always @(negedge `W.i_clk) if (testbench.rst === 1'b0) begin : cmp
    logic [11:0] mm; logic fire; logic [191:0] okmask;
    cyc++;
    fire = `W.i_s3_valid === 1'b1 && `W.o_s3_ready === 1'b1;
    if (fire) fires++;
    mm = {ra !== `W.o_s3_ready, aa !== `W.o_bottom_ancestor, va !== `W.o_w_valid, wa !== `W.o_w_addr, xa !== `W.o_w_data,
          qa !== `W.o_quiescent, da !== `W.o_table_done, ba !== `W.o_done_band, ta !== `W.o_s3_tags, fa !== `W.o_prev_f96,
          ha !== `W.o_mhist, la !== `W.o_live32};
    for (int i=0;i<12;i++) if (mm[i]) begin if (fire) m_fire[i]++; else m_other[i]++; end
    if (fire) begin
      for (int l=0;l<24;l++) okmask[8*l+:8] = {8{int'(`W.i_s3_x)+l < int'(`W.i_width) &&
          (`W.i_mirror !== 1'b1 || int'(`W.i_s3_x)+l < (`W.i_mesel==2'd0 ? 24 : `W.i_mesel==2'd1 ? 48 : 72))}};
      if (((ta ^ `W.o_s3_tags) & okmask) !== '0) tag_ok_fire++;
    end
  end
  final begin
    $display("W318S cyc=%0d fires=%0d tags_oklanes_fire=%0d | fire: ready=%0d anc=%0d wv=%0d wa=%0d wd=%0d q=%0d done=%0d band=%0d tags=%0d f96=%0d mh=%0d live=%0d | other: ready=%0d anc=%0d wv=%0d wa=%0d wd=%0d q=%0d done=%0d band=%0d tags=%0d f96=%0d mh=%0d live=%0d",
      cyc, fires, tag_ok_fire, m_fire[11],m_fire[10],m_fire[9],m_fire[8],m_fire[7],m_fire[6],m_fire[5],m_fire[4],m_fire[3],m_fire[2],m_fire[1],m_fire[0],
      m_other[11],m_other[10],m_other[9],m_other[8],m_other[7],m_other[6],m_other[5],m_other[4],m_other[3],m_other[2],m_other[1],m_other[0]);
  end
endmodule
