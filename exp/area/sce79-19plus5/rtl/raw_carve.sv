// Raw continuation after the ordered migration. Pixels at (y,x) use
// bank=x%24, word=8*y+x/24. Recompute a DP prefix per 8-row traceback tile,
// saving only that tile's parents in the four holes of each physical row.
module sce79_raw_carve (
    input  logic         i_clk, i_rst, i_start,
    input  logic [7:0]   i_seam_num,
    input  logic [23:0]  i_bank_ready,
    input  logic [23:0]  i_bank_rsp_valid,
    input  logic [191:0] i_bank_rsp_data,
    input  logic [239:0] i_bank_rsp_tag,
    output logic [23:0]  o_bank_valid, o_bank_write,
    output logic [239:0] o_bank_addr, o_bank_tag,
    output logic [191:0] o_bank_data,
    output logic         o_out_valid,
    output logic [31:0]  o_out_data,
    output logic         o_done
);
    typedef enum logic [3:0] {
        IDLE, READ_ROW, DP_ROW, WRITE_PARENTS, BOTTOM, TRACE_REQ, TRACE_Q,
        COMPACT, WRITE_ROW, OUTPUT_ROW, DONE
    } state_t;
    typedef enum logic [1:0] { FORWARD, UPDATE, EMIT } row_job_t;
    state_t state;
    row_job_t job;

    logic [7:0] width, remaining;
    logic [6:0] tile_hi, row, trace_y;
    logic [7:0] trace_x;
    logic selected_row;
    logic [7:0] pixels [0:1][0:187];
    logic [15:0] costs [0:187];
    logic [7:0] parent_row [0:46];
    logic [7:0] seams [0:127];

    logic [3:0] rd_issue, rd_take, wr_word;
    logic [7:0] column;
    logic [5:0] parent_idx;
    logic [15:0] old_left, best_value;
    logic [7:0] best_x;

    logic [7:0] carry [0:2];
    logic [1:0] carry_size;

    logic [23:0] mask;
    logic write_cmd, accepted, trace_selected;
    logic [15:0] dp_value [0:3];
    logic [7:0] dp_dirs, compact_byte [0:3];
    logic [15:0] left_next, min_value_next;
    logic [7:0] min_x_next;
    logic [9:0] trace_addr;
    logic [4:0] trace_bank;
    logic [1:0] trace_direction;
    integer word_count, bytes_per_parent_row, emit_count, emit_next;

    function automatic logic [7:0] abs_diff(input logic [7:0] a, b);
        return a > b ? a - b : b - a;
    endfunction

    always_comb begin
        word_count = (int'(width) + 23) / 24;
        bytes_per_parent_row = (int'(width) + 3) / 4;
        emit_count = 4 - int'(carry_size);
        emit_next = int'(column) + emit_count;
    end

    always_comb begin : data_path
        integer x, upper, right, left, old, side, best;
        logic [1:0] direction;
        dp_dirs = 0;
        left_next = old_left;
        min_value_next = best_value;
        min_x_next = best_x;
        for (integer i = 0; i < 4; i++) begin
            x = int'(column) + i;
            dp_value[i] = 0;
            compact_byte[i] = 0;
            if (state == DP_ROW && x < int'(width)) begin
                upper = int'(pixels[!selected_row][x]);
                left = int'(pixels[selected_row][x == 0 ? int'(width)-1 : x-1]);
                right = int'(pixels[selected_row][x+1 == int'(width) ? 0 : x+1]);
                old = row == 1 ? 0 : int'(costs[x]);
                best = old;
                direction = 0;
                if (x != 0) begin
                    side = int'(left_next) + int'(abs_diff(8'(upper), 8'(left)));
                    if (side < best) begin
                        best = side;
                        direction = 1;
                    end
                end
                if (x+1 < int'(width)) begin
                    side = (row == 1 ? 0 : int'(costs[x+1])) +
                           int'(abs_diff(8'(upper), 8'(right)));
                    if (side < best) begin
                        best = side;
                        direction = 2;
                    end
                end
                dp_value[i] = 16'(best + int'(abs_diff(8'(right), 8'(left))));
                dp_dirs[2*i+:2] = direction;
                left_next = 16'(old);
            end
            if (state == BOTTOM && x < int'(width) && costs[x] < min_value_next) begin
                min_value_next = costs[x];
                min_x_next = 8'(x);
            end
            if (state == COMPACT && x < int'(width)-1)
                compact_byte[i] = pixels[0][x + int'(x >= int'(seams[row]))];
        end
    end

    // Disjoint command groups share the physical bus. A whole selected group
    // accepts together, including a partial pixel word or a straddling parent quartet.
    always_comb begin : requests
        integer p, slot, bank;
        mask = 0;
        write_cmd = 0;
        o_bank_addr = 0;
        o_bank_data = 0;

        slot = int'(trace_y[2:0]) * bytes_per_parent_row + int'(trace_x[7:2]);
        trace_addr = {7'(slot/4), 3'b111};
        trace_bank = 5'(20 + slot % 4);

        case (state)
            READ_ROW: begin
                for (integer b = 0; b < 24; b++) begin
                    if (rd_issue < word_count && b + 24*int'(rd_issue) < int'(width)) begin
                        mask[b] = 1;
                        o_bank_addr[10*b+:10] = {row, rd_issue[2:0]};
                    end
                end
            end
            WRITE_PARENTS: begin
                write_cmd = 1;
                for (integer i = 0; i < 4; i++) begin
                    p = int'(parent_idx) + i;
                    if (p < bytes_per_parent_row) begin
                        slot = int'(row[2:0]) * bytes_per_parent_row + p;
                        bank = 20 + slot % 4;
                        mask[bank] = 1;
                        o_bank_addr[10*bank+:10] = {7'(slot/4), 3'b111};
                        o_bank_data[8*bank+:8] = parent_row[p];
                    end
                end
            end
            TRACE_REQ: begin
                if (trace_y != 0) begin
                    mask[trace_bank] = 1;
                    o_bank_addr[10*trace_bank+:10] = trace_addr;
                end
            end
            WRITE_ROW: begin
                write_cmd = 1;
                for (integer b = 0; b < 24; b++) begin
                    p = b + 24*int'(wr_word);
                    if (p < int'(width)-1) begin
                        mask[b] = 1;
                        o_bank_addr[10*b+:10] = {row, wr_word[2:0]};
                        o_bank_data[8*b+:8] = pixels[0][p];
                    end
                end
            end
            default: begin end
        endcase
        accepted = !i_rst && (|mask) && !(|(mask & ~i_bank_ready));
        o_bank_valid = accepted ? mask : '0;
        o_bank_write = write_cmd ? o_bank_valid : '0;
        o_bank_tag = o_bank_addr;
        trace_selected = state == TRACE_REQ && (trace_y == 0 || accepted);
        trace_direction = i_bank_rsp_data[8*trace_bank+2*trace_x[1:0]+:2];
    end

    always_comb begin : output_order
        o_done = state == DONE;
        o_out_valid = !i_rst && state == OUTPUT_ROW && emit_next <= int'(width);
        o_out_data = 0;
        for (integer i = 0; i < 4; i++) begin
            if (o_out_valid) begin
                if (i < int'(carry_size))
                    o_out_data[31-i*8-:8] = carry[i];
                else
                    o_out_data[31-i*8-:8] = pixels[0][int'(column)+i-int'(carry_size)];
            end
        end
    end

    always_ff @(posedge i_clk) begin
        if (i_rst) begin
            state <= IDLE;
            job <= FORWARD;
            width <= 0;
            remaining <= 0;
            row <= 0;
            tile_hi <= 127;
            trace_x <= 0;
            trace_y <= 0;
            selected_row <= 0;
            rd_issue <= 0;
            rd_take <= 0;
            wr_word <= 0;
            column <= 0;
            parent_idx <= 0;
            old_left <= 0;
            best_value <= 16'hffff;
            best_x <= 0;
            carry_size <= 0;
        end else begin
            case (state)
                IDLE, DONE: begin
                    if (i_start) begin
                        width <= 188;
                        remaining <= i_seam_num;
                        row <= 0;
                        tile_hi <= 127;
                        selected_row <= 0;
                        rd_issue <= 0;
                        rd_take <= 0;
                        carry_size <= 0;
                        job <= FORWARD;
                        state <= READ_ROW;
                    end
                end
                READ_ROW: begin
                    if (accepted) rd_issue <= rd_issue + 1'b1;
                    if (|i_bank_rsp_valid) begin
                        for (integer b = 0; b < 24; b++) begin
                            if (i_bank_rsp_valid[b])
                                pixels[selected_row][24*int'(rd_take)+b] <= i_bank_rsp_data[8*b+:8];
                        end
                        rd_take <= rd_take + 1'b1;
                        if (int'(rd_take)+1 == word_count) begin
                            rd_issue <= 0;
                            rd_take <= 0;
                            column <= 0;
                            old_left <= 0;
                            case (job)
                                FORWARD: begin
                                    if (row == 0) begin
                                        row <= 1;
                                        selected_row <= !selected_row;
                                    end else state <= DP_ROW;
                                end
                                UPDATE: state <= COMPACT;
                                EMIT: state <= OUTPUT_ROW;
                                default: state <= IDLE;
                            endcase
                        end
                    end
                end
                DP_ROW: begin
                    for (integer i = 0; i < 4; i++) begin
                        if (int'(column)+i < int'(width))
                            costs[int'(column)+i] <= dp_value[i];
                    end
                    old_left <= left_next;
                    if (row[6:3] == tile_hi[6:3])
                        parent_row[column[7:2]] <= dp_dirs;
                    column <= column + 8'd4;
                    if (int'(column)+4 >= int'(width)) begin
                        if (row[6:3] == tile_hi[6:3]) begin
                            parent_idx <= 0;
                            state <= WRITE_PARENTS;
                        end else begin
                            row <= row + 1'b1;
                            selected_row <= !selected_row;
                            state <= READ_ROW;
                        end
                    end
                end
                WRITE_PARENTS: begin
                    if (accepted) begin
                        parent_idx <= parent_idx + 6'd4;
                        if (int'(parent_idx)+4 >= bytes_per_parent_row) begin
                            if (row == tile_hi) begin
                                trace_y <= tile_hi;
                                if (tile_hi == 127) begin
                                    column <= 0;
                                    best_value <= 16'hffff;
                                    best_x <= 0;
                                    state <= BOTTOM;
                                end else state <= TRACE_REQ;
                            end else begin
                                row <= row + 1'b1;
                                selected_row <= !selected_row;
                                state <= READ_ROW;
                            end
                        end
                    end
                end
                BOTTOM: begin
                    best_value <= min_value_next;
                    best_x <= min_x_next;
                    column <= column + 8'd4;
                    if (int'(column)+4 >= int'(width)) begin
                        trace_x <= min_x_next;
                        state <= TRACE_REQ;
                    end
                end
                TRACE_REQ: begin
                    if (trace_selected) begin
                        seams[trace_y] <= trace_x;
                        if (trace_y == 0) begin
                            row <= 0;
                            selected_row <= 0;
                            job <= UPDATE;
                            state <= READ_ROW;
                        end else state <= TRACE_Q;
                    end
                end
                TRACE_Q: begin
                    if (i_bank_rsp_valid[trace_bank]) begin
                        if (trace_direction == 1) trace_x <= trace_x - 1'b1;
                        if (trace_direction == 2) trace_x <= trace_x + 1'b1;
                        trace_y <= trace_y - 1'b1;
                        if (trace_y[2:0] == 0) begin
                            tile_hi <= tile_hi - 7'd8;
                            row <= 0;
                            selected_row <= 0;
                            state <= READ_ROW;
                        end else state <= TRACE_REQ;
                    end
                end
                COMPACT: begin
                    for (integer i = 0; i < 4; i++) begin
                        if (int'(column)+i < int'(width)-1)
                            pixels[0][int'(column)+i] <= compact_byte[i];
                    end
                    column <= column + 8'd4;
                    if (int'(column)+4 >= int'(width)-1) begin
                        wr_word <= 0;
                        state <= WRITE_ROW;
                    end
                end
                WRITE_ROW: begin
                    if (accepted) begin
                        wr_word <= wr_word + 1'b1;
                        if (24*(int'(wr_word)+1) >= int'(width)-1) begin
                            row <= row + 1'b1;
                            state <= READ_ROW;
                            if (row == 127) begin
                                width <= width - 1'b1;
                                remaining <= remaining - 1'b1;
                                tile_hi <= 127;
                                job <= remaining == 1 ? EMIT : FORWARD;
                            end
                        end
                    end
                end
                OUTPUT_ROW: begin
                    if (o_out_valid) begin
                        column <= 8'(emit_next);
                        carry_size <= 0;
                        if (emit_next + 4 > int'(width)) begin
                            for (integer i = 0; i < 3; i++) begin
                                if (emit_next+i < int'(width))
                                    carry[i] <= pixels[0][emit_next+i];
                            end
                            carry_size <= 2'(int'(width)-emit_next);
                            row <= row + 1'b1;
                            state <= row == 127 ? DONE : READ_ROW;
                        end
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end

`ifndef SYNTHESIS
    // Q association is carried by the native wrapper. The sequencer never
    // reads image or parent bytes before their version's ordered commit.
    always @(posedge i_clk) begin
        if (!i_rst) begin
            if (i_start && (state == IDLE || state == DONE) &&
                (i_seam_num == 0 || i_seam_num > 32))
                $fatal(1, "invalid raw seam count %0d", i_seam_num);
            if (|i_bank_rsp_valid) begin
                case (state)
                    READ_ROW: begin
                        for (integer b = 0; b < 24; b++) begin
                            if (i_bank_rsp_valid[b] !== (24 * int'(rd_take) + b < int'(width)))
                                $fatal(1, "partial raw Q row=%0d word=%0d bank=%0d", row, rd_take, b);
                            if (i_bank_rsp_valid[b] && i_bank_rsp_tag[10*b+:10] !== {row, rd_take[2:0]})
                                $fatal(1, "stale raw Q row=%0d word=%0d bank=%0d", row, rd_take, b);
                        end
                    end
                    TRACE_Q: begin
                        if (i_bank_rsp_valid !== (24'b1 << trace_bank) ||
                            i_bank_rsp_tag[10*trace_bank+:10] !== trace_addr ||
                            trace_direction == 3 ||
                            (trace_direction == 1 && trace_x == 0) ||
                            (trace_direction == 2 && trace_x == width - 1'b1))
                            $fatal(1, "bad raw parent Q row=%0d x=%0d", trace_y, trace_x);
                    end
                    default: $fatal(1, "unexpected response state=%0d", state);
                endcase
            end
            if (state == OUTPUT_ROW && (!o_out_valid ||
                (row == 127 && emit_next + 4 > int'(width) && emit_next != int'(width))))
                $fatal(1, "raw egress pack row=%0d width=%0d column=%0d carry=%0d", row, width, column, carry_size);
        end
    end
`endif
endmodule
