// C19 12-pixel frame records. The writer and reader take exclusive turns on
// the 19 hot banks. Bank index is the byte cursor modulo 19, word is cursor/19.
package sce79_codec_format;
    function automatic integer block_bytes(input logic [2:0] code, input integer n);
        return code == 7 ? n : 1 + (int'(code) * n + 7) / 8;
    endfunction

    function automatic logic [2:0] block_code(input logic [7:0] span, input integer n);
        integer k;
        k = 0;
        for (integer i = 0; i < 8; i++)
            if (span[i]) k = i + 1;
        return (k >= 7 || 1 + (k * n + 7) / 8 >= n) ? 3'd7 : 3'(k);
    endfunction
endpackage

module sce79_encode_ingress (
    input  logic           i_clk, i_rst,
    input  logic [31:0]    i_data,
    input  logic           i_valid,
    output logic           o_ready,
    input  logic           i_write_grant,
    output logic [18:0]    o_write_mask,
    output logic [189:0]   o_write_word,
    output logic [151:0]   o_write_byte,
    output logic           o_done, o_overflow,
    output logic [14:0]    o_prefix,
    output logic [7:0]     o_row,
    output logic [7:0]     o_rejected_bytes,
    output logic [127:0]   o_coded_rows,
    input  logic [7:0]     i_recover_column,
    output logic [7:0]     o_recover_byte
);
    import sce79_codec_format::*;

    logic [7:0] line [0:187];
    logic [5:0] beat;
    logic [3:0] in_block;
    logic [1:0] beat_in_block;
    logic [7:0] min_byte, max_byte;
    logic [47:0] headers, finished_headers;
    logic [7:0] body_bytes;
    logic draining, literal_row;
    logic [3:0] send_block;
    logic [4:0] bank_cursor;
    logic [9:0] word_cursor;
    logic [7:0] beat_lo, beat_hi, range_lo, range_hi;
    logic [2:0] next_code, send_code;
    logic [47:0] header_next;
    integer end_length, send_n, prefix_n, chunk_n;
    logic [7:0] send_min;
    logic [95:0] suffix_pack;
    logic [143:0] chunk;
    logic write_fire;
    integer lo_index;

    always_comb begin
        beat_lo = 8'hff;
        beat_hi = 8'h00;
        for (integer i = 0; i < 4; i++) begin
            if (i_data[31-i*8-:8] < beat_lo) beat_lo = i_data[31-i*8-:8];
            if (i_data[31-i*8-:8] > beat_hi) beat_hi = i_data[31-i*8-:8];
        end
        range_lo = beat_lo < min_byte ? beat_lo : min_byte;
        range_hi = beat_hi > max_byte ? beat_hi : max_byte;
        next_code = block_code(range_hi - range_lo, in_block == 15 ? 8 : 12);
        header_next = headers;
        header_next[3*in_block+:3] = next_code;
        end_length = 6 + int'(body_bytes) + block_bytes(next_code, in_block == 15 ? 8 : 12);

        send_n = send_block == 15 ? 8 : 12;
        prefix_n = send_block == 0 && !literal_row ? 6 : 0;
        send_code = literal_row ? 3'd7 : finished_headers[3*send_block+:3];
        chunk_n = prefix_n + block_bytes(send_code, send_n);
        lo_index = 12 * int'(send_block);
        send_min = 8'hff;
        suffix_pack = '0;
        chunk = '0;
        if (prefix_n != 0) chunk[47:0] = finished_headers;
        for (integer j = 0; j < 12; j++)
            if (j < send_n && line[lo_index+j] < send_min) send_min = line[lo_index+j];
        if (send_code == 7) begin
            for (integer j = 0; j < 12; j++)
                if (j < send_n) chunk[8*(prefix_n+j)+:8] = line[lo_index+j];
        end else begin
            for (integer j = 0; j < 12; j++)
                if (j < send_n)
                    suffix_pack = suffix_pack | (96'(line[lo_index+j] - send_min) << (int'(send_code)*j));
            chunk[8*prefix_n+:8] = send_min;
            for (integer j = 0; j < 9; j++)
                chunk[8*(prefix_n+1+j)+:8] = suffix_pack[8*j+:8];
        end

        o_write_mask = '0;
        o_write_word = '0;
        o_write_byte = '0;
        for (integer j = 0; j < 18; j++) begin
            integer linear, bank;
            linear = int'(bank_cursor) + j;
            bank = linear < 19 ? linear : linear - 19;
            if (draining && j < chunk_n) begin
                o_write_mask[bank] = 1'b1;
                o_write_word[10*bank+:10] = word_cursor + 10'(linear >= 19);
                o_write_byte[8*bank+:8] = chunk[8*j+:8];
            end
        end
        write_fire = draining && i_write_grant;
        // Combinational packing reads the old block before a coincident new
        // accepted word updates the row buffer on this edge.
        o_ready = !i_rst && !o_overflow && o_row < 128 &&
                  (!draining || in_block < send_block ||
                   (in_block == send_block && write_fire));
        o_done = o_row == 128 && !draining;
        o_recover_byte = o_overflow && i_recover_column < 188 ? line[i_recover_column] : '0;
    end

    always_ff @(posedge i_clk) begin
        if (i_rst) begin
            o_row <= 0;
            beat <= 0;
            in_block <= 0;
            beat_in_block <= 0;
            min_byte <= 8'hff;
            max_byte <= 0;
            headers <= 0;
            finished_headers <= 0;
            body_bytes <= 0;
            o_coded_rows <= 0;
            o_prefix <= 0;
            o_rejected_bytes <= 0;
            o_overflow <= 0;
            draining <= 0;
            literal_row <= 0;
            send_block <= 0;
            bank_cursor <= 0;
            word_cursor <= 0;
        end else begin
            if (write_fire) begin
                if (int'(bank_cursor) + chunk_n >= 19) begin
                    bank_cursor <= 5'(int'(bank_cursor) + chunk_n - 19);
                    word_cursor <= word_cursor + 1'b1;
                end else bank_cursor <= 5'(int'(bank_cursor) + chunk_n);
                send_block <= send_block + 1'b1;
                if (send_block == 15) draining <= 1'b0;
            end
            if (o_ready && i_valid) begin
                for (integer i = 0; i < 4; i++) line[4*int'(beat)+i] <= i_data[31-i*8-:8];
                beat <= beat + 1'b1;
                beat_in_block <= beat_in_block + 1'b1;
                min_byte <= range_lo;
                max_byte <= range_hi;
                if (beat_in_block == 2) begin
                    in_block <= in_block + 1'b1;
                    beat_in_block <= 0;
                    min_byte <= 8'hff;
                    max_byte <= 0;
                    headers <= header_next;
                    body_bytes <= 8'(int'(body_bytes) + block_bytes(next_code, 12));
                end
                if (beat == 46) begin
                    integer row_bytes;
                    row_bytes = end_length <= 188 ? end_length : 188;
                    if (int'(o_prefix) + row_bytes > 18240) begin
                        o_overflow <= 1'b1;
                        o_rejected_bytes <= 8'(row_bytes);
                    end else begin
                        o_coded_rows[o_row[6:0]] <= end_length <= 188;
                        o_prefix <= 15'(int'(o_prefix) + row_bytes);
                        o_row <= o_row + 1'b1;
                        draining <= 1'b1;
                        send_block <= 0;
                        finished_headers <= header_next;
                        literal_row <= end_length > 188;
                        beat <= 0;
                        in_block <= 0;
                        beat_in_block <= 0;
                        min_byte <= 8'hff;
                        max_byte <= 0;
                        headers <= 0;
                        body_bytes <= 0;
                    end
                end
            end
        end
    end
endmodule

module sce79_read_frame (
    input  logic           i_clk, i_rst, i_start,
    input  logic [14:0]    i_prefix,
    input  logic [127:0]   i_coded_rows,
    input  logic           i_fetch_grant,
    output logic [18:0]    o_read_mask,
    output logic [9:0]     o_read_word,
    input  logic [18:0]    i_q_valid,
    input  logic [151:0]   i_q_data,
    input  logic           i_group_ready,
    output logic           o_group_valid, o_done,
    output logic [6:0]     o_y,
    output logic [2:0]     o_k,
    output logic [191:0]   o_pixels,
    output logic [7:0]     o_reserved
);
    import sce79_codec_format::*;

    localparam integer CAPACITY = 152;
    logic [7:0] fifo [0:7][0:18];
    logic [2:0] head_packet, tail_packet;
    logic [4:0] head_offset;
    logic [7:0] buffered, pending;
    logic [14:0] fetched;
    logic [47:0] header, new_header;
    logic header_valid, header_loaded, active, group_fire, fetch_fire, final_group;
    logic [7:0] window [0:29];
    logic [2:0] code [0:1];
    logic [95:0] body [0:1];
    integer total_ready, q_bytes, n [0:1], len [0:1], offset [0:1];
    integer consumed, new_head, next_row, send_len, total_post;

    always_comb begin
        q_bytes = 0;
        for (integer b = 0; b < 19; b++)
            if (i_q_valid[b]) q_bytes = q_bytes + 1;
        for (integer j = 0; j < 30; j++) begin
            integer pos, tile, lane;
            pos = int'(head_offset) + j;
            tile = (int'(head_packet) + pos/19) % 8;
            lane = pos % 19;
            window[j] = '0;
            if (j < int'(buffered)) window[j] = fifo[tile][lane];
            else if (j-int'(buffered) < q_bytes) window[j] = i_q_data[8*(j-int'(buffered))+:8];
        end
        total_ready = int'(buffered) + q_bytes;
        code[0] = header[6*o_k+:3];
        code[1] = header[6*o_k+3+:3];
        n[0] = 12;
        n[1] = o_k == 7 ? 8 : 12;
        len[0] = block_bytes(code[0], n[0]);
        len[1] = block_bytes(code[1], n[1]);
        offset[0] = 0;
        offset[1] = len[0];
        o_group_valid = active && header_valid && total_ready >= len[0] + len[1];
        o_pixels = '0;
        for (integer j = 0; j < 2; j++) begin
            body[j] = '0;
            for (integer i = 1; i < 12; i++)
                if (i < len[j]) body[j][8*(i-1)+:8] = window[offset[j]+i];
            for (integer i = 0; i < 12; i++)
                if (i < n[j])
                    o_pixels[8*(12*j+i)+:8] = code[j] == 7 ? window[offset[j]+i] :
                        8'(int'(window[offset[j]]) +
                        (int'(body[j] >> (int'(code[j])*i)) & ((1 << int'(code[j]))-1)));
        end
        group_fire = o_group_valid && i_group_ready;
        final_group = group_fire && o_y == 127 && o_k == 7;
        consumed = group_fire ? len[0] + len[1] : 0;
        next_row = int'(o_y) + int'(group_fire && o_k == 7);
        header_loaded = 1'b0;
        new_header = '1;
        if (active && next_row < 128 && (!header_valid || (group_fire && o_k == 7))) begin
            if (!i_coded_rows[next_row]) header_loaded = 1'b1;
            else if (total_ready >= consumed+6) begin
                for (integer i = 0; i < 6; i++) new_header[8*i+:8] = window[consumed+i];
                consumed = consumed + 6;
                header_loaded = 1'b1;
            end
        end
        new_head = int'(head_offset) + consumed;
        total_post = int'(buffered) + int'(pending) - consumed;
        send_len = int'(i_prefix) - int'(fetched);
        if (send_len > 19) send_len = 19;
        o_read_mask = '0;
        if (active && send_len > 0 && total_post + send_len <= CAPACITY)
            for (integer b = 0; b < 19; b++)
                if (b < send_len) o_read_mask[b] = 1'b1;
        fetch_fire = i_fetch_grant && |o_read_mask;
        o_reserved = 8'(int'(buffered)+int'(pending));
    end

    always_ff @(posedge i_clk) begin
        if (i_rst || i_start) begin
            o_y <= 0;
            o_k <= 0;
            o_read_word <= 0;
            head_packet <= 0;
            head_offset <= 0;
            tail_packet <= 0;
            buffered <= 0;
            pending <= 0;
            fetched <= 0;
            header <= 0;
            header_valid <= 0;
            active <= !i_rst;
            o_done <= 0;
        end else if (active) begin
            if (q_bytes != 0) begin
                for (integer b = 0; b < 19; b++)
                    if (i_q_valid[b]) fifo[tail_packet][b] <= i_q_data[8*b+:8];
                tail_packet <= tail_packet + 1'b1;
            end
            buffered <= 8'(total_ready - consumed);
            pending <= 8'(int'(pending) - q_bytes + (fetch_fire ? send_len : 0));
            head_offset <= 5'(new_head % 19);
            head_packet <= head_packet + 3'(new_head/19);
            if (fetch_fire) begin
                o_read_word <= o_read_word + 1'b1;
                fetched <= 15'(int'(fetched) + send_len);
            end
            if (group_fire) begin
                o_k <= o_k + 1'b1;
                if (o_k == 7) begin
                    o_y <= o_y + 1'b1;
                    header_valid <= 0;
                end
            end
            if (header_loaded) begin
                header <= new_header;
                header_valid <= 1;
            end
            if (final_group) begin
                active <= 0;
                o_done <= 1;
            end
        end
    end
endmodule
