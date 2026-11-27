module equiv #(parameter LANE = 0)(
    input i_clk,
    input issue, first_chunk, last_chunk, bottom, correct_prev0,
    input [4:0] last_lane,
    input [2:0] chunk,
    input [207:0] current_px,
    input [191:0] above_px,
    input [374:0] m_tap,
    input [7:0] cz,
    input dummy, checkpoint_restore,
    input [14:0] checkpoint,
    input bt_done, lk_request, right_edge_veto, restart_argmin,
    output match_dp, match_col0, match_halo, match_latency
);
    wire [359:0] m [0:1];
    wire [47:0] dir [0:1];
    wire [14:0] col0 [0:1], right95 [0:1];
    wire [1:0] col0_dir [0:1];
    wire [1:0] valid;
    reg [5:0] issued;
    always @(posedge i_clk) issued <= {issued[4:0], issue};
    assign match_latency = valid == {2{issued[5]}};

    for (genvar arm = 0; arm < 2; arm = arm + 1) begin : pair
        kernel #(.EDGE(arm)) dut (
            .i_clk(i_clk), .issue(issue), .first_chunk(first_chunk), .last_chunk(last_chunk),
            .bottom(bottom), .correct_prev0(correct_prev0), .last_lane(last_lane), .chunk(chunk),
            .current_px(current_px), .above_px(above_px), .m_tap(m_tap), .cz(cz),
            .dummy(dummy), .checkpoint_restore(checkpoint_restore), .checkpoint(checkpoint),
            .bt_done(bt_done), .lk_request(lk_request), .right_edge_veto(right_edge_veto),
            .restart_argmin(restart_argmin), .dp_valid(valid[arm]), .dp_m(m[arm]), .dp_dir(dir[arm]),
            .raw_right95(right95[arm]), .best_m(), .best_col(), .best_dir(),
            .formal_col0(col0[arm]), .formal_col0_dir(col0_dir[arm])
        );
    end

    // The maximum predecessor is 126 rows times 255. Include the missing CU in this bound.
    always @* assume({1'b0, m_tap[14:0]} + (correct_prev0 ? {8'd0, cz} : 16'd0) <= 16'd32130);
    for (genvar lane = 1; lane < 25; lane = lane + 1) begin : g_bound
        always @* assume(m_tap[15*lane +: 15] <= 15'd32130);
    end

    assign match_dp = !valid[0] || (valid[1] &&
        m[0][15*LANE +: 15] == m[1][15*LANE +: 15] &&
        dir[0][2*LANE +: 2] == dir[1][2*LANE +: 2]);
    assign match_col0 = col0[0] == col0[1] && col0_dir[0] == col0_dir[1];
    assign match_halo = right95[0] == right95[1];
endmodule
