module feedback_tb;
    reg i_clk = 0;
    always #5 i_clk = !i_clk;

    reg i_rst_n = 0;
    reg [1:0] i_valid = 0;
    reg i_join = 0;
    reg [191:0] i_left, i_right, i_upper;
    reg [71:0] i_pred_valid;
    reg [7:0] i_width;
    reg [3:0] i_shift, i_source;
    reg [311:0] i_prev;
    reg [51:0] i_halo;
    wire [1:0] o_valid;
    wire o_join;
    wire [311:0] o_cost, o_frontier;
    wire [47:0] o_parent;
    wire [11:0] o_parent_bits;

    as07_feedback dut (.*);

    wire [191:0] prepared_q, prepared_l, prepared_r;
    for (genvar group = 0; group < 2; group = group + 1) begin : g_probe_group
        for (genvar lane = 0; lane < 12; lane = lane + 1) begin : g_probe_lane
            localparam X = 8 * (12 * group + lane);
            assign prepared_q[X+:8] = dut.g_half[group].g_lane[lane].q;
            assign prepared_l[X+:8] = dut.g_half[group].g_lane[lane].wl;
            assign prepared_r[X+:8] = dut.g_half[group].g_lane[lane].wr;
        end
    end

    localparam TOTAL = 8480;
    reg [311:0] arena [0:TOTAL-1];
    reg arena_ready [0:TOTAL-1];
    reg [1:0] want_valid [0:2];
    reg want_join [0:2];
    reg [311:0] want_cost [0:2], want_frontier [0:2];
    reg [47:0] want_parent [0:2];
    reg [11:0] want_bits [0:2];
    reg [7:0] want_width [0:2];
    integer want_id_0 [0:2], want_id_1 [0:2];

    integer fd, fields, cycle, returned;
    integer old_0, old_1, id_0, id_1;
    reg [311:0] expected_cost, expected_frontier;
    reg [47:0] expected_parent;
    reg [11:0] expected_bits;
    reg [575:0] expected_weights;
    reg [4095:0] vectors;
    reg [16383:0] line;

    task check_part;
        input integer id;
        input [3:0] width;
        input [311:0] got_cost, ref_cost, got_frontier, ref_frontier;
        input [47:0] got_parent, ref_parent;
        input [11:0] got_bits, ref_bits;
        begin
            if (id < 0 || id >= TOTAL || arena_ready[id])
                $fatal(1, "invalid transaction cycle=%0d id=%0d", cycle, id);
            if (got_cost !== ref_cost || got_frontier !== ref_frontier ||
                got_parent !== ref_parent || got_bits !== ref_bits)
                $fatal(1, "cycle=%0d id=%0d cost=%h expected=%h frontier=%h expected=%h parent=%h/%0d expected=%h/%0d",
                       cycle, id, got_cost, ref_cost, got_frontier, ref_frontier,
                       got_parent, got_bits, ref_parent, ref_bits);
            // A later arena read expands the packed result from the registered boundary.
            for (integer lane = 0; lane < 24; lane = lane + 1)
                arena[id][13*lane+:13] = 13'(got_frontier >> (lane * width)) & (13'h1fff >> (13 - width));
            arena_ready[id] = 1;
            returned = returned + 1;
        end
    endtask

    task check_weights;
        input integer group, id;
        integer base, limit, offset;
        reg [575:0] got, expected;
        begin
            base = 12 * group;
            limit = i_join ? 24 : base + 12;
            got = 0;
            expected = i_join ? expected_weights : 576'(expected_weights[288*group+:288]);
            offset = 0;
            for (integer lane = base; lane < limit; lane = lane + 1) begin
                if (|i_pred_valid[3*lane+:3]) begin
                    got[offset+:8] = prepared_q[8*lane+:8];
                    offset = offset + 8;
                    if (i_pred_valid[3*lane+1]) begin
                        got[offset+:8] = prepared_l[8*lane+:8];
                        offset = offset + 8;
                    end
                    if (i_pred_valid[3*lane+2]) begin
                        got[offset+:8] = prepared_r[8*lane+:8];
                        offset = offset + 8;
                    end
                end
            end
            if (got !== expected)
                $fatal(1, "weight preparation cycle=%0d id=%0d got=%h expected=%h", cycle, id, got, expected);
        end
    endtask

    initial begin
        if (!$value$plusargs("vectors=%s", vectors))
            $fatal(1, "supply +vectors=/path/to/vectors");
        fd = $fopen(vectors, "r");
        if (!fd) $fatal(1, "cannot open %s", vectors);
        for (integer row = 0; row < TOTAL; row = row + 1) arena_ready[row] = 0;
        for (integer stage = 0; stage < 3; stage = stage + 1) want_valid[stage] = 0;
        cycle = 0;
        returned = 0;
        repeat (2) @(posedge i_clk);

        begin : read_vectors
            forever begin
                @(negedge i_clk);
                i_rst_n = 1;
                if (!$fgets(line, fd)) disable read_vectors;
                fields = $sscanf(line, "%h %h %h %h %h %h %h %h %h %h %h %d %d %d %d %h %h %h %h %h",
                    i_valid, i_join, i_left, i_right, i_upper, i_pred_valid,
                    i_width, i_shift, i_source, i_prev, i_halo, old_0, old_1,
                    id_0, id_1, expected_cost, expected_frontier, expected_parent, expected_bits, expected_weights);
                if (fields != 20) $fatal(1, "bad vector at cycle %0d", cycle);

                if (old_0 >= 0) begin
                    if (!arena_ready[old_0]) $fatal(1, "unavailable frontier id=%0d", old_0);
                    if (i_join) i_prev = arena[old_0];
                    else begin
                        i_prev[155:0] = arena[old_0][155:0];
                        i_halo[25:0] = arena[old_0][181:156];
                    end
                end
                if (old_1 >= 0) begin
                    if (!arena_ready[old_1]) $fatal(1, "unavailable frontier id=%0d", old_1);
                    i_prev[311:156] = arena[old_1][155:0];
                    i_halo[51:26] = arena[old_1][181:156];
                end

                @(posedge i_clk);
                #1;
                if (i_valid[0]) check_weights(0, id_0);
                if (i_valid[1] && !i_join) check_weights(1, id_1);
                if (o_valid !== want_valid[2] || (o_valid != 0 && o_join !== want_join[2]))
                    $fatal(1, "output edge mismatch cycle=%0d id=%0d/%0d valid=%b expected=%b join=%b expected=%b",
                           cycle, want_id_0[2], want_id_1[2], o_valid, want_valid[2], o_join, want_join[2]);
                if (o_valid != 0 && o_join) begin
                    check_part(want_id_0[2], want_width[2][3:0],
                               o_cost, want_cost[2], o_frontier, want_frontier[2],
                               o_parent, want_parent[2], o_parent_bits, want_bits[2]);
                end else begin
                    for (integer group = 0; group < 2; group = group + 1)
                        if (o_valid[group])
                            check_part(group ? want_id_1[2] : want_id_0[2], want_width[2][4*group+:4],
                                       o_cost[156*group+:156], want_cost[2][156*group+:156],
                                       o_frontier[156*group+:156], want_frontier[2][156*group+:156],
                                       o_parent[24*group+:24], want_parent[2][24*group+:24],
                                       o_parent_bits[6*group+:6], want_bits[2][6*group+:6]);
                end
                for (integer stage = 2; stage > 0; stage = stage - 1) begin
                    want_valid[stage] = want_valid[stage-1];
                    want_join[stage] = want_join[stage-1];
                    want_id_0[stage] = want_id_0[stage-1];
                    want_id_1[stage] = want_id_1[stage-1];
                    want_cost[stage] = want_cost[stage-1];
                    want_frontier[stage] = want_frontier[stage-1];
                    want_parent[stage] = want_parent[stage-1];
                    want_bits[stage] = want_bits[stage-1];
                    want_width[stage] = want_width[stage-1];
                end
                want_valid[0] = i_valid;
                want_join[0] = i_join;
                want_id_0[0] = id_0;
                want_id_1[0] = id_1;
                want_cost[0] = expected_cost;
                want_frontier[0] = expected_frontier;
                want_parent[0] = expected_parent;
                want_bits[0] = expected_bits;
                want_width[0] = i_width;
                cycle = cycle + 1;
            end
        end

        $fclose(fd);
        if (returned != TOTAL) $fatal(1, "expected %0d completions, got %0d", TOTAL, returned);
        $display("PASS AS-07 cycles=%0d rows=%0d public=7968 stress=512", cycle, returned);
        $finish;
    end
endmodule
