// SCE307 negative controls (testbench-side forces only). Plusargs:
//  +SCE307_FAULT_CK=<row> : in the first WB-skip (fused) pass, the stored checkpoint cost read by the
//                           live check at <row> is corrupted (+2000) for that check cycle -> must salvage.
//  +SCE307_PERM           : admit WB-skip without the "proven" term (fresh epochs after restarts).
//  +SCE307_NOCHECK        : ignore the live check in fused passes (salvage never begins).
module sce307_fault;
  `define U7F testbench.u_SCE.u_scan
  int row_ck; bit armed, done_ck;
  initial begin
    done_ck = 0;
    armed = $value$plusargs("SCE307_FAULT_CK=%d", row_ck);
    if ($test$plusargs("SCE307_PERM")) force `U7F.wb_skip_proven = 1'b1;
    if ($test$plusargs("SCE307_NOCHECK")) force `U7F.salvage_begin = 1'b0;
  end
  logic [15:0] v;
  always @(negedge `U7F.i_clk) begin
    if (armed && !done_ck && `U7F.fused_wb === 1'b1 && `U7F.checkpoint_skip === 1'b1 &&
        `U7F.dp_valid === 1'b1 && `U7F.dp_column == `U7F.checkpoint_boundary && int'(`U7F.dp_row) == row_ck) begin
      v = `U7F.checkpoint_row_ck + 16'd4000;
      force `U7F.checkpoint_row_ck = v;
      $display("K307FAULT ck width=%0d row=%0d", `U7F.width, row_ck);
      @(negedge `U7F.i_clk); release `U7F.checkpoint_row_ck; done_ck = 1;
    end
  end
endmodule
