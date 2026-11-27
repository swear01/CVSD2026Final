// Enter only after the compressed writer and initial parent producer quiesce.
// The overflow row remains in the encoder line until it is committed here.
module sce79_recover_raw (
    input  logic          i_clk, i_rst, i_start,
    input  logic [14:0]   i_prefix,
    input  logic [6:0]    i_rejected_row,
    input  logic [127:0]  i_coded_rows,
    output logic [7:0]    o_recover_column,
    input  logic [7:0]    i_recover_byte,
    input  logic          i_valid,
    input  logic [31:0]   i_data,
    output logic          o_ready, o_busy, o_done,
    input  logic [23:0]   i_bank_ready,
    output logic [23:0]   o_bank_valid, o_bank_write,
    output logic [239:0]  o_bank_addr, o_bank_tag,
    output logic [191:0]  o_bank_data,
    input  logic [23:0]   i_bank_rsp_valid,
    input  logic [191:0]  i_bank_rsp_data,
    input  logic [239:0]  i_bank_rsp_tag
);
    import sce79_codec_format::block_bytes;

    localparam integer IMAGE_W = 188;
    localparam integer HOT_BYTES_PER_RAW_ROW = 152;
    localparam integer LENGTH_BASE = 188;
    localparam integer DEGREE_BASE = 316;
    localparam logic [7:0] MOVED = 8'hff;

    typedef enum logic [4:0] {
        IDLE, ZERO_DEGREE,
        META_ROW, META_HDR_R, META_HDR_Q, META_LEN_ACC, META_LEN_W, META_NEXT,
        EDGE_RANGE, EDGE_R, EDGE_Q, EDGE_W, MOVED_NEXT,
        FIND_R, FIND_Q, LENGTH_R, LENGTH_Q,
        DECODE_ROW, DECODE_HDR_R, DECODE_HDR_Q, GROUP_R, GROUP_Q, SCRATCH_W,
        COPY_R, COPY_Q, COPY_W, MOVED_W,
        FROZEN_W, RAW_INGRESS, DRAIN_ONE, DRAIN_TWO, DONE
    } state_t;
    typedef enum logic [1:0] {HOT, HOLE, RAW} space_t;

    state_t state;
    space_t space;
    logic [7:0] count, meta_row, chosen, moved_count, scan_row, dependency, last_dependency;
    logic [6:0] raw_row;
    logic [14:0] cursor, start_pos, length_sum;
    logic [7:0] row_length, degree, column;
    logic [47:0] header;
    logic [3:0] block_idx, pixel_idx;
    logic [95:0] body;
    logic [31:0] copy_data;
    logic removing_edge;

    logic [14:0] base;
    logic [6:0] dest_row;
    logic [3:0] width;
    logic req_state, req_write, accepts, response_ok;
    logic [23:0] mask;
    logic [239:0] addresses;
    logic [191:0] lane_data;
    logic [95:0] read_bytes;
    logic [31:0] bytes_to_write;
    logic [2:0] codec;
    logic [3:0] group_width, group_len;
    logic [95:0] body_shifted;
    logic [7:0] decoded, coded_delta;
    logic [31:0] swapped_input;
    logic [2:0] select_offset;
    logic [9:0] four_sum;
    integer encoded_word, encoded_bank, stop_pos;

    always_comb begin
        group_width = block_idx == 15 ? 4'd8 : 4'd12;
        codec = header[3*int'(block_idx)+:3];
        group_len = 4'(block_bytes(codec, int'(group_width)));
        body_shifted = body >> (8 + int'(codec)*int'(pixel_idx));
        coded_delta = body_shifted[7:0] & (8'hff >> (8-int'(codec)));
        decoded = codec == 7 ? body[8*int'(pixel_idx)+:8] : body[7:0] + coded_delta;
        for (integer i = 0; i < 4; i++)
            swapped_input[8*i+:8] = i_data[31-8*i-:8];
        stop_pos = int'(start_pos) + int'(row_length) - 1;
    end

    always_comb begin
        req_state = 0;
        req_write = 0;
        space = HOLE;
        base = '0;
        dest_row = raw_row;
        bytes_to_write = 0;
        width = 0;
        case (state)
            ZERO_DEGREE: begin
                base = 15'(DEGREE_BASE + int'(scan_row));
                width = count - scan_row >= 4 ? 4'd4 : 4'(count - scan_row);
                req_state = 1;
                req_write = 1;
            end
            META_HDR_R, META_HDR_Q, DECODE_HDR_R, DECODE_HDR_Q: begin
                space = HOT;
                base = cursor;
                width = 6;
                req_state = state == META_HDR_R || state == DECODE_HDR_R;
            end
            META_LEN_W: begin
                base = 15'(LENGTH_BASE + int'(meta_row));
                width = 1;
                bytes_to_write[7:0] = row_length;
                req_state = 1;
                req_write = 1;
            end
            EDGE_R, EDGE_Q, EDGE_W: begin
                base = 15'(DEGREE_BASE + int'(dependency));
                width = 1;
                bytes_to_write[7:0] = degree;
                req_state = state == EDGE_W ||
                            (state == EDGE_R && dependency <= last_dependency &&
                             dependency < count && dependency != (removing_edge ? chosen : meta_row));
                req_write = state == EDGE_W;
            end
            FIND_R, FIND_Q: begin
                base = 15'(DEGREE_BASE + int'(scan_row));
                width = count - scan_row >= 4 ? 4'd4 : 4'(count - scan_row);
                req_state = state == FIND_R;
            end
            LENGTH_R, LENGTH_Q: begin
                base = 15'(LENGTH_BASE + int'(scan_row));
                width = 4;
                if (chosen - scan_row < 3) width = 4'(chosen - scan_row + 1);
                req_state = state == LENGTH_R;
            end
            GROUP_R, GROUP_Q: begin
                space = HOT;
                base = cursor;
                width = group_len;
                req_state = state == GROUP_R;
            end
            SCRATCH_W: begin
                base = 15'(12*int'(block_idx) + int'(pixel_idx));
                bytes_to_write[7:0] = decoded;
                width = 1;
                req_state = 1;
                req_write = 1;
            end
            COPY_R, COPY_Q: begin
                base = {7'b0,column};
                width = 4;
                req_state = state == COPY_R;
            end
            COPY_W, FROZEN_W, RAW_INGRESS: begin
                space = RAW;
                base = {7'b0,column};
                width = state == FROZEN_W ? 4'd1 : 4'd4;
                if (state == COPY_W) begin
                    dest_row = chosen[6:0];
                    bytes_to_write = copy_data;
                end else if (state == FROZEN_W)
                    bytes_to_write[7:0] = i_recover_byte;
                else bytes_to_write = swapped_input;
                req_state = state != RAW_INGRESS || i_valid;
                req_write = 1;
            end
            MOVED_W: begin
                base = 15'(DEGREE_BASE + int'(chosen));
                width = 1;
                bytes_to_write[7:0] = MOVED;
                req_state = 1;
                req_write = 1;
            end
            default: ;
        endcase
    end

    always_comb begin
        mask = 0;
        addresses = 0;
        lane_data = 0;
        read_bytes = 0;
        encoded_word = int'(base)/19;
        encoded_bank = int'(base)%19;
        for (integer i = 0; i < 12; i++) begin
            integer b, w, linear;
            linear = int'(base) + i;
            case (space)
                HOT: begin
                    b = encoded_bank + i;
                    w = encoded_word;
                    if (b >= 19) begin b = b - 19; w = w + 1; end
                end
                HOLE: begin b = 20 + (linear % 4); w = 8*(linear / 4) + 7; end
                default: begin b = linear % 24; w = 8*int'(dest_row) + linear / 24; end
            endcase
            if (i < int'(width)) begin
                mask[b] = 1;
                addresses[10*b+:10] = 10'(w);
                if (i < 4) lane_data[8*b+:8] = bytes_to_write[8*i+:8];
                read_bytes[8*i+:8] = i_bank_rsp_data[8*b+:8];
            end
        end
        accepts = !i_rst && req_state && |mask && !(|(mask & ~i_bank_ready));
        response_ok = |mask && i_bank_rsp_valid == mask;
        for (integer b = 0; b < 24; b++)
            if (mask[b] && i_bank_rsp_tag[10*b+:10] != addresses[10*b+:10])
                response_ok = 0;
        o_bank_valid = accepts ? mask : 0;
        o_bank_write = req_write ? mask : 0;
        o_bank_addr = addresses;
        o_bank_tag = addresses;
        o_bank_data = lane_data;

        o_ready = state == RAW_INGRESS && !i_rst && !(|(mask & ~i_bank_ready));
        o_busy = state != IDLE && state != DONE;
        o_done = state == DONE;
    end

    assign o_recover_column = column;

    always_comb begin
        select_offset = 4;
        four_sum = 0;
        for (integer i = 0; i < 4; i++) begin
            if (i < int'(width)) begin
                if (read_bytes[8*i+:8] == 0 && select_offset == 4) select_offset = 3'(i);
                four_sum = four_sum + 10'(read_bytes[8*i+:8]);
            end
        end
    end

    always_ff @(posedge i_clk) begin
        if (i_rst) begin
            state <= IDLE;
            count <= 0;
            meta_row <= 0;
            chosen <= 0;
            moved_count <= 0;
            scan_row <= 0;
            dependency <= 0;
            last_dependency <= 0;
            raw_row <= 0;
            cursor <= 0;
            start_pos <= 0;
            length_sum <= 0;
            row_length <= 0;
            degree <= 0;
            column <= 0;
            header <= 0;
            block_idx <= 0;
            pixel_idx <= 0;
            body <= 0;
            copy_data <= 0;
            removing_edge <= 0;
        end else begin
            case (state)
                IDLE: if (i_start) begin
                    count <= {1'b0,i_rejected_row};
                    raw_row <= i_rejected_row;
                    state <= i_rejected_row == 0 ? FROZEN_W : ZERO_DEGREE;
                end
                ZERO_DEGREE: if (accepts) begin
                    scan_row <= scan_row + 8'(width);
                    if (scan_row + 8'(width) == count) state <= META_ROW;
                end
                META_ROW: begin
                    if (i_coded_rows[meta_row[6:0]]) state <= META_HDR_R;
                    else begin
                        row_length <= 8'd188;
                        state <= META_LEN_W;
                    end
                end
                META_HDR_R: if (accepts) state <= META_HDR_Q;
                META_HDR_Q: if (response_ok) begin
                    header <= read_bytes[47:0];
                    row_length <= 6;
                    block_idx <= 0;
                    state <= META_LEN_ACC;
                end
                META_LEN_ACC: begin
                    row_length <= row_length + 8'(group_len);
                    block_idx <= block_idx + 1'b1;
                    if (block_idx == 15) state <= META_LEN_W;
                end
                META_LEN_W: if (accepts) begin
                    start_pos <= cursor;
                    removing_edge <= 0;
                    state <= EDGE_RANGE;
                end
                EDGE_RANGE: begin
                    dependency <= 8'(int'(start_pos)/HOT_BYTES_PER_RAW_ROW);
                    last_dependency <= 8'(stop_pos/HOT_BYTES_PER_RAW_ROW);
                    state <= EDGE_R;
                end
                EDGE_R: begin
                    if (dependency > last_dependency || dependency >= count)
                        state <= removing_edge ? MOVED_NEXT : META_NEXT;
                    else if (dependency == (removing_edge ? chosen : meta_row))
                        dependency <= dependency + 1'b1;
                    else if (accepts) state <= EDGE_Q;
                end
                EDGE_Q: if (response_ok) begin
                    degree <= removing_edge ? read_bytes[7:0] - 1'b1 : read_bytes[7:0] + 1'b1;
                    state <= EDGE_W;
                end
                EDGE_W: if (accepts) begin
                    dependency <= dependency + 1'b1;
                    state <= EDGE_R;
                end
                META_NEXT: begin
                    cursor <= cursor + 15'(row_length);
                    meta_row <= meta_row + 1'b1;
                    if (meta_row + 1'b1 == count) begin
                        scan_row <= 0;
                        state <= FIND_R;
                    end else state <= META_ROW;
                end
                FIND_R: if (accepts) state <= FIND_Q;
                FIND_Q: if (response_ok) begin
                    if (select_offset < 4) begin
                        chosen <= scan_row + 8'(select_offset);
                        scan_row <= 0;
                        length_sum <= 0;
                        state <= LENGTH_R;
                    end else begin
                        scan_row <= scan_row + 8'(width);
                        state <= FIND_R;
                    end
                end
                LENGTH_R: if (accepts) state <= LENGTH_Q;
                LENGTH_Q: if (response_ok) begin
                    if (int'(scan_row) + int'(width) == int'(chosen) + 1) begin
                        row_length <= read_bytes[8*(int'(width)-1)+:8];
                        start_pos <= length_sum + 15'(four_sum) - 15'(read_bytes[8*(int'(width)-1)+:8]);
                        cursor <= length_sum + 15'(four_sum) - 15'(read_bytes[8*(int'(width)-1)+:8]);
                        state <= DECODE_ROW;
                    end else begin
                        length_sum <= length_sum + 15'(four_sum);
                        scan_row <= scan_row + 8'(width);
                        state <= LENGTH_R;
                    end
                end
                DECODE_ROW: begin
                    block_idx <= 0;
                    if (i_coded_rows[chosen[6:0]]) state <= DECODE_HDR_R;
                    else begin
                        header <= '1;
                        state <= GROUP_R;
                    end
                end
                DECODE_HDR_R: if (accepts) state <= DECODE_HDR_Q;
                DECODE_HDR_Q: if (response_ok) begin
                    header <= read_bytes[47:0];
                    cursor <= cursor + 15'd6;
                    state <= GROUP_R;
                end
                GROUP_R: if (accepts) state <= GROUP_Q;
                GROUP_Q: if (response_ok) begin
                    body <= read_bytes;
                    cursor <= cursor + 15'(group_len);
                    pixel_idx <= 0;
                    state <= SCRATCH_W;
                end
                SCRATCH_W: if (accepts) begin
                    pixel_idx <= pixel_idx + 1'b1;
                    if (pixel_idx + 1'b1 == group_width) begin
                        block_idx <= block_idx + 1'b1;
                        if (block_idx == 15) begin
                            column <= 0;
                            state <= COPY_R;
                        end else state <= GROUP_R;
                    end
                end
                COPY_R: if (accepts) state <= COPY_Q;
                COPY_Q: if (response_ok) begin
                    copy_data <= read_bytes[31:0];
                    state <= COPY_W;
                end
                COPY_W: if (accepts) begin
                    column <= column + 8'd4;
                    state <= column == IMAGE_W-4 ? MOVED_W : COPY_R;
                end
                MOVED_W: if (accepts) begin
                    removing_edge <= 1;
                    state <= EDGE_RANGE;
                end
                MOVED_NEXT: begin
                    moved_count <= moved_count + 1'b1;
                    scan_row <= 0;
                    column <= 0;
                    state <= moved_count + 1'b1 == count ? FROZEN_W : FIND_R;
                end
                FROZEN_W: if (accepts) begin
                    column <= column + 1'b1;
                    if (column == IMAGE_W-1) begin
                        column <= 0;
                        raw_row <= raw_row + 1'b1;
                        state <= raw_row == 127 ? DRAIN_ONE : RAW_INGRESS;
                    end
                end
                RAW_INGRESS: if (accepts) begin
                    column <= column + 8'd4;
                    if (column == IMAGE_W-4) begin
                        column <= 0;
                        raw_row <= raw_row + 1'b1;
                        if (raw_row == 127) state <= DRAIN_ONE;
                    end
                end
                DRAIN_ONE: state <= DRAIN_TWO;
                DRAIN_TWO: state <= DONE;
                default: ;
            endcase
        end
    end

`ifndef SYNTHESIS
    always @(posedge i_clk) begin
        if (!i_rst) begin
            if (state == META_NEXT && meta_row + 1'b1 == count &&
                int'(cursor) + int'(row_length) != int'(i_prefix))
                $fatal(1, "SCE79 recovery metadata reconstructs wrong prefix");
            if (state == EDGE_Q && response_ok &&
                (read_bytes[7:0] == MOVED || (removing_edge && read_bytes[7:0] == 0)))
                $fatal(1, "SCE79 recovery removed an already retired/empty dependency");
            if (state == FIND_Q && response_ok && select_offset == 4 &&
                scan_row + 8'(width) == count)
                $fatal(1, "SCE79 recovery dependency cycle");
            if (state == MOVED_W && int'(cursor) != int'(start_pos) + int'(row_length))
                $fatal(1, "SCE79 recovery decoded a record of incorrect length");
        end
    end
`endif
endmodule
