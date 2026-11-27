module sce79_forward_dp_tb;
    reg clk = 0;
    always #5 clk = !clk;
    reg rst, start, raw_valid, parent_ready;
    reg [7:0] width;
    reg [191:0] pixels;
    reg [23:0] keep;
    wire raw_ready, parent_valid, done;
    wire [6:0] parent_y;
    wire [2:0] parent_k;
    wire [47:0] parents;
    wire [7:0] bottom;

    sce79_forward_dp dut (
        .i_clk(clk), .i_rst(rst), .i_start(start), .i_width(width),
        .i_raw_valid(raw_valid), .i_raw_pixels(pixels), .i_keep(keep), .o_raw_ready(raw_ready),
        .i_parent_ready(parent_ready), .o_parent_valid(parent_valid), .o_parent_y(parent_y),
        .o_parent_k(parent_k), .o_parents(parents), .o_done(done), .o_bottom(bottom)
    );

    string path;
    reg [191:0] input_groups [0:1023];
    reg [23:0] input_masks [0:1023];
    reg [47:0] expected [0:1023];
    reg [1023:0] seen;
    reg stress, beat_held;
    integer fd, nepoch, epoch, y, k, w, min_x, per_row, i, rv, n, ndone, edge_index, parent_idx;
    integer total_cycles = 0;
    integer max_c = 0, max_p = 0, max_overhead = 0;
    integer tail_stall = 0;

    initial begin
        rst = 1;
        start = 0;
        raw_valid = 0;
        parent_ready = 0;
        stress = $test$plusargs("stress");
        if (!$value$plusargs("vectors=%s", path))
            $fatal(1, "missing +vectors");
        fd = $fopen(path, "r");
        if (!fd || $fscanf(fd, "%d", nepoch) != 1)
            $fatal(1, "bad input vectors %s", path);
        repeat (3) @(negedge clk);
        rst = 0;
        if (stress) begin
            // Abort a frame with blocked parent outputs and in-flight chunks.
            width = 188;
            start = 1;
            @(negedge clk);
            start = 0;
            raw_valid = 1;
            keep = '1;
            pixels = '0;
            repeat (10) @(negedge clk);
            if (!parent_valid)
                $fatal(1, "reset probe missing a pending parent");
            rst = 1;
            @(negedge clk);
            if (raw_ready || parent_valid || done)
                $fatal(1, "reset left transaction state live");
            rst = 0;
            raw_valid = 0;
        end
        for (epoch = 0; epoch < nepoch; epoch = epoch + 1) begin
            rv = $fscanf(fd, "%d %d", w, min_x);
            if (rv != 2)
                $fatal(1, "bad epoch header %0d", epoch);
            per_row = (w + 23) / 24;
            for (i = 0; i < 1024; i = i + 1)
                if ($fscanf(fd, "%h %h", input_masks[i], input_groups[i]) != 2)
                    $fatal(1, "bad epoch input %0d %0d", epoch, i);
            for (y = 0; y < 128; y = y + 1)
                for (k = 0; k < per_row; k = k + 1)
                    if ($fscanf(fd, "%h", expected[8*y+k]) != 1)
                        $fatal(1, "bad epoch expected %0d %0d %0d", epoch, y, k);
            width = w;
            start = 1;
            @(negedge clk);
            start = 0;
            n = 0;
            ndone = 0;
            seen = '0;
            edge_index = 0;
            tail_stall = 0;
            beat_held = 0;
            while (!done) begin
                raw_valid = n < 1024 && (beat_held || !stress || edge_index % 23 < 21);
                if (!beat_held && stress && w == 168 && n == 1023 && tail_stall < 24) begin
                    raw_valid = 0;
                    tail_stall = tail_stall + 1;
                end
                if (n < 1024) begin
                    pixels = input_groups[n];
                    keep = input_masks[n];
                end
                parent_ready = !stress || (edge_index % 29 > 7 && edge_index % 19 != 2);
                @(posedge clk);
                if (!stress && raw_valid && !raw_ready)
                    $fatal(1, "unstalled input rejected epoch=%0d group=%0d cycle=%0d", epoch, n, edge_index);
                beat_held = raw_valid && !raw_ready;
                if (raw_valid && raw_ready)
                    n = n + 1;
                if (parent_valid && parent_ready) begin
                    parent_idx = {parent_y, parent_k};
                    if (parent_k >= per_row || seen[parent_idx] ||
                        parents !== expected[parent_idx])
                        $fatal(1, "first parent diff epoch=%0d cycle=%0d row=%0d group=%0d got=%h expected=%h",
                               epoch, edge_index, parent_y, parent_k, parents, expected[parent_idx]);
                    seen[parent_idx] = 1;
                    ndone = ndone + 1;
                end
                if (dut.c_count > max_c) max_c = dut.c_count;
                if (dut.p_count > max_p) max_p = dut.p_count;
                edge_index = edge_index + 1;
                if (edge_index > 8192)
                    $fatal(1, "forward timeout at epoch=%0d inputs=%0d parents=%0d", epoch, n, ndone);
                @(negedge clk);
            end
            if (n != 1024 || ndone != 128 * per_row || bottom != min_x)
                $fatal(1, "wrong end epoch=%0d inputs=%0d parents=%0d bottom=%0d expected=%0d",
                       epoch, n, ndone, bottom, min_x);
            total_cycles = total_cycles + edge_index;
            if (edge_index - 1024 > max_overhead)
                max_overhead = edge_index - 1024;
            raw_valid = 0;
            parent_ready = 0;
        end
        $fclose(fd);
        $display("PASS forward %s epochs=%0d input-groups=%0d cycles=%0d max-overhead=%0d C/P peak=%0d/%0d stress=%b",
                 path, nepoch, nepoch*1024, total_cycles, max_overhead, max_c, max_p, stress);
        $finish;
    end
endmodule
