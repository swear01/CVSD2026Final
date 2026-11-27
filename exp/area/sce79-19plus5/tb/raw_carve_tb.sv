`timescale 1ns/10ps
module sce79_raw_carve_tb;
    localparam int W = 188, H = 128, DEADLINE = 2500000;
    logic clk = 0;
    always #5 clk = ~clk;

    logic rst = 1, start = 0, loading = 1;
    logic [7:0] seam_num;
    wire [23:0] raw_valid, raw_write, ready, rsp_valid;
    wire [239:0] raw_addr, raw_tag, rsp_tag;
    wire [191:0] raw_data, rsp_data;
    wire out_valid, done;
    wire [31:0] out_data;
    logic [23:0] load_valid = 0;
    logic [239:0] load_addr = 0;
    logic [191:0] load_data = 0;
    wire [23:0] req_valid = loading ? load_valid : raw_valid;
    wire [23:0] req_write = loading ? load_valid : raw_write;
    wire [239:0] req_addr = loading ? load_addr : raw_addr;
    wire [239:0] req_tag = loading ? load_addr : raw_tag;
    wire [191:0] req_data = loading ? load_data : raw_data;
    logic [31:0] image [0:W*H/4-1];
    logic [31:0] gold [0:(W-1)*H/4-1];
    logic [7:0] seam [0:H*32-1];
    logic [23:0] r_stage1 = 0, r_stage2 = 0, q_mask = 0;
    logic [239:0] tag_stage1, tag_stage2, q_tags;
    logic [7:0] scoreboard [0:23][0:1023];
    logic [191:0] value_stage1, value_stage2, q_bytes;
    integer clocks = -1, begin_edge = 0, load_end_edge = 0, words_out = 0, trace_steps = 0;
    integer first_out = 0, last_out = 0;
    integer reads = 0, writes = 0, parsed_seams;
    logic audit, hold_test;
    logic [23:0] hold = 0;
    integer blocked_groups = 0;
    string dir;

    sce79_raw_carve sut (
        .i_clk(clk), .i_rst(rst), .i_start(start), .i_seam_num(seam_num),
        .i_bank_ready(ready), .i_bank_rsp_valid(rsp_valid), .i_bank_rsp_data(rsp_data),
        .i_bank_rsp_tag(rsp_tag), .o_bank_valid(raw_valid), .o_bank_write(raw_write),
        .o_bank_addr(raw_addr), .o_bank_data(raw_data), .o_bank_tag(raw_tag),
        .o_out_valid(out_valid), .o_out_data(out_data), .o_done(done)
    );

    sce79_native_banks #(.TAG_W(10)) memory (
        .i_clk(clk), .i_rst(rst), .i_hold(hold),
        .i_req_valid(req_valid), .o_req_ready(ready), .i_req_write(req_write),
        .i_req_addr(req_addr), .i_req_data(req_data), .i_req_tag(req_tag),
        .o_rsp_valid(rsp_valid), .o_rsp_data(rsp_data), .o_rsp_tag(rsp_tag)
    );

    always @(negedge clk)
        hold <= hold_test && !loading && clocks[4:0] == 0 ? 24'h800001 : 24'b0;

    always @(posedge clk) begin : monitor
        integer trace_index, address;
        clocks++;
        if (clocks > DEADLINE)
            $fatal(1, "deadline at edge=%0d row=%0d width=%0d state=%0d",
                   clocks, sut.row, sut.width, sut.state);
        if (!rst) begin
            if (!loading && (|(sut.mask & ~ready))) begin
                if (|req_valid) $fatal(1, "split group on bank hold edge=%0d", clocks);
                blocked_groups++;
            end
            if (req_valid & ~ready)
                $fatal(1, "partial command edge=%0d", clocks);
            q_mask = r_stage2;
            q_tags = tag_stage2;
            q_bytes = value_stage2;
            r_stage2 = r_stage1;
            tag_stage2 = tag_stage1;
            value_stage2 = value_stage1;
            r_stage1 = req_valid & ~req_write;
            tag_stage1 = req_tag;
            reads += $countones(r_stage1);
            writes += $countones(req_valid & req_write);
            if (audit && (|req_valid)) begin
                for (integer b = 0; b < 24; b++) begin
                    if (req_valid[b]) begin
                        address = int'(req_addr[10*b+:10]);
                        if (req_write[b])
                            scoreboard[b][address] = req_data[8*b+:8];
                        else begin
                            value_stage1[8*b+:8] = scoreboard[b][address];
                            if ((^value_stage1[8*b+:8]) === 1'bx)
                                $fatal(1, "uninitialized read edge=%0d bank=%0d addr=%0d", clocks, b, address);
                        end
                    end
                end
            end
            if (!loading && sut.trace_selected) begin
                trace_index = (int'(seam_num)-int'(sut.remaining))*H + int'(sut.trace_y);
                if (sut.trace_x !== seam[trace_index])
                    $fatal(1, "first seam mismatch edge=%0d epoch=%0d y=%0d got=%0d exp=%0d",
                           clocks, int'(seam_num)-int'(sut.remaining), sut.trace_y, sut.trace_x, seam[trace_index]);
                trace_steps++;
            end
            if (out_valid) begin
                if (words_out == 0) first_out = clocks;
                last_out = clocks;
                if (words_out >= (W-int'(seam_num))*H/4 || out_data !== gold[words_out])
                    $fatal(1, "first output mismatch edge=%0d word=%0d got=%08x exp=%08x",
                           clocks, words_out, out_data, gold[words_out]);
                words_out++;
            end
        end
        #0.1;
        if (!rst) begin
            if (rsp_valid !== q_mask)
                $fatal(1, "Q latency edge=%0d got=%06x exp=%06x", clocks, rsp_valid, q_mask);
            for (integer b = 0; b < 24; b++) begin
                if (q_mask[b] &&
                    (rsp_tag[10*b+:10] !== q_tags[10*b+:10] ||
                     (audit && rsp_data[8*b+:8] !== q_bytes[8*b+:8])))
                    $fatal(1, "Q data or tag edge=%0d bank=%0d addr=%0d", clocks, b, q_tags[10*b+:10]);
            end
        end
    end

    initial begin : source
        integer b, x, bank;
        if (!$value$plusargs("CASE=%s", dir) || !$value$plusargs("SEAMS=%d", parsed_seams))
            $fatal(1, "supply +CASE=... +SEAMS=...");
        seam_num = 8'(parsed_seams);
        audit = $test$plusargs("AUDIT");
        hold_test = $test$plusargs("STALL");
        $readmemh({dir, "/image.hex"}, image);
        $readmemh({dir, "/output.hex"}, gold, 0, (W-parsed_seams)*H/4-1);
        $readmemh({dir, "/seam.hex"}, seam, 0, H*parsed_seams-1);

        repeat (4) @(negedge clk);
        rst = 0;
        repeat (2) @(negedge clk);
        begin_edge = clocks + 1;
        for (integer y = 0; y < H; y++) begin
            for (integer beat = 0; beat < W/4; beat++) begin
                x = 4 * beat;
                load_valid = '0;
                for (integer i = 0; i < 4; i++) begin
                    b = x+i;
                    bank = b%24;
                    load_valid[bank] = 1;
                    load_addr[10*bank+:10] = 10'(8*y + b/24);
                    load_data[8*bank+:8] = image[y*W/4+beat][31-i*8-:8];
                end
                @(negedge clk);
            end
        end
        load_end_edge = clocks;
        load_valid = 0;
        repeat (2) @(negedge clk);
        loading = 0;
        start = 1;
        @(negedge clk);
        start = 0;
        while (!done) @(negedge clk);
        if (trace_steps != H*parsed_seams || words_out != (W-parsed_seams)*H/4 || last_out >= DEADLINE)
            $fatal(1, "count mismatch steps=%0d words=%0d final=%0d", trace_steps, words_out, last_out);
        if (hold_test && blocked_groups == 0) $fatal(1, "stall pattern missed all useful requests");
        $display("PASS RAW case=%s seams=%0d beats=%0d ingress_edges=%0d carve_egress_edges=%0d total_edges=%0d first_out=%0d trace=%0d R=%0d W=%0d audit=%0d blocked=%0d",
            dir, seam_num, words_out, load_end_edge-begin_edge+1, last_out-load_end_edge-3,
            last_out-begin_edge+1, first_out-begin_edge+1, trace_steps, reads, writes, audit, blocked_groups);
        $finish;
    end
endmodule
