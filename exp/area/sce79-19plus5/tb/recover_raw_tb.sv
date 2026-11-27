`timescale 1ns/10ps
module sce79_recover_raw_tb;
    import sce79_codec_format::block_bytes;
    localparam integer PIXELS = 128*188;

    logic clk = 0;
    always #5 clk = ~clk;
    logic rst = 1, input_valid = 0, recover_start = 0;
    logic [31:0] input_word = 0;
    logic recovering = 0, reading = 0, stalls;
    logic [9:0] probe_word = 0;
    wire [23:0] hold_bank;

    wire enc_ready, enc_done, overflow;
    wire [18:0] enc_write_mask;
    wire [189:0] enc_addr;
    wire [151:0] enc_data;
    wire [14:0] prefix;
    wire [7:0] err_row, rejected, frozen_col, frozen_byte;
    wire [127:0] coded_rows;
    wire enc_grant = !(|(enc_write_mask & hold_bank[18:0]));
    wire recover_ready, busy, done;
    wire ready = recovering ? recover_ready : enc_ready;
    wire [23:0] recover_valid, recover_write;
    wire [239:0] recover_addr, recover_tag;
    wire [191:0] recover_data;

    logic [23:0] req_valid, req_write;
    logic [239:0] req_addr, req_tag;
    logic [191:0] req_data;
    wire [23:0] req_ready, rsp_valid;
    wire [239:0] rsp_tag;
    wire [191:0] rsp_data;

    logic [31:0] words [0:PIXELS/4-1];
    logic [7:0] packed_bytes [0:18239];
    logic [127:0] flags [0:0];
    logic [15:0] meta [0:2];
    logic [7:0] shadow [0:23][0:1023];
    bit shadow_valid [0:23][0:1023];
    integer packed_owner [0:18239];
    bit packed_seen [0:18239];
    bit raw_seen [0:127][0:187];
    integer row_writes [0:127];
    integer n_edge = -1, sent = 0, n_packed = 0, n_raw = 0, n_reads = 0;
    integer bank_reads = 0, bank_writes = 0;
    integer first_offer, overflow_edge = -1, start_edge, ready_edge = -1, done_edge;
    integer held_edges = 0, frozen_edges = 0, hold_for = 0;
    logic [31:0] held_word;
    string name;

    logic [23:0] exp_t1 = 0, exp_t2 = 0, expected;
    logic [239:0] tag_t1, tag_t2, expected_tag;
    logic [191:0] data_t1, data_t2, expected_data;

    // Different physical banks may be held together. Atomic batches have to
    // wait rather than partly issue. The sender keeps its current word stable.
    assign hold_bank = stalls && recovering && !reading && n_edge % 23 >= 16
                     ? 24'h12952a : 24'b0;

    always_comb begin
        req_valid = 0;
        req_write = 0;
        req_addr = 0;
        req_tag = 0;
        req_data = 0;
        if (reading) begin
            req_valid = probe_word[2:0] == 7 ? 24'h0fffff : 24'hffffff;
            for (integer b = 0; b < 24; b++) req_addr[10*b+:10] = probe_word;
            req_tag = req_addr;
        end else if (recovering) begin
            req_valid = recover_valid;
            req_write = recover_write;
            req_addr = recover_addr;
            req_tag = recover_tag;
            req_data = recover_data;
        end else begin
            req_valid[18:0] = enc_grant ? enc_write_mask : 19'b0;
            req_write = '1;
            req_addr[189:0] = enc_addr;
            req_data[151:0] = enc_data;
            // Poison former parent banks before handoff to exercise version
            // replacement. This test does not generate valid p0 parents.
            if (input_valid && enc_ready) begin
                req_valid[23:19] = 5'h1f;
                for (integer b = 19; b < 24; b++) begin
                    req_addr[10*b+:10] = 10'(n_edge);
                    req_data[8*b+:8] = 8'hd5;
                end
            end
        end
    end

    sce79_encode_ingress encoder (
        .i_clk(clk), .i_rst(rst), .i_data(input_word),
        .i_valid(input_valid && !recovering), .o_ready(enc_ready),
        .i_write_grant(enc_grant && !recovering), .o_write_mask(enc_write_mask),
        .o_write_word(enc_addr), .o_write_byte(enc_data), .o_done(enc_done),
        .o_overflow(overflow), .o_prefix(prefix), .o_row(err_row),
        .o_rejected_bytes(rejected), .o_coded_rows(coded_rows),
        .i_recover_column(frozen_col), .o_recover_byte(frozen_byte)
    );
    sce79_recover_raw dut (
        .i_clk(clk), .i_rst(rst), .i_start(recover_start),
        .i_prefix(prefix), .i_rejected_row(err_row[6:0]), .i_coded_rows(coded_rows),
        .o_recover_column(frozen_col), .i_recover_byte(frozen_byte),
        .i_valid(input_valid && recovering), .i_data(input_word),
        .o_ready(recover_ready), .o_busy(busy), .o_done(done),
        .i_bank_ready(req_ready), .o_bank_valid(recover_valid), .o_bank_write(recover_write),
        .o_bank_addr(recover_addr), .o_bank_tag(recover_tag), .o_bank_data(recover_data),
        .i_bank_rsp_valid(rsp_valid), .i_bank_rsp_data(rsp_data), .i_bank_rsp_tag(rsp_tag)
    );
    sce79_native_banks #(.TAG_W(10)) banks (
        .i_clk(clk), .i_rst(rst), .i_hold(hold_bank),
        .i_req_valid(req_valid), .o_req_ready(req_ready), .i_req_write(req_write),
        .i_req_addr(req_addr), .i_req_data(req_data), .i_req_tag(req_tag),
        .o_rsp_valid(rsp_valid), .o_rsp_data(rsp_data), .o_rsp_tag(rsp_tag)
    );

    function automatic logic [7:0] pixel(input integer pos);
        return words[pos/4][31-8*(pos%4)-:8];
    endfunction

    always @(posedge clk) begin
        n_edge++;
        if (n_edge > 145000) $fatal(1, "timeout %s state=%0d edge=%0d sent=%0d raw_w=%0d",
                                   name, dut.state, n_edge, sent, n_raw);
        if (rst) begin
            expected = 0;
            exp_t1 = 0;
            exp_t2 = 0;
        end else begin
            expected = exp_t2;
            expected_tag = tag_t2;
            expected_data = data_t2;
            exp_t2 = exp_t1;
            tag_t2 = tag_t1;
            data_t2 = data_t1;
            exp_t1 = req_valid & ~req_write;
            tag_t1 = req_tag;
            if (|(req_valid & ~req_ready)) $fatal(1, "partial bank batch sent without grant");
            for (integer b = 0; b < 24; b++) begin
                if (req_valid[b]) begin
                    integer addr, y, x, hot_index, source;
                    logic [7:0] byte_value;
                    addr = int'(req_addr[10*b+:10]);
                    y = addr/8;
                    x = 24*(addr%8) + b;
                    hot_index = 19*addr + b;
                    byte_value = req_data[8*b+:8];
                    if (req_write[b]) begin
                        bank_writes++;
                        if (!recovering && b < 19) begin
                            if (addr >= 960 || hot_index >= int'(meta[0]) ||
                                packed_seen[hot_index] || byte_value !== packed_bytes[hot_index])
                                $fatal(1, "first packed difference %s edge=%0d bank=%0d addr=%0d got=%02x",
                                       name, n_edge, b, addr, byte_value);
                            packed_seen[hot_index] = 1;
                            n_packed++;
                        end
                        if (recovering && x < 188) begin
                            if (raw_seen[y][x] || byte_value !== pixel(188*y+x))
                                $fatal(1, "first raw difference %s edge=%0d y=%0d x=%0d got=%02x exp=%02x duplicate=%0d",
                                       name, n_edge, y, x, byte_value, pixel(188*y+x), raw_seen[y][x]);
                            if (b < 19 && hot_index < int'(meta[0])) begin
                                source = packed_owner[hot_index];
                                if (source != y && row_writes[source] != 188)
                                    $fatal(1, "early raw write y=%0d x=%0d clobbers live packed source y=%0d",
                                           y, x, source);
                            end
                            raw_seen[y][x] = 1;
                            row_writes[y]++;
                            n_raw++;
                        end
                        shadow[b][addr] = byte_value;
                        shadow_valid[b][addr] = 1;
                    end else begin
                        bank_reads++;
                        if (!shadow_valid[b][addr])
                            $fatal(1, "read before write edge=%0d bank=%0d word=%0d", n_edge,b,addr);
                        data_t1[8*b+:8] = shadow[b][addr];
                        if (reading) n_reads++;
                    end
                end
            end
        end
        #0.1;
        if (rsp_valid !== expected)
            $fatal(1, "native Q mismatch edge=%0d expected=%06x actual=%06x", n_edge,expected,rsp_valid);
        for (integer b = 0; b < 24; b++)
            if (expected[b] && (rsp_tag[10*b+:10] !== expected_tag[10*b+:10] ||
                                rsp_data[8*b+:8] !== expected_data[8*b+:8]))
                $fatal(1, "native Q tag/data mismatch edge=%0d bank=%0d", n_edge,b);
    end

    initial begin : driver
        integer p, len, offer_edge;
        logic [47:0] tag;
        if (!$value$plusargs("CASE=%s", name)) $fatal(1, "supply +CASE=...");
        stalls = $test$plusargs("STALL");
        $readmemh({name,"/image.hex"}, words);
        $readmemh({name,"/info.hex"}, meta);
        $readmemh({name,"/packed.hex"}, packed_bytes, 0, int'(meta[0])-1);
        $readmemh({name,"/flags.hex"}, flags);
        if (meta[2] == 0) $fatal(1, "needs overflowing input");
        p = 0;
        for (integer y = 0; y < int'(meta[1]); y++) begin
            len = 188;
            if (flags[0][y]) begin
                for (integer j = 0; j < 6; j++) tag[8*j+:8] = packed_bytes[p+j];
                len = 6;
                for (integer g = 0; g < 16; g++)
                    len += block_bytes(tag[3*g+:3], g == 15 ? 8 : 12);
            end
            for (integer j = 0; j < len; j++) packed_owner[p+j] = y;
            p += len;
        end
        if (p != int'(meta[0])) $fatal(1, "invalid reference length");
        repeat (3) @(negedge clk);
        rst = 0;
        repeat (2) @(negedge clk);
        first_offer = n_edge+1;
        input_word = words[0];
        input_valid = 1;
        while (!done) begin
            offer_edge = n_edge+1;
            @(posedge clk);
            if (input_valid) begin
                if (ready) begin
                    if (recovering && ready_edge < 0) begin
                        ready_edge = offer_edge;
                        if (input_word !== held_word) $fatal(1, "lost held input after ready");
                    end
                    sent++;
                end else if (overflow) begin
                    if (held_edges == 0) held_word = input_word;
                    else if (ready_edge < 0 && input_word !== held_word)
                        $fatal(1, "input changed while ready low");
                    held_edges++;
                end
            end
            @(negedge clk);
            if (overflow && !recovering) begin
                if (overflow_edge < 0) begin
                    overflow_edge = offer_edge;
                    if (sent != (int'(meta[1])+1)*47 || prefix != meta[0] ||
                        err_row != meta[1] || rejected != meta[2] || coded_rows !== flags[0])
                        $fatal(1, "wrong overflow freeze");
                end
                if (hold_for == 2) begin
                    if (n_packed != int'(meta[0]) || enc_write_mask != 0)
                        $fatal(1, "started recovery before compressed writer drained");
                    recovering = 1;
                    recover_start = 1;
                    start_edge = n_edge+1;
                end else hold_for++;
            end else recover_start = 0;
            if (busy && !recover_ready) frozen_edges++;
            input_valid = sent < PIXELS/4;
            if (input_valid) input_word = words[sent];
        end
        done_edge = n_edge;
        if (sent != PIXELS/4 || n_raw != PIXELS) $fatal(1, "raw accept/write count wrong");
        if (err_row < 127 && (ready_edge < 0 || held_edges == 0))
            $fatal(1, "midstream ready transition was not exercised");
        if (done_edge-first_offer > 150000) $fatal(1, "recovery gross headroom exceeded");

        input_valid = 0;
        reading = 1;
        for (integer w = 0; w < 1024; w++) begin
            probe_word = 10'(w);
            @(negedge clk);
        end
        reading = 0;
        repeat (3) @(negedge clk);
        if (n_reads != PIXELS) $fatal(1, "native raw readback did not cover every pixel");
        $display("PASS RECOVERY case=%s stalls=%0d first_offer=%0d overflow=%0d row=%0d prefix=%0d rejected=%0d start=%0d resumed=%0d done=%0d recovery_edges=%0d total_edges=%0d held_edges=%0d bank_R=%0d bank_W=%0d readback=%0d",
                 name, stalls, first_offer, overflow_edge, err_row, prefix, rejected,
                 start_edge, ready_edge, done_edge, done_edge-start_edge+1,
                 done_edge-first_offer+1, held_edges, bank_reads, bank_writes, n_reads);
        $finish;
    end
endmodule
