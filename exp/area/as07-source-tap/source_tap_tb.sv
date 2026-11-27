module source_tap_tb;
    reg clk = 0;
    always #5 clk = ~clk;

    reg reset_n = 0, join_mode = 0;
    reg [1:0] valid = 0;
    reg [3:0] source = 0, shift = 0;
    reg [311:0] next_frontier = 0, next_prev = 0;
    reg [51:0] next_halo = 0;
    reg [191:0] left = 0, right = 0, upper = 0;
    reg [71:0] pred = 0;

    reg launch_reset_n, launch_join;
    reg [1:0] launch_valid, prep_valid;
    reg [3:0] launch_source, launch_shift;
    reg [311:0] frontier, prev;
    reg [51:0] halo;
    reg [1:0] a_valid[0:1];
    reg [13:0] a_u[0:1][0:23], a_l[0:1][0:23], a_r[0:1][0:23];
    reg [41:0] expected[0:23];
    reg [1:0] expected_valid;
    wire [363:0] aligned[0:1];
    wire [191:0] wl, wr;

    always @(posedge clk) begin
        launch_reset_n <= reset_n;
        launch_valid <= valid;
        launch_source <= source;
        launch_shift <= shift;
        launch_join <= join_mode;
        // The prior row and external taps change at the selector capture edge.
        frontier <= next_frontier;
        for (integer g=0; g<2; g=g+1)
            if (launch_valid[g] && launch_source[2*g+:2] == 0) begin
                prev[156*g+:156] <= next_prev[156*g+:156];
                halo[26*g+:26] <= next_halo[26*g+:26];
            end
        prep_valid <= launch_reset_n ? launch_valid : 2'b0;
    end

    for (genvar f=0; f<2; f=f+1) begin : g_arm
        as07_source_tap #(.EARLY(f)) u_tap (
            clk, launch_join, launch_source, launch_shift,
            frontier, prev, halo, aligned[f]
        );
        always @(posedge clk)
            a_valid[f] <= launch_reset_n ? prep_valid : 2'b0;

        for (genvar l=0; l<24; l=l+1) begin : g_lane
            localparam G = l / 12;
            localparam X = 14*G + l%12;
            always @(posedge clk)
                if (prep_valid[G]) begin
                    a_u[f][l] <= {1'b0,aligned[f][13*(X+1)+:13]};
                    a_l[f][l] <= {1'b0,aligned[f][13*X+:13]} + {6'b0,wl[8*l+:8]};
                    a_r[f][l] <= {1'b0,aligned[f][13*(X+2)+:13]} + {6'b0,wr[8*l+:8]};
                end
        end
    end

    for (genvar l=0; l<24; l=l+1) begin : g_weights
        as07_weight u_weight (
            clk, launch_valid[l/12], pred[3*l+:3],
            left[8*l+:8], right[8*l+:8], upper[8*l+:8], ,
            wl[8*l+:8], wr[8*l+:8]
        );
    end

    reg check = 0;
    always @(posedge clk) begin
        if (check) begin
            if (aligned[0] !== aligned[1]) $fatal(1, "tap mismatch at %0t", $time);
            expected_valid = launch_reset_n ? prep_valid : 2'b0;
            for (integer l=0; l<24; l=l+1) begin
                if (prep_valid[l/12]) begin
                    expected[l][13:0] = {1'b0,aligned[0][13*(14*(l/12)+l%12+1)+:13]};
                    expected[l][27:14] = {1'b0,aligned[0][13*(14*(l/12)+l%12)+:13]} + {6'b0,wl[8*l+:8]};
                    expected[l][41:28] = {1'b0,aligned[0][13*(14*(l/12)+l%12+2)+:13]} + {6'b0,wr[8*l+:8]};
                end else expected[l] = {a_r[0][l],a_l[0][l],a_u[0][l]};
            end
            #1;
            for (integer f=0; f<2; f=f+1) begin
                if (a_valid[f] !== expected_valid)
                    $fatal(1, "valid mismatch arm=%0d time=%0t", f, $time);
                for (integer l=0; l<24; l=l+1)
                    if ({a_r[f][l],a_l[f][l],a_u[f][l]} !== expected[l])
                        $fatal(1, "candidate mismatch arm=%0d lane=%0d time=%0t", f, l, $time);
            end
        end
    end

    reg [31:0] rng = 32'h1717c023;
    function automatic [31:0] next_random;
        begin
            rng = rng ^ (rng << 13);
            rng = rng ^ (rng >> 17);
            rng = rng ^ (rng << 5);
            next_random = rng;
        end
    endfunction

    task automatic data;
        for (integer l=0; l<24; l=l+1) begin
            next_frontier[13*l+:13] = 13'(next_random());
            next_prev[13*l+:13] = 13'(next_random());
            left[8*l+:8] = 8'(next_random());
            right[8*l+:8] = 8'(next_random());
            upper[8*l+:8] = 8'(next_random());
            pred[3*l+:3] = 3'(next_random());
            if (l<4) next_halo[13*l+:13] = 13'(next_random());
        end
    endtask

    initial begin
        // Initialize both external halves and enabled weight bytes before comparing all bits.
        repeat (2) @(negedge clk);
        reset_n = 1;
        valid = 2'b11;
        pred = {72{1'b1}};
        repeat (4) @(negedge clk);
        check = 1;
        for (integer code=0; code<512; code=code+1) begin
            {join_mode,source,shift} = 9'(code);
            data();
            @(negedge clk);
        end
        for (integer code=0; code<512; code=code+1) begin
            {valid,join_mode,source,shift} = 11'(next_random());
            reset_n = code % 31 != 0;
            data();
            @(negedge clk);
        end
        repeat (3) @(negedge clk);
        $display("PASS SCE-23 tap miter: 512 complete control tuples, 512 reset/bubble/data cases, all 24 U/L/R registers");
        $finish;
    end
endmodule
