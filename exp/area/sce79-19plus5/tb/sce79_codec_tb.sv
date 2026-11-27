`timescale 1ns/10ps
module sce79_codec_tb;
    localparam integer PIXELS = 128*188;
    logic clk = 0;
    always #5 clk = ~clk;
    logic rst = 1, in_valid = 0;
    logic [31:0] in_data = 0;
    wire in_ready;
    wire [18:0] write_mask, read_mask, hot_hold;
    wire [189:0] write_word;
    wire [151:0] write_byte;
    wire encoded_done, overflow;
    wire [14:0] prefix;
    wire [7:0] row, rejected, recover_byte;
    wire [127:0] coded_rows;
    logic [7:0] recover_column = 0;
    logic read_mode = 0, read_start = 0;
    wire [9:0] read_word;
    wire group_valid, decoded_done;
    logic group_ready = 1;
    wire [6:0] out_y;
    wire [2:0] out_k;
    wire [191:0] pixels;
    wire [7:0] reserved;
    wire [23:0] req_valid, req_ready, req_write, rsp_valid;
    wire [239:0] req_addr, rsp_tag;
    wire [191:0] req_data, rsp_data;
    wire [189:0] read_addr;
    wire write_grant = !(|(write_mask & hot_hold));
    wire read_grant = !(|(read_mask & hot_hold));
    integer edge_id = -1, sent = 0, written = 0, groups = 0, peak = 0;
    integer first_offer, ingress_done, reader_started, reader_done, last_accept;
    integer stalled_accept = 0, hold_left = 0;
    logic stretch = 0, writing = 0;
    logic [23:0] expected_t1 = '0, expected_t2 = '0, edge_expected;
    logic [239:0] tags_t1 = '0, tags_t2 = '0, edge_tags;
    logic [31:0] inputs [0:PIXELS/4-1];
    logic [7:0] packed_bytes [0:18239];
    logic seen [0:18239];
    logic [127:0] flags [0:0];
    logic [15:0] meta [0:2];
    string dir;

    assign hot_hold = stretch && writing && sent == 47 && hold_left > 0
                    ? '1 : '0;
    assign req_valid = {5'b0, read_mode ? (read_grant ? read_mask : 19'b0)
                                       : (write_grant ? write_mask : 19'b0)};
    assign req_write = {5'b0, read_mode ? 19'b0 : 19'h7ffff};
    assign req_addr = {50'b0, read_mode ? read_addr : write_word};
    assign req_data = {40'b0, write_byte};
    for (genvar b = 0; b < 19; b++)
        assign read_addr[10*b+:10] = read_word;

    sce79_encode_ingress encoder (
        .i_clk(clk), .i_rst(rst), .i_data(in_data), .i_valid(in_valid),
        .o_ready(in_ready), .i_write_grant(write_grant), .o_write_mask(write_mask),
        .o_write_word(write_word), .o_write_byte(write_byte),
        .o_done(encoded_done), .o_overflow(overflow), .o_prefix(prefix), .o_row(row),
        .o_rejected_bytes(rejected), .o_coded_rows(coded_rows),
        .i_recover_column(recover_column), .o_recover_byte(recover_byte)
    );

    sce79_read_frame reader (
        .i_clk(clk), .i_rst(rst), .i_start(read_start), .i_prefix(prefix),
        .i_coded_rows(coded_rows), .i_fetch_grant(read_grant), .o_read_mask(read_mask),
        .o_read_word(read_word), .i_q_valid(rsp_valid[18:0]), .i_q_data(rsp_data[151:0]),
        .i_group_ready(group_ready), .o_group_valid(group_valid), .o_done(decoded_done),
        .o_y(out_y), .o_k(out_k), .o_pixels(pixels), .o_reserved(reserved)
    );

    sce79_native_banks #(.TAG_W(10)) banks (
        .i_clk(clk), .i_rst(rst), .i_hold({5'b0, hot_hold}),
        .i_req_valid(req_valid), .o_req_ready(req_ready), .i_req_write(req_write),
        .i_req_addr(req_addr), .i_req_data(req_data), .i_req_tag(req_addr),
        .o_rsp_valid(rsp_valid), .o_rsp_data(rsp_data), .o_rsp_tag(rsp_tag)
    );

    function automatic logic [7:0] pixel(input integer pos);
        return inputs[pos/4][31-8*(pos%4)-:8];
    endfunction

    always @(posedge clk) begin
        edge_id++;
        if (|hot_hold) hold_left <= hold_left - 1;
        if (edge_id > 30000) $fatal(1, "timeout case=%s sent=%0d groups=%0d", dir, sent, groups);
        if (rst) begin
            expected_t1 = '0;
            expected_t2 = '0;
            edge_expected = '0;
        end else begin
            edge_expected = expected_t2;
            edge_tags = tags_t2;
            expected_t2 = expected_t1;
            tags_t2 = tags_t1;
            expected_t1 = req_valid & req_ready & ~req_write;
            tags_t1 = req_addr;
            if (|(req_valid & ~req_ready)) $fatal(1, "partial native command without grant");
            for (integer b = 0; b < 19; b++) begin
                integer pos, word;
                word = int'(req_addr[10*b+:10]);
                pos = 19*word + b;
                if (req_valid[b]) begin
                    if (word >= 960 || pos >= int'(meta[0]))
                        $fatal(1, "first packed address overflow case=%s edge=%0d b=%0d w=%0d", dir, edge_id, b, word);
                    if (req_write[b]) begin
                        if (seen[pos] || req_data[8*b+:8] !== packed_bytes[pos])
                            $fatal(1, "packed mismatch case=%s edge=%0d b=%0d w=%0d byte=%0d got=%02x exp=%02x duplicate=%0d",
                                   dir, edge_id, b, word, pos, req_data[8*b+:8], packed_bytes[pos], seen[pos]);
                        seen[pos] = 1;
                        written++;
                    end else if (!seen[pos]) $fatal(1, "read before accepted packed write");
                end
            end
            if (read_mode && reserved > peak) peak = reserved;
            if (reserved > 152) $fatal(1, "inclusive FIFO overflow");
            if (read_mode && group_valid && group_ready) begin
                if (out_y !== 7'(groups/8) || out_k !== 3'(groups%8))
                    $fatal(1, "group order exp=%0d got=(%0d,%0d)", groups, out_y, out_k);
                for (integer p = 0; p < (out_k == 7 ? 20 : 24); p++) begin
                    integer pos;
                    pos = out_y*188 + out_k*24 + p;
                    if (pixels[8*p+:8] !== pixel(pos))
                        $fatal(1, "first decoded difference case=%s edge=%0d row=%0d k=%0d lane=%0d byte=%0d got=%02x exp=%02x",
                               dir, edge_id, out_y, out_k, p, pos, pixels[8*p+:8], pixel(pos));
                end
                groups++;
            end
        end
        #0.1;
        if (rsp_valid !== edge_expected) $fatal(1, "Q ready not t+2 edge=%0d expected=%06x got=%06x", edge_id, edge_expected, rsp_valid);
        for (integer b = 0; b < 19; b++) begin
            if (edge_expected[b]) begin
                if (rsp_tag[10*b+:10] !== edge_tags[10*b+:10]) $fatal(1, "stale bank %0d Q tag", b);
                if (rsp_data[8*b+:8] !== packed_bytes[19*int'(edge_tags[10*b+:10])+b])
                    $fatal(1, "incorrect native Q byte bank=%0d edge=%0d", b, edge_id);
            end
        end
    end

    initial begin
        if (!$value$plusargs("CASE=%s", dir)) $fatal(1, "supply +CASE=...");
        stretch = $test$plusargs("STALL");
        if (stretch) hold_left = 7;
        $readmemh({dir, "/image.hex"}, inputs);
        $readmemh({dir, "/info.hex"}, meta);
        $readmemh({dir, "/packed.hex"}, packed_bytes, 0, int'(meta[0])-1);
        $readmemh({dir, "/flags.hex"}, flags);
        for (integer i = 0; i < 18240; i++) seen[i] = 0;
        repeat (3) @(negedge clk);
        rst = 0;
        repeat (2) @(negedge clk);
        first_offer = edge_id+1;
        writing = 1;
        while (sent < PIXELS/4 && !overflow) begin
            in_valid = 1;
            in_data = inputs[sent];
            @(posedge clk);
            if (in_ready) begin
                sent++;
                last_accept = edge_id;
            end else stalled_accept++;
            @(negedge clk);
        end
        ingress_done = edge_id;
        writing = 0;

        if (meta[2] != 0) begin
            if (!overflow || row != meta[1] || prefix != meta[0] || rejected != meta[2] ||
                sent != (int'(meta[1])+1)*47)
                $fatal(1, "bad overflow freeze row=%0d prefix=%0d record=%0d sent=%0d",
                       row, prefix, rejected, sent);
            if (sent < PIXELS/4) in_data = inputs[sent];
            for (integer x = 0; x < 188; x++) begin
                recover_column = 8'(x);
                @(negedge clk);
                if (in_ready || recover_byte !== pixel(row*188+x))
                    $fatal(1, "overflow ready/held row mismatch x=%0d", x);
            end
            if (written != meta[0] || coded_rows !== flags[0])
                $fatal(1, "overflow committed-prefix mismatch");
            $display("PASS OVERFLOW case=%s first_offer=%0d last_accept=%0d freeze=%0d row=%0d accepted=%0d stalled=%0d prefix=%0d rejected=%0d held_recovery_bytes=188",
                     dir, first_offer, last_accept, ingress_done, row, sent, stalled_accept, prefix, rejected);
        end else begin
            in_valid = 0;
            while (!encoded_done) @(negedge clk);
            ingress_done = edge_id;
            if (written != meta[0] || prefix != meta[0] || coded_rows !== flags[0] || sent != PIXELS/4)
                $fatal(1, "bad total encoding written=%0d prefix=%0d accepts=%0d", written, prefix, sent);
            if (stalled_accept != (stretch ? 7 : 0))
                $fatal(1, "incorrect stalled input count got=%0d", stalled_accept);
            read_mode = 1;
            read_start = 1;
            reader_started = edge_id+1;
            @(negedge clk);
            read_start = 0;
            while (!decoded_done) begin
                group_ready = !stretch || (edge_id % 9 != 0);
                @(negedge clk);
            end
            reader_done = edge_id;
            if (groups != 1024) $fatal(1, "missing decoded groups %0d", groups);
            $display("PASS CODEC case=%s prefix=%0d accepts=%0d stalled=%0d ingress_edges=%0d decoder_edges=%0d groups=%0d peak=%0d",
                     dir, prefix, sent, stalled_accept, ingress_done-first_offer+1,
                     reader_done-reader_started, groups, peak);
        end
        $finish;
    end
endmodule
