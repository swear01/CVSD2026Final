// SCE318 B shadow: the B writer (b318_compact63_write: inputs registered at fire,
// tags/live32 two edges later) runs beside the live A writer on A's accepted groups,
// with every request granted at once. Compares what raw would consume after B lands:
//   tags/live32 of each accepted group (B at T+2 vs A at T), B ready at each A fire,
//   o_busy_next against the next cycle's terminal-first block, pre-edge history reads,
//   and each committed table's W multiset (order and timing free).
`define W testbench.u_SCE.u_scan.map_write
`define S testbench.u_SCE.u_scan
module w318_bshadow;
  wire ra, qa, da, bna, tva, bva; wire [2:0] ba; wire [7:0] aa, fa, ha; wire [23:0] va; wire [239:0] wa; wire [191:0] xa, ta; wire [31:0] la;
  wire fire_a = `W.i_s3_valid === 1'b1 && `W.o_s3_ready === 1'b1;
  b318_compact63_write #(24) B(.i_clk(`W.i_clk), .i_rst(`W.i_rst), .i_cancel(`W.i_cancel), .i_s3_valid(fire_a), .o_s3_ready(ra),
      .i_s3_row(`W.i_s3_row), .i_s3_x(`W.i_s3_x), .i_s3_word(3'((int'(`W.i_s3_x)-(`W.i_mirror===1'b1 ? int'(`W.i_mk) : 0))/24)), .i_width(`W.i_width), .i_s3_dirs(`W.i_s3_dirs), .i_skip(`W.i_skip),
      .i_left_seed(`W.i_left_seed), .i_anchor_x(`W.i_anchor_x), .o_bottom_ancestor(aa), .o_bottom_valid(bva), .o_w_valid(va), .o_w_addr(wa), .o_w_data(xa),
      .i_w_grant(va), .o_quiescent(qa), .o_busy_next(bna), .o_table_done(da), .o_done_band(ba), .o_s3_tags(ta), .o_s3_tags_valid(tva),
      .o_prev_f96(fa), .i_wide_boundary(`W.i_wide_boundary), .i_mirror(`W.i_mirror), .i_mk(`W.i_mk), .i_mesel(`W.i_mesel),
      .i_mseed(`W.i_mseed), .i_mcount(`W.i_mcount), .o_mhist(ha), .o_live32(la), .i_s3_last(`W.i_s3_last));
  logic [191:0] tq [$]; logic [31:0] lq [$]; bit tq_term [$]; bit lq_used [$];
  integer anc_events=0, anc_wait=0, anc_wait_max=0, anc_t0=0; bit anc_pend=0; logic [7:0] anc_want;
  integer cyc=0, fires=0, groups=0, tag_bad=0, live_cmp=0, live_bad=0, live_used_bad=0, stall=0, busy_bad=0,
          f96_bad_fire=0, mh_bad_fire=0, f96_use=0, mh_use=0, anc_bad=0, tabs=0, lost=0;
  longint unsigned tpend=0, tset=0, apend=0;
  longint unsigned atab [$], btab [$];
  logic bna_d=0, blk_cond;
  function automatic longint unsigned wh(int b, logic [9:0] a, logic [7:0] d);
    longint unsigned h = 64'h9e3779b97f4a7c15 ^ {b[7:0], a, d};
    h = (h ^ (h >> 31)) * 64'hbf58476d1ce4e5b9; h = (h ^ (h >> 27)) * 64'h94d049bb133111eb;
    return h ^ (h >> 31);
  endfunction
  always @(posedge `W.i_clk) if (testbench.rst === 1'b0) begin : cmp
    cyc++;
    // B consumes (T+2) before A's fire of this cycle is queued.
    if (tva === 1'b1) begin
      if (tq.size()==0) lost++;
      else begin
        logic [191:0] t; bit term;
        t=tq.pop_front(); term=tq_term.pop_front(); groups++;
        if (t !== ta) begin tag_bad++; if (tag_bad<=3) $display("W318B tags differ cyc=%0d", cyc); end
        if (term) begin
          logic [31:0] l; bit used;
          l=lq.pop_front(); used=lq_used.pop_front(); live_cmp++;
          if (l !== la) begin live_bad++; if (used) live_used_bad++; if (live_used_bad<=3 && used) $display("W318B live32 differs (used) cyc=%0d", cyc); end
        end
      end
    end
    if (fire_a) begin
      bit term, used;
      fires++;
      term = `W.i_s3_row != 0 && `W.i_s3_row[3:0] == 0;
      used = term && `W.i_mirror === 1'b1 && int'(`W.i_s3_x) == (`W.i_mesel==2'd0 ? 24 : `W.i_mesel==2'd1 ? 48 : 72) + int'(`W.i_mk);
      tq.push_back(`W.o_s3_tags); tq_term.push_back(term);
      if (term) begin lq.push_back(`W.o_live32); lq_used.push_back(used); end
      if (ra !== 1'b1) begin stall++; if (stall<=3) $display("W318B B not ready at an A fire cyc=%0d row=%0d x=%0d", cyc, `W.i_s3_row, `W.i_s3_x); end
    end
    // bottom anchor: raw loads anchors[7] <= map_bottom at BOTTOM/WB_BOTTOM and at the fused-WB row-127 retire.
    // B must show the same value once o_bottom_valid is high (anc_wait = cycles raw would wait).
    begin
      string st; bit ev;
      st = `S.state.name();
      ev = st=="BOTTOM" || st=="WB_BOTTOM" ||
           (`S.row_retire === 1'b1 && `S.row == 127 && `S.fused_wb === 1'b1 && st=="WRITE_ROW" && `S.wb_salvage !== 1'b1);
      if (ev) begin anc_events++; anc_pend = 1; anc_want = `W.o_bottom_ancestor; anc_t0 = cyc; end
      if (anc_pend && bva === 1'b1) begin
        anc_pend = 0; if (cyc-anc_t0 > anc_wait_max) anc_wait_max = cyc-anc_t0; anc_wait += cyc-anc_t0;
        if (aa !== anc_want) begin anc_bad++; if (anc_bad<=3) $display("W318B bottom ancestor differs cyc=%0d A=%0d B=%0d", cyc, anc_want, aa); end
      end
    end
    // pre-edge history where raw reads it: checkpoint_bad (skip, boundary group) and mirror_check_g
    if (`S.checkpoint_skip === 1'b1 && `S.dp_valid === 1'b1 && `S.dp_column === `S.checkpoint_boundary) begin
      f96_use++; if (fa !== `W.o_prev_f96) begin f96_bad_fire++; if (f96_bad_fire<=3) $display("W318B prev_f96 differs at checkpoint_bad cyc=%0d row=%0d A=%0d B=%0d", cyc, `S.dp_row, `W.o_prev_f96, fa); end
    end
    if (`S.mirror_check_g === 1'b1) begin
      mh_use++; if (ha !== `W.o_mhist) begin mh_bad_fire++; if (mh_bad_fire<=3) $display("W318B mhist differs at mirror_check_g cyc=%0d", cyc); end
    end
    // o_busy_next of the previous cycle must equal this cycle's block term
    blk_cond = B.open || B.todo != '0 || B.pipe_busy;
    if (cyc>3 && `W.i_rst !== 1'b1 && `W.i_cancel !== 1'b1 && bna_d !== blk_cond) begin busy_bad++; if (busy_bad<=3) $display("W318B busy_next mismatch cyc=%0d", cyc); end
    bna_d = bna;
    // committed tables
    for (int b=0;b<24;b++) if (va[b] === 1'b1) tpend += wh(b, wa[10*b+:10], xa[8*b+:8]);
    for (int b=0;b<24;b++) if (`W.o_w_valid[b] === 1'b1 && `W.i_w_grant[b] === 1'b1) apend += wh(b, `W.o_w_addr[10*b+:10], `W.o_w_data[8*b+:8]);
  end
  always @(posedge `W.i_clk) if (testbench.rst === 1'b0) begin
    #0;
    if (`W.i_cancel === 1'b1 || `W.i_rst === 1'b1) tpend = 0;
    else if (da === 1'b1) begin tset += tpend; btab.push_back(tpend); tpend = 0; tabs++; end
    if (`W.i_cancel === 1'b1 || `W.i_rst === 1'b1) apend = 0;
    else if (`W.o_table_done === 1'b1) begin atab.push_back(apend); apend = 0; end
  end
  // every A table appears in B's table list, in order; B's extras are tables A lost to a cancel
  final begin
    int j, extra, miss; j=0; extra=0; miss=0;
    foreach (atab[i]) begin
      while (j<btab.size() && btab[j]!=atab[i]) begin j++; extra++; end
      if (j<btab.size()) j++; else miss++;
    end
    extra += btab.size()-j;
    $display("W318BT a_tables=%0d b_tables=%0d a_missing_in_b=%0d b_extra=%0d", atab.size(), btab.size(), miss, extra);
  end
  final $display("W318BS cyc=%0d fires=%0d groups=%0d lost=%0d tag_bad=%0d live_cmp=%0d live_bad=%0d live_used_bad=%0d stall=%0d busy_bad=%0d f96_use=%0d/%0d mhist_use=%0d/%0d anc_events=%0d anc_bad=%0d anc_wait=%0d anc_wait_max=%0d | W318BC tables=%0d tset=%016h",
                 cyc, fires, groups, lost, tag_bad, live_cmp, live_bad, live_used_bad, stall, busy_bad, f96_bad_fire, f96_use, mh_bad_fire, mh_use, anc_events, anc_bad, anc_wait, anc_wait_max, tabs, tset);
endmodule
