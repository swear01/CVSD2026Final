`timescale 1ns/10ps
module sce79_core_tb;
`ifdef SCE79_FAST_ONLY
    parameter bit ENABLE_RAW = 0;
`else
    parameter bit ENABLE_RAW = 1;
`endif
    localparam integer INPUTS = 6016;
    logic clk = 0;
    always #5 clk = ~clk;
    logic rst = 1, in_valid = 0;
    logic [31:0] in_data = 0;
    logic [7:0] seams_n;
    wire in_ready, out_valid, raw_mode, fault, cut_v;
    wire [31:0] out_data;
    wire [5:0] cut_epoch;
    wire [6:0] cut_y;
    wire [7:0] cut_x;
    logic [31:0] stimulus [0:INPUTS-1];
    logic [31:0] expected [0:6016-1];
    logic [7:0] expected_cut [0:4095];
    logic [7:0] parent_epoch [0:4][0:1023];
    logic [7:0] history_epoch [0:63];
    string dir;
    bit expected_raw, entered_raw = 0, held = 0;
    logic [31:0] held_data;
    integer received = 0, sent = 0, cuts = 0, out_words, edges = -1, first_offer = 0;
    integer in_stalls = 0, inputs_ended = -1, last_out = -1, raw_began = -1;
    integer last_phase = -1, phase_start = -1, bubbles = 0, requested = 32;
    int phase_edges [0:15];
    int reads = 0, writes = 0;
    logic [23:0] read_mask1 = 0, read_mask2 = 0, expected_q;
    logic [239:0] tags1 = 0, tags2 = 0, expected_tag;

    sce79_top #(.ENABLE_RAW(ENABLE_RAW)) dut (
        .i_clk(clk), .i_rst(rst), .i_seam_num(seams_n),
        .i_in_data(in_data), .i_in_valid(in_valid), .o_in_ready(in_ready),
        .o_out_valid(out_valid), .o_out_data(out_data), .o_fault(fault),
        .o_raw_mode(raw_mode), .o_cut_valid(cut_v), .o_cut_epoch(cut_epoch),
        .o_cut_y(cut_y), .o_cut_x(cut_x)
    );

    wire raw_cut;
    wire [7:0] raw_cut_x, raw_left;
    wire [6:0] raw_cut_y;
    if (ENABLE_RAW) begin : observe_raw
        assign raw_cut = dut.use_fallback.raw.trace_selected;
        assign raw_cut_x = dut.use_fallback.raw.trace_x;
        assign raw_cut_y = dut.use_fallback.raw.trace_y;
        assign raw_left = dut.use_fallback.raw.remaining;
    end else begin : omit_raw
        assign {raw_cut, raw_cut_x, raw_cut_y, raw_left} = '0;
    end

    always @(posedge clk) begin
        edges++;
        if (edges > first_offer + 2_500_000)
            $fatal(1, "%s timeout e=%0d phase=%0d sent=%0d output=%0d cuts=%0d",
                   dir, edges, dut.phase, sent, received, cuts);
        if (rst) begin
            expected_q = 0;
            read_mask1 = 0;
            read_mask2 = 0;
        end else begin
            expected_q = read_mask2;
            expected_tag = tags2;
            read_mask2 = read_mask1;
            tags2 = tags1;
            read_mask1 = dut.req_valid & dut.req_ready & ~dut.req_write;
            tags1 = dut.req_tag;
            reads += $countones(read_mask1);
            writes += $countones(dut.req_valid & dut.req_ready & dut.req_write);
            phase_edges[int'(dut.phase)]++;
            if (last_phase != int'(dut.phase)) begin
                if (last_phase >= 0)
                    $display("phase case=%s from=%0d to=%0d epoch=%0d elapsed=%0d edge=%0d",
                             dir, last_phase, dut.phase, dut.epoch, edges-phase_start, edges-first_offer);
                last_phase = int'(dut.phase);
                phase_start = edges;
            end
            if (fault)
                $fatal(1, "%s fault e=%0d phase=%0d epoch=%0d received=%0d",
                       dir, edges, dut.phase, dut.epoch, received);
            if (|(dut.req_valid & ~dut.req_ready)) $fatal(1, "ungranted native command");
            if (raw_mode && !entered_raw) begin
                entered_raw = 1;
                raw_began = edges - first_offer;
            end
            if (held && (!in_valid || in_data !== held_data))
                $fatal(1, "source failed to hold an unaccepted word");
            held = in_valid && !in_ready;
            held_data = in_data;
            if (held) in_stalls++;
            if (!entered_raw) begin
                for (integer b = 19; b < 24; b++) begin
                    integer addr;
                    addr = int'(dut.req_addr[10*b+:10]);
                    if (dut.req_valid[b]) begin
                        if (dut.req_write[b]) parent_epoch[b-19][addr] = 8'(dut.epoch);
                        else if (parent_epoch[b-19][addr] !== 8'(dut.epoch))
                            $fatal(1, "stale parent phase e=%0d bank=%0d addr=%0d epoch=%0d",
                                   edges, b, addr, dut.epoch);
                    end
                end
                if (dut.req_valid[0] && dut.req_addr[9:0] >= 960) begin
                    integer hp;
                    hp = int'(dut.req_addr[9:0]) - 960;
                    if (dut.req_valid[15:0] !== 16'hffff || |dut.req_valid[18:16])
                        $fatal(1, "history and packed read overlap");
                    if (dut.req_write[0]) history_epoch[hp] = 8'(dut.epoch + 1);
                    else if (history_epoch[hp] !== 8'(dut.epoch))
                        $fatal(1, "stale history e=%0d rowpair=%0d epoch=%0d", edges, hp, dut.epoch);
                end
            end
            if (cut_v && !entered_raw) begin
                if (cut_epoch != cuts/128 || cut_y != 127-cuts%128 ||
                    cut_x !== expected_cut[128*int'(cut_epoch)+cut_y])
                    $fatal(1, "first seam difference case=%s e=%0d p=%0d y=%0d got=%0d want=%0d",
                           dir, edges-first_offer, cut_epoch, cut_y, cut_x,
                           expected_cut[128*int'(cut_epoch)+cut_y]);
                cuts++;
            end
            if (entered_raw && raw_cut) begin
                integer pn;
                pn = requested - int'(raw_left);
                if (pn != cuts/128 || raw_cut_y != 127-cuts%128 ||
                    raw_cut_x !== expected_cut[128*pn+raw_cut_y])
                    $fatal(1, "first raw seam difference case=%s e=%0d p=%0d y=%0d got=%0d want=%0d",
                           dir, edges-first_offer, pn, raw_cut_y, raw_cut_x,
                           expected_cut[128*pn+raw_cut_y]);
                cuts++;
            end
            if (out_valid) begin
                if (received >= out_words || out_data !== expected[received])
                    $fatal(1, "first output difference case=%s e=%0d word=%0d got=%08x want=%08x",
                           dir, edges-first_offer, received, out_data, expected[received]);
                received++;
                last_out = edges;
            end
        end
        #0.1;
        if (dut.rsp_valid !== expected_q)
            $fatal(1, "native response e=%0d got=%06x want=%06x", edges, dut.rsp_valid, expected_q);
        for (integer b = 0; b < 24; b++)
            if (expected_q[b] && dut.rsp_tag[10*b+:10] !== expected_tag[10*b+:10])
                $fatal(1, "native response tag e=%0d bank=%0d", edges, b);
    end

    initial begin
        if (!$value$plusargs("CASE=%s", dir)) $fatal(1, "specify +CASE");
        if ($value$plusargs("SEAMS=%d", requested)) ;
        if ($value$plusargs("BUBBLES=%d", bubbles)) ;
        expected_raw = $test$plusargs("RAW");
        seams_n = 8'(requested);
        out_words = 128*(188-requested)/4;
        $readmemh({dir, "/image.hex"}, stimulus);
        $readmemh({dir, "/output.hex"}, expected, 0, out_words-1);
        $readmemh({dir, "/seams.hex"}, expected_cut, 0, 128*requested-1);
        foreach (phase_edges[i]) phase_edges[i] = 0;
        repeat (3) @(negedge clk);
        rst = 0;
        repeat (2) @(negedge clk);
        first_offer = edges+1;
        while (sent < INPUTS) begin
            if (!(bubbles && (edges-first_offer) % bubbles == 0)) begin
                in_data = stimulus[sent];
                in_valid = 1;
                do begin
                    @(posedge clk);
                    if (in_ready) break;
                end while (1);
                sent++;
            end else begin
                in_valid = 0;
                @(posedge clk);
            end
            @(negedge clk);
        end
        in_valid = 0;
        inputs_ended = edges-first_offer+1;
        while (received < out_words) @(negedge clk);
        repeat (4) @(negedge clk);
        if (expected_raw != entered_raw || cuts != 128*requested)
            $fatal(1, "ownership or seam count expected_raw=%0d raw=%0d cuts=%0d",
                   expected_raw, entered_raw, cuts);
        $display("PASS CORE case=%s seams=%0d raw=%0d accepted=%0d input_edges=%0d early_raw=%0d input_stall=%0d checked_cuts=%0d words=%0d cycles=%0d R=%0d W=%0d",
                 dir, requested, entered_raw, sent, inputs_ended, raw_began, in_stalls, cuts,
                 received, last_out-first_offer+1, reads, writes);
        for (integer p = 0; p < 16; p++)
            if (phase_edges[p] != 0) $display("phase-total %0d %0d", p, phase_edges[p]);
        $finish;
    end
endmodule
