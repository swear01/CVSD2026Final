    wire [1:0] a_valid;
    wire a_join;
    wire [311:0] a_cost, a_frontier;
    wire [47:0] a_parent;
    wire [11:0] a_parent_bits;
    as07_feedback_baseline a (
        .o_valid(a_valid), .o_join(a_join), .o_cost(a_cost), .o_frontier(a_frontier),
        .o_parent(a_parent), .o_parent_bits(a_parent_bits), .*
    );

    always @(posedge i_clk) begin
        #1;
        if (i_rst_n &&
            {o_valid,o_join,o_cost,o_frontier,o_parent,o_parent_bits} !==
            {a_valid,a_join,a_cost,a_frontier,a_parent,a_parent_bits})
            $fatal(1, "A/B output mismatch cycle=%0d", cycle);
    end

    for (genvar group = 0; group < 2; group = group + 1) begin : g_parity_group
        for (genvar lane = 0; lane < 12; lane = lane + 1) begin : g_parity_lane
            localparam X = 12 * group + lane;
            wire [2:0] val = a.g_half[group].g_lane[lane].u_dp.a_pred;
            wire [13:0] u = a.g_half[group].g_lane[lane].u_dp.a_u;
            wire [13:0] l = a.g_half[group].g_lane[lane].u_dp.a_l;
            wire [13:0] r = a.g_half[group].g_lane[lane].u_dp.a_r;
            integer cells = 0, ties = 0, invalid_up = 0, fallback = 0;
            reg expected_up;
            always @(posedge i_clk) begin
                if (i_rst_n && a.w_valid[group]) begin
                    expected_up = a.g_half[group].aligned[lane][0];
                    #1;
                    if (val !== dut.g_half[group].g_lane[lane].u_dp.a_pred ||
                        u !== dut.g_half[group].g_lane[lane].u_dp.a_u ||
                        expected_up !== dut.g_half[group].captured_up0[lane] ||
                        a.g_half[group].g_lane[lane].u_dp.a_q !==
                            dut.g_half[group].g_lane[lane].u_dp.a_q ||
                        (val[1] && l !== dut.g_half[group].g_lane[lane].u_dp.a_l) ||
                        (val[2] && r !== dut.g_half[group].g_lane[lane].u_dp.a_r))
                        $fatal(1, "e+1 parity/candidate mismatch cycle=%0d group=%0d lane=%0d", cycle, group, lane);
                    if (|val) cells = cells + 1;
                    if (!val[0] && |val[2:1]) invalid_up = invalid_up + 1;
                    if (lane != 0 && lane != 11 && !val[1] && val[2]) fallback = fallback + 1;
                    if ((val[0] && val[1] && u == l && (!val[2] || u <= r)) ||
                        (val[0] && val[2] && u == r && (!val[1] || u <= l)) ||
                        (val[1] && val[2] && l == r && (!val[0] || l <= u)))
                        ties = ties + 1;
                end
            end

            if (lane != 0 && lane != 11) begin : g_t
                reg expected_t;
                always @(posedge i_clk) begin
                    if (i_rst_n && a.w_valid[group]) begin
                        expected_t = a.w_pred[3*X+1] ? a.g_half[group].g_lane[lane].wl[0] :
                            a.g_half[group].g_lane[lane].wr[0] ^ a.g_half[group].g_lane[lane].q[0];
                        #1;
                        if (expected_t !== dut.g_half[group].g_lane[lane].u_dp.g_shared_lsb.t)
                            $fatal(1, "e+1 t mismatch cycle=%0d group=%0d lane=%0d", cycle, group, lane);
                    end
                end
            end

            always @(posedge i_clk) begin
                if (i_rst_n && a.a_valid[group]) begin
                    #1;
                    if (a.g_half[group].g_lane[lane].u_dp.best !== dut.g_half[group].g_lane[lane].u_dp.best ||
                        a.g_half[group].g_lane[lane].u_dp.b_q !== dut.g_half[group].g_lane[lane].u_dp.b_q ||
                        a.g_half[group].g_lane[lane].u_dp.digit !== dut.g_half[group].g_lane[lane].u_dp.digit ||
                        a.g_half[group].g_lane[lane].u_dp.field_width !==
                            dut.g_half[group].g_lane[lane].u_dp.field_width)
                        $fatal(1, "e+2 selector mismatch cycle=%0d group=%0d lane=%0d", cycle, group, lane);
                end
            end

            final $display("C10 counts group=%0d lane=%0d cells=%0d minima_ties=%0d invalid_up=%0d t_fallback=%0d",
                           group, lane, cells, ties, invalid_up, fallback);
        end
    end
