module sub_tb;
  logic clk=0;
  sce255_compact63_query #(.CHAIN(1)) u(.i_clk(clk),.i_rst(1'b1),.i_cancel(1'b0),.i_query_valid(1'b0),.o_query_ready(),
    .i_query_col(8'd0),.i_width(8'd0),.i_query_band(3'd0),.i_rank_base(8'd0),.o_m_valid(),.o_m_addr(),.i_m_grant(24'd0),
    .i_q_valid(24'd0),.i_q_addr(240'd0),.i_q_data(192'd0),.o_result_valid(),.o_ancestor(),.i_result_ready(1'b1),.o_quiescent(),.o_response_band());
  initial begin
    int bad=0, maxpop=0, pgcnt[7], fdcnt[4];
    for (int c=0;c<256;c++) for (int w=0;w<256;w++) begin
      logic [62:0] m, win; logic [4:0] f, fw; int np, nf;
      m=u.query_mask(8'(c),8'(w)); f=u.first_of(8'(c)); fw=u.fw_of(f); win='0;
      for (int i=0;i<6;i++) if (2*f+i<48) win[2*f+i]=1;
      for (int i=0;i<3;i++) if (48+fw+i<63) win[48+fw+i]=1;
      if ((m & ~win)!=0) begin bad++; if (bad<5) $display("OUT c=%0d w=%0d m=%h win=%h",c,w,m,win); end
      np=$countones(m[47:0]); nf=$countones(m[62:48]); pgcnt[np]++; fdcnt[nf]++;
    end
    $display("SUB bad=%0d", bad); $display("pages %p fields %p", pgcnt, fdcnt); $finish;
  end
endmodule
