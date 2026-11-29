// SCE309 negative controls (testbench-side forces only). All act inside a merged mirror pass.
//  +SCE309_FAULT_WRAP=<row> : at the first word-0 Q of a merged pass for a row >= <row> whose logical
//                             pixel 0 differs from the next stored byte, shift the visible map by one
//                             (a cut "removed" pixel 0) -> mirror_bad_wrap must fire and veto.
//  +SCE309_NOCHECK          : mask mirror_bad_wrap (shows the WRAP fault is harmful).
//  +SCE309_FAULT_LANE=<row> : corrupt (xor 0x55) the wrap pixel W-1 in every merged Q of rows >= <row>
//                             of that pass (liveness: the merged last-word lane is consumed; no check
//                             covers raw pixel data, so a surviving pass must FAIL).
//  +SCE309_ALLROWS          : WRAP repeats on every row >= <row> of that pass (harm control with NOCHECK).
//  +SCE309_WIDTH=<w>        : only arm in the pass of width <w> (default: first merged pass).
module sce309_fault;
  `define U9 testbench.u_SCE.u_scan
  int row_w, row_l, wsel; bit armw, arml, done, lane_on, allrows; int wrow;
  initial begin
    done = 0; lane_on = 0; allrows = $test$plusargs("SCE309_ALLROWS"); wrow = -1;
    if (!$value$plusargs("SCE309_WIDTH=%d", wsel)) wsel = -1;
    armw = $value$plusargs("SCE309_FAULT_WRAP=%d", row_w);
    arml = $value$plusargs("SCE309_FAULT_LANE=%d", row_l);
    if ($test$plusargs("SCE309_NOCHECK")) force `U9.mirror_bad_wrap = 1'b0;
  end
  logic [191:0] v; int s; bit sl;
  always @(negedge `U9.i_clk) begin
    if (!done && `U9.mirror_merge === 1'b1 && `U9.forward_scan === 1'b1 && `U9.retry_drain == 0 &&
        `U9.raw_q_valid[0] === 1'b1 && (wsel < 0 || int'(`U9.width) == wsel)) begin
      if (armw && `U9.pixel_word == 0 && int'(`U9.pixel_row) >= row_w && int'(`U9.pixel_row) > wrow) begin
        for (int b = 0; b < 3; b++)
          if (!done && `U9.visible_lane[b] == 8'd0 && `U9.raw_q_data[8*b+:8] != `U9.raw_q_data[8*(b+1)+:8]) begin
            done = !allrows || `U9.pixel_row == 127; wrow = int'(`U9.pixel_row);
            $display("K309FAULT wrap width=%0d row=%0d lane=%0d", `U9.width, `U9.pixel_row, b);
            case (b)
              0: begin force `U9.visible_lane[0] = 8'hff; force `U9.visible_lane[1] = 8'd0; end
              1: begin force `U9.visible_lane[1] = 8'hff; force `U9.visible_lane[2] = 8'd0; end
              2: begin force `U9.visible_lane[2] = 8'hff; force `U9.visible_lane[3] = 8'd0; end
            endcase
            #1 $display("K309FAULT bad_wrap=%0d", `U9.mirror_bad_wrap);
            @(negedge `U9.i_clk);
            release `U9.visible_lane[0]; release `U9.visible_lane[1]; release `U9.visible_lane[2]; release `U9.visible_lane[3];
          end
      end else if (arml && `U9.pixel_word == `U9.mirror_word[2:0] && int'(`U9.pixel_row) >= row_l) begin
        s = int'(`U9.wb_wrap_stored) % 24;
        if (lane_on && int'(`U9.pixel_row) == 127) done = 1;
        lane_on = 1;
        v = `U9.raw_q_data; v[8*s+:8] = v[8*s+:8] ^ 8'h55;
        $display("K309FAULT lane width=%0d row=%0d lane=%0d split=%0d tag=%0h", `U9.width, `U9.pixel_row, s,
                 `U9.mirror_split, `U9.raw_q_tag[10*s+:10]);
        force `U9.raw_q_data = v;
        sl = `U9.pixel_slot;
        @(negedge `U9.i_clk); release `U9.raw_q_data;
        // Liveness probe: the corrupted merged lane is now the wrap pixel W-1 that x=0 reads.
        $display("K309LANE width=%0d pix=%02h want=%02h %s", `U9.width, `U9.pixels[sl][`U9.width-1], v[8*s+:8],
                 `U9.pixels[sl][`U9.width-1] == v[8*s+:8] ? "LIVE" : "DEAD");
      end
    end
  end
endmodule
