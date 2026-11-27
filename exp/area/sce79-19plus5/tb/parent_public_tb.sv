`timescale 1ns/1ps
module sce79_parent_public_tb;
    reg clk = 0;
    always #5 clk = !clk;

    reg rst = 1;
    reg wr_valid = 0;
    wire wr_ready;
    reg [6:0] wr_row = '0;
    reg [2:0] wr_chunk = '0;
    reg [47:0] wr_parents = '0;
    wire request_valid, request_ready, reply_valid;
    wire [5:0] request_pair, reply_pair;
    wire [3:0] request_half, reply_half;
    wire [23:0] even_parents, odd_parents;
    wire [4:0] bank_valid, bank_write;
    wire [49:0] bank_addr, bank_tag;
    wire [39:0] bank_data;
    wire [23:0] ready, response_valid;
    wire [191:0] response_data;
    wire [239:0] response_tag;

    reg trace_start = 0;
    reg [5:0] epoch;
    reg [7:0] width, bottom;
    reg [255:0] bottom_old;
    wire trace_busy, trace_done, trace_fault, cut_valid;
    wire [255:0] top_cols;
    wire [6:0] cut_row;
    wire [7:0] cut_x;
    wire history_valid, history_write, history_ready, history_q_valid;
    wire [5:0] history_pair, history_q_pair;
    wire [127:0] history_data, history_q_data;

    sce79_parent_halves store (
        .i_clk(clk), .i_rst(rst), .i_wr_valid(wr_valid), .o_wr_ready(wr_ready),
        .i_wr_row(wr_row), .i_wr_chunk(wr_chunk), .i_wr_parents(wr_parents),
        .i_read_mode(trace_start || trace_busy), .i_rd_valid(request_valid), .o_rd_ready(request_ready),
        .i_rd_pair(request_pair), .i_rd_half(request_half), .o_rd_valid(reply_valid),
        .o_rd_pair(reply_pair), .o_rd_half(reply_half),
        .o_even_parents(even_parents), .o_odd_parents(odd_parents),
        .i_bank_ready(ready[23:19]), .o_bank_valid(bank_valid), .o_bank_write(bank_write),
        .o_bank_addr(bank_addr), .o_bank_data(bank_data), .o_bank_tag(bank_tag),
        .i_bank_rsp_valid(response_valid[23:19]), .i_bank_rsp_data(response_data[191:152]),
        .i_bank_rsp_tag(response_tag[239:190])
    );

    wire [127:0] history_bank_data;
    wire [15:0] history_bank_valid, history_bank_write;
    wire [159:0] history_bank_addr, history_bank_tag;
    sce79_history_pair history (
        .i_clk(clk), .i_rst(rst), .i_req_valid(history_valid), .o_req_ready(history_ready),
        .i_req_write(history_write), .i_row_pair(history_pair), .i_history(history_data),
        .i_bank_ready(ready[15:0]), .o_bank_valid(history_bank_valid),
        .o_bank_write(history_bank_write), .o_bank_addr(history_bank_addr),
        .o_bank_data(history_bank_data), .o_bank_tag(history_bank_tag),
        .i_bank_rsp_valid(response_valid[15:0]), .i_bank_rsp_data(response_data[127:0]),
        .i_bank_rsp_tag(response_tag[159:0]), .o_rsp_valid(history_q_valid),
        .o_rsp_row_pair(history_q_pair), .o_rsp_history(history_q_data)
    );

    sce79_native_banks #(.TAG_W(10)) banks (
        .i_clk(clk), .i_rst(rst), .i_hold(24'b0), .o_req_ready(ready),
        .i_req_valid({bank_valid, 3'b0, history_bank_valid}),
        .i_req_write({bank_write, 3'b0, history_bank_write}),
        .i_req_addr({bank_addr, 30'b0, history_bank_addr}),
        .i_req_data({bank_data, 24'b0, history_bank_data}),
        .i_req_tag({bank_tag, 30'b0, history_bank_tag}), .o_rsp_valid(response_valid),
        .o_rsp_data(response_data), .o_rsp_tag(response_tag)
    );

    sce79_traceback trace (
        .i_clk(clk), .i_rst(rst), .i_start(trace_start), .i_epoch(epoch),
        .i_width(width), .i_bottom_x(bottom), .i_bottom_old(bottom_old),
        .o_busy(trace_busy), .o_done(trace_done), .o_fault(trace_fault), .o_top(top_cols),
        .o_cut_valid(cut_valid), .o_cut_row(cut_row), .o_cut_x(cut_x),
        .o_parent_valid(request_valid), .i_parent_ready(request_ready),
        .o_parent_pair(request_pair), .o_parent_half(request_half),
        .i_parent_q_valid(reply_valid), .i_parent_q_pair(reply_pair),
        .i_parent_q_half(reply_half), .i_parent_q_even(even_parents), .i_parent_q_odd(odd_parents),
        .o_history_valid(history_valid), .i_history_ready(history_ready),
        .o_history_write(history_write), .o_history_pair(history_pair),
        .o_history_data(history_data), .i_history_q_valid(history_q_valid),
        .i_history_q_pair(history_q_pair), .i_history_q_data(history_q_data)
    );

    integer epoch_idx, row, chunk, fd, t;
    integer cycles = 0, coordinates = 0, parent_reads = 0, parent_writes = 0;
    integer history_reads = 0, history_writes = 0, history_overlap = 0;
    integer future_row, center, span, lo, hi, scheduled_pair, scheduled_half, second;
    reg [31:0] gold_cols [0:127];
    reg [255:0] gold_original [0:127];
    bit expected_parent, expected_history, expected_history_write;
    integer expected_history_pair;
    string vectors;
    always @(posedge clk)
        cycles = cycles + 1;

    initial begin
        if (!$value$plusargs("vectors=%s", vectors))
            $fatal(1, "give +vectors=<path>");
        fd = $fopen(vectors, "r");
        if (!fd)
            $fatal(1, "cannot open %s", vectors);
        repeat (3) @(negedge clk);
        rst = 0;
        for (epoch_idx = 0; epoch_idx < 32; epoch_idx = epoch_idx+1) begin
            epoch = 6'(epoch_idx);
            if ($fscanf(fd, "%d %d %h", width, bottom, bottom_old) != 3 ||
                        width != 188-epoch_idx)
                $fatal(1, "bad parent header at epoch %0d", epoch_idx);
            wr_valid = 1;
            for (row = 0; row < 128; row = row+1) begin
                wr_row = 7'(row);
                for (chunk = 0; chunk < (int'(width)+23)/24; chunk = chunk+1) begin
                    wr_chunk = 3'(chunk);
                    if ($fscanf(fd, "%h", wr_parents) != 1)
                        $fatal(1, "missing vector epoch %0d row %0d chunk %0d", epoch_idx, row, chunk);
                    @(posedge clk);
                    if (!wr_ready)
                        $fatal(1, "parent write stalled epoch %0d row %0d chunk %0d", epoch_idx, row, chunk);
                    parent_writes = parent_writes+1;
                    @(negedge clk);
                end
            end
            wr_valid = 0;
            for (row = 0; row < 128; row = row+1)
                if ($fscanf(fd, "%d", gold_cols[row]) != 1)
                    $fatal(1, "missing TA coordinate epoch %0d row %0d", epoch_idx, row);
            for (row = 0; row < 128; row = row+1)
                if ($fscanf(fd, "%h", gold_original[row]) != 1)
                    $fatal(1, "missing sorted original columns epoch %0d row %0d", epoch_idx, row);

            second = -1;
            trace_start = 1;
            for (t = -4; t < 136; t = t+1) begin
                // This calendar observes TA's previous x for assertions only.
                // No TA coordinate is connected to the RTL traceback datapath.
                expected_parent = 0;
                future_row = 127-(t+4);
                if (t%2 == 0 && future_row >= 0) begin
                    center = t <= 0 ? int'(bottom) : int'(gold_cols[127-t]);
                    span = t < 0 ? t+4 : 4;
                    lo = (center <= span) ? 0 : (center-span-1)/12;
                    hi = (center+span+1 >= int'(width)) ? (int'(width)-1)/12 : (center+span+1)/12;
                    scheduled_pair = future_row/2;
                    scheduled_half = lo;
                    expected_parent = 1;
                    second = lo == hi ? -1 : hi;
                end else if (t%2 != 0 && second >= 0) begin
                    expected_parent = 1;
                    scheduled_half = second;
                    second = -1;
                end
                expected_history_write = t >= 9 && t%2 == 1;
                expected_history = expected_history_write ||
                    (epoch_idx != 0 && t >= -2 && t <= 124 && t%2 == 0);
                expected_history_pair = expected_history_write ? 63-(t-9)/2 : 63-(t+2)/2;

                @(posedge clk);
                if (request_valid !== expected_parent || (expected_parent &&
                    (!request_ready || request_pair != scheduled_pair || request_half != scheduled_half)))
                    $fatal(1, "first parent command delta epoch %0d t=%0d expected %b (%0d,%0d) got %b (%0d,%0d)",
                        epoch_idx, t, expected_parent, scheduled_pair, scheduled_half,
                        request_valid, request_pair, request_half);
                if (history_valid !== expected_history || (expected_history &&
                    (!history_ready || history_write != expected_history_write ||
                                      history_pair != expected_history_pair)))
                    $fatal(1, "first history command delta epoch %0d t=%0d", epoch_idx, t);
                if (request_valid)
                    parent_reads = parent_reads+1;
                if (history_valid) begin
                    if (history_write)
                        history_writes = history_writes+1;
                    else
                        history_reads = history_reads+1;
                    if (request_valid)
                        history_overlap = history_overlap+1;
                end
                #0.1;
                if (trace_fault || trace_done !== (t == 135))
                    $fatal(1, "first traceback control delta epoch %0d t=%0d", epoch_idx, t);
                if (cut_valid !== (t >= 0 && t < 128) ||
                    (cut_valid && (cut_row != 127-t || cut_x !== 8'(gold_cols[127-t]))))
                    $fatal(1, "first path delta epoch %0d t=%0d row=%0d expected %0d got %0d",
                           epoch_idx, t, cut_row, gold_cols[127-t], cut_x);
                if (cut_valid) begin
                    if (trace.new_cols !== gold_original[cut_row])
                        $fatal(1, "first original-column delta epoch %0d row %0d expected %h got %h",
                               epoch_idx, cut_row, gold_original[cut_row], trace.new_cols);
                    coordinates = coordinates+1;
                end
                @(negedge clk);
                trace_start = 0;
            end
            if (top_cols !== gold_original[0])
                $fatal(1, "new top sorted original columns differ epoch %0d expected %h got %h",
                       epoch_idx, gold_original[0], top_cols);
        end
        repeat (2) @(negedge clk);
        $fclose(fd);
        if (coordinates != 4096 || history_reads != 1984 || history_writes != 2048)
            $fatal(1, "native traceback coverage incomplete");
        $display("parent_public PASS edges=%0d parent_W=%0d parent_R=%0d TA_cols=%0d history_R=%0d history_W=%0d parent_history_overlap=%0d",
                 cycles, parent_writes, parent_reads, coordinates, history_reads, history_writes, history_overlap);
        $finish;
    end
endmodule
