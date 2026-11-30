module rel_tb;
  logic clk=0;
  sce255_compact63_query #(.CHAIN(1)) u(.i_clk(clk),.i_rst(1'b1),.i_cancel(1'b0),.i_query_valid(1'b0),.o_query_ready(),
    .i_query_col(8'd0),.i_width(8'd0),.i_query_band(3'd0),.i_rank_base(8'd0),.o_m_valid(),.o_m_addr(),.i_m_grant(24'd0),
    .i_q_valid(24'd0),.i_q_addr(240'd0),.i_q_data(192'd0),.o_result_valid(),.o_ancestor(),.i_result_ready(1'b1),.o_quiescent(),.o_response_band());
  initial begin
    int bad=0;
    for (int c=0;c<256;c++) for (int w=0;w<256;w++) begin
      logic [62:0] m; logic [4:0] f, fw; logic [8:0] ref_, got; int k;
      m=u.query_mask(8'(c),8'(w)); f=u.first_of(8'(c)); fw=u.fw_of(f);
      for (int i=0;i<9;i++) begin k=i<6 ? 2*f+i : 48+fw+i-6; ref_[i]=(i<6 ? k<48 : k<63) ? m[k] : 1'b0; end
      got=u.rel_mask(8'(c),8'(w));
      if (got!==ref_) begin bad++; if (bad<6) $display("DIFF c=%0d w=%0d ref=%b got=%b",c,w,ref_,got); end
    end
    $display("REL bad=%0d",bad); $finish;
  end
endmodule
