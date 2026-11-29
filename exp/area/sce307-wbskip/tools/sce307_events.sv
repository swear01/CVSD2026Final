// SCE307 observation only (drives nothing): SCE302 seam/RAW-write/pass records plus WB-skip events.
//  K302T width y x            committed seam coordinate
//  K302W width cyc bank addr data   RAW write command (cycle relative to the previous cut retire)
//  K307F width cycle skip wide salvage   fused WB pass retire (skip=1: WB-skip)
//  K307V width cycle row      WB-skip check failed -> salvage begins
module sce307_events;
  `define U302 testbench.u_SCE.u_scan
  wire clk = `U302.i_clk;
  int cycle, start, nwbs, nsalv, nfused;
  bit fsk, fsv;
  initial begin nwbs=0; nsalv=0; nfused=0; end
  always @(posedge clk) begin
    if (`U302.i_rst) begin cycle <= 0; start <= 0; fsk=0; fsv=0; end
    else begin
      cycle <= cycle + 1;
      if (`U302.cut_retire) start <= cycle + 1;
      if (`U302.state==12 && `U302.map_result && `U302.map_index==0)
        $display("K302T %0d 0 %0d", `U302.width, `U302.map_answer);
      for (int u=0;u<2;u++)
        if (`U302.g4_result_valid[u])
          for (int j=0;j<4;j++)
            if (j<int'(`U302.g4_result_count[3*u+:3]))
              $display("K302T %0d %0d %0d", `U302.width, int'(`U302.g4_result_y[7*u+:7])-j, `U302.g4_result_x[32*u+8*j+:8]);
      for (int b=0;b<24;b++)
        if (`U302.o_bank_valid[b] && `U302.o_bank_write[b] && `U302.raw_p_valid[b])
          $display("K302W %0d %0d %0d %0d %02h", `U302.width, cycle-start, b, `U302.o_bank_addr[10*b+:10], `U302.o_bank_data[8*b+:8]);
      if (`U302.checkpoint_restart)
        $display("K302X %0d %0d mirror=%0d dp=%0d wrap=%0d row=%0d", `U302.width, cycle, `U302.checkpoint_mirror, `U302.mirror_bad_dp, `U302.mirror_bad_wrap, `U302.dp_row);
      if (`U302.cut_retire)
        $display("K302P %0d %0d skip=%0d mirror=%0d emirror=%0d E=%0d wide=%0d", `U302.width, cycle, `U302.checkpoint_skip, `U302.checkpoint_mirror, `U302.epoch_mirror, `U302.mirror_e, `U302.checkpoint_wide);
`ifdef SCE307
      if (`U302.salvage_begin) begin
        nsalv++; $display("K307V %0d %0d row=%0d", `U302.width, cycle, `U302.dp_row);
      end
      if (`U302.epoch_wb_retire) begin
        nfused++; if (`U302.checkpoint_skip) nwbs++;
        $display("K307F %0d %0d skip=%0d wide=%0d salvage=%0d", `U302.width, cycle, `U302.checkpoint_skip, `U302.checkpoint_wide, `U302.wb_salvage);
      end
`endif
    end
  end
`ifdef SCE307
  final $display("K307SUM fused=%0d wbskip=%0d salvage=%0d", nfused, nwbs, nsalv);
`endif
endmodule
