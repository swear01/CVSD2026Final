// SCE302 negative control (testbench side only). Plusargs:
//  +SCE302_FAULT_CK=<row> : in the first mirror pass, the column-E record M(row,E) read by the
//                            boundary check is corrupted (+2000) for that check cycle.
//  +SCE302_FAULT_TAG=<row>: first stored L winner at or after <row> (not a band's first row) reads tag+5.
//  +SCE302_NOCHECK        : also mask the boundary-check verdict (shows the fault is harmful).
module sce302_fault;
  `define U3F testbench.u_SCE.u_scan
  int row_ck, row_tag; bit armed, nocheck, done_ck;
  initial begin
    armed = 0; done_ck = 0;
    nocheck = $test$plusargs("SCE302_NOCHECK");
    if ($value$plusargs("SCE302_FAULT_CK=%d", row_ck)) armed = 1; else row_ck = -1;
    if ($value$plusargs("SCE302_FAULT_TAG=%d", row_tag)) armed = 1; else row_tag = -1;
    if (nocheck) force `U3F.mirror_bad_dp = 1'b0;
  end
  logic [14:0] v; logic [7:0] t;
  always @(negedge `U3F.i_clk) begin
    if (armed && !done_ck && `U3F.mirror_check_g === 1'b1 && `U3F.checkpoint_mirror === 1'b1) begin
      if (int'(`U3F.dp_row) == row_ck) begin
        v = `U3F.mirror_ck_m + 15'd2000;
        force `U3F.mirror_ck_m = v;
        $display("K302FAULT ck width=%0d row=%0d", `U3F.width, row_ck);
        @(negedge `U3F.i_clk); release `U3F.mirror_ck_m; done_ck = 1;
      end else if (row_tag >= 0 && int'(`U3F.dp_row) >= row_tag && `U3F.mirror_ck_dir == 2'd1 &&
                   `U3F.dp_row[3:0] != 4'd1 && `U3F.mirror_bad_dp === 1'b0) begin
        t = `U3F.mirror_ck_tag + 8'd5;
        force `U3F.mirror_ck_tag = t;
        $display("K302FAULT tag width=%0d row=%0d", `U3F.width, `U3F.dp_row);
        @(negedge `U3F.i_clk); release `U3F.mirror_ck_tag; done_ck = 1;
      end
    end
  end
endmodule
