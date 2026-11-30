module exh_tb;
  // pull the two functions out of the module by binding a tiny instance? use hierarchical function calls on an instance
  logic clk=0;
  sce255_compact63_query #(.CHAIN(1)) u(.i_clk(clk),.i_rst(1'b1),.i_cancel(1'b0),.i_query_valid(1'b0),.o_query_ready(),
    .i_query_col(8'd0),.i_width(8'd0),.i_query_band(3'd0),.i_rank_base(8'd0),.o_m_valid(),.o_m_addr(),.i_m_grant(24'd0),
    .i_q_valid(24'd0),.i_q_addr(240'd0),.i_q_data(192'd0),.o_result_valid(),.o_ancestor(),.i_result_ready(1'b1),.o_quiescent(),.o_response_band());
  initial begin
    int bad=0;
    for (int c=0;c<256;c++) for (int w=0;w<256;w++)
      if (u.query_mask(8'(c),8'(w))!==u.query_mask_fast(8'(c),8'(w))) begin bad++; if (bad<5) $display("DIFF c=%0d w=%0d %h %h",c,w,u.query_mask(8'(c),8'(w)),u.query_mask_fast(8'(c),8'(w))); end
    $display("EXH bad=%0d of 65536",bad); $finish;
  end
endmodule
