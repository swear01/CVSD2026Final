// Address/value slice for raw old-to-new aperture overlap. The existing
// scheduler owns the times of raw word requests and chunk publication;
// no pixel mask, write address or write data is supplied by that scheduler.
module sce92_raw_wb (
    input  wire         clk, rst,
    input  wire         load_enable, in_valid,
    input  wire [31:0]  in_data,
    output wire         in_ready,
    input  wire [7:0]   stored_width, visible_width,
    input  wire [3:0]   read_words, visible_words,
    input  wire         wrp,
    input  wire         desc_valid,
    input  wire [6:0]   desc_row,
    input  wire [55:0]  desc_threshold,
    output wire         desc_ready,
    input  wire         rd_req, rd_repeat,
    input  wire [9:0]   rd_word,
    output wire         rd_ready,
    input  wire         publish_req,
    input  wire [9:0]   publish_word,
    output wire         publish_ready,
    output reg  [191:0] pixels,
    output reg  [23:0]  pixel_valid,
    output reg  [23:0]  write_mask,
    input  wire [23:0]  aux_write,
    input  wire [239:0] aux_addr,
    input  wire [191:0] aux_data,
    output wire         aperture_retired,
    output reg  [23:0]  pin_req, pin_write,
    output reg  [239:0] pin_addr,
    output reg  [191:0] pin_data
);
    reg [55:0] row_cut [0:1];
    reg [6:0] row_owner [0:1];
    reg [3:0] reads_issued [0:1], writes_published [0:1];
    reg [1:0] row_valid;
    assign desc_ready = !row_valid[desc_row[0]];

    reg [6:0] in_row;
    reg [2:0] in_chunk, in_part;
    assign in_ready = load_enable && !rst;

    // Four raw-word entries. Old Q feeds either resident bytes or the
    // same-edge forwarding path at t+3. No scattered byte write crossbar.
    reg [3:0] active, arrived;
    reg [9:0] held_word [0:3];
    reg [2:0] last_dest [0:3];
    reg [191:0] held_data [0:3];
    wire q_valid, pin_busy;
    wire [1:0] q_slot;
    wire [9:0] q_word;
    wire [191:0] q_data;
    assign aperture_retired = active == 0 && row_valid == 0 && !pin_busy;

    function automatic [7:0] base24(input [2:0] chunk);
        base24 = {chunk,4'b0} + {2'b0,chunk,3'b0};
    endfunction
    function automatic [2:0] chunk_of(input [7:0] col);
        chunk_of = col>=168 ? 7 : col>=144 ? 6 : col>=120 ? 5 : col>=96 ? 4 :
                   col>=72 ? 3 : col>=48 ? 2 : col>=24 ? 1 : 0;
    endfunction
    function automatic [2:0] prefix_rank(input [55:0] cuts, input [7:0] x);
        reg [6:0] le;
        for (integer i=0; i<7; i++) le[i] = cuts[8*i+:8] <= x;
        casez (le)
            7'b1??????: prefix_rank = 7;
            7'b01?????: prefix_rank = 6;
            7'b001????: prefix_rank = 5;
            7'b0001???: prefix_rank = 4;
            7'b00001??: prefix_rank = 3;
            7'b000001?: prefix_rank = 2;
            7'b0000001: prefix_rank = 1;
            default:    prefix_rank = 0;
        endcase
    endfunction

    wire [6:0] out_row = publish_word[9:3];
    wire [2:0] out_chunk = publish_word[2:0];
    wire [7:0] out_base = base24(out_chunk);
    wire out_desc = row_valid[out_row[0]] && row_owner[out_row[0]] == out_row;
    wire [55:0] out_cut = row_cut[out_row[0]];
    reg [191:0] left_data, right_data, data_at_slot;
    reg left_valid, right_valid, lanes_ready;
    reg [3:0] releasable;
    wire row_finishing = publish_ready && publish_req && 4'(out_chunk)+4'd1 == visible_words;
    wire fire = publish_ready && publish_req;
    always @* begin
        left_data = 0;
        right_data = 0;
        left_valid = 0;
        right_valid = 0;
        releasable = 0;
        for (integer i=0; i<4; i++) begin
            data_at_slot = arrived[i] ? held_data[i] : q_data;
            if (active[i] && (arrived[i] || (q_valid && q_slot == i && q_word == held_word[i]))) begin
                if (held_word[i] == publish_word) begin
                    left_valid = 1;
                    left_data = data_at_slot;
                end
                if (out_chunk != 7 && held_word[i] == publish_word + 10'd1) begin
                    right_valid = 1;
                    right_data = data_at_slot;
                end
                if (held_word[i][9:3] == out_row && last_dest[i] <= out_chunk)
                    releasable[i] = 1;
            end
        end
    end
    wire [247:0] neighborhood = {right_data[55:0], left_data};
    always @* begin
        pixels = 0;
        pixel_valid = 0;
        write_mask = 0;
        lanes_ready = 1;
        for (integer lane=0; lane<24; lane++) begin
            reg [7:0] x;
            reg [2:0] delta;
            x = out_base + 8'(lane);
            delta = prefix_rank(out_cut, x);
            if (x < visible_width) begin
                // The selector is at most a seven-byte positive shift.
                for (integer i=0; i<8; i++)
                    if (delta == i)
                        pixels[8*lane+:8] = neighborhood[8*(lane+i)+:8];
                if (lane+int'(delta) < 24 ? !left_valid : !right_valid)
                    lanes_ready = 0;
                pixel_valid[lane] = 1;
                write_mask[lane] = wrp && delta != 0;
            end
        end
    end
    assign publish_ready = out_desc && lanes_ready &&
                           writes_published[out_row[0]] == 4'(out_chunk) &&
                           (4'(out_chunk)+4'd1 != visible_words || reads_issued[out_row[0]] == read_words);

    wire [6:0] old_row = rd_word[9:3];
    wire [2:0] old_chunk = rd_word[2:0];
    wire old_desc_bypass = desc_valid && desc_ready && desc_row == old_row;
    wire old_owner = old_desc_bypass ||
                     (row_valid[old_row[0]] && row_owner[old_row[0]] == old_row);
    wire [3:0] read_cursor = old_desc_bypass ? 4'd0 : reads_issued[old_row[0]];
    wire [7:0] rd_base = base24(old_chunk);
    wire [7:0] rd_stop = stored_width-rd_base >= 24 ? rd_base+8'd24 : stored_width;
    reg [2:0] before_start, before_end;
    wire [55:0] rd_cuts = old_desc_bypass ? desc_threshold : row_cut[old_row[0]];
    wire [23:0] old_bytes;
    for (genvar b=0; b<24; b=b+1) begin : clip
        assign old_bytes[b] = rd_base+8'(b) < stored_width;
    end
    always @* begin
        before_start = 0;
        before_end = 0;
        for (integer i=0; i<7; i++) begin
            reg [8:0] deleted_col;
            deleted_col = {1'b0,rd_cuts[8*i+:8]} + 9'(i);
            before_start = before_start + 3'(deleted_col < {1'b0,rd_base});
            before_end = before_end + 3'(deleted_col < {1'b0,rd_stop});
        end
    end
    wire [7:0] old_survivors = rd_stop-rd_base-8'(before_end-before_start);
    wire keep = old_survivors != 0;
    wire [2:0] tail_of_raw = chunk_of(rd_stop-8'd1-8'(before_end));
    wire [3:0] available = ~active | (fire ? releasable : 4'b0);
    wire [1:0] alloc = available[0] ? 0 : available[1] ? 1 : available[2] ? 2 : 3;
    wire [23:0] wb_bytes = fire ? write_mask : 24'd0;
    assign rd_ready = 4'(old_chunk) < read_words && !(|(old_bytes & (wb_bytes | aux_write))) &&
                      (rd_repeat || old_owner && read_cursor == 4'(old_chunk) &&
                       (!keep || |available));
    wire rd_fire = rd_req && rd_ready;

    always @* begin
        pin_req = aux_write;
        pin_write = aux_write;
        pin_addr = aux_addr;
        pin_data = aux_data;
        for (integer b=0; b<24; b++) begin
            if (load_enable && in_valid && in_ready && b/4 == in_part) begin
                pin_req[b] = 1;
                pin_write[b] = 1;
                pin_addr[10*b+:10] = {in_row,in_chunk};
                pin_data[8*b+:8] = in_data[31-8*(b%4)-:8];
            end
            if (rd_fire && old_bytes[b]) begin
                pin_req[b] = 1;
                pin_write[b] = 0;
                pin_addr[10*b+:10] = rd_word;
            end
            if (wb_bytes[b]) begin
                pin_req[b] = 1;
                pin_write[b] = 1;
                pin_addr[10*b+:10] = publish_word;
                pin_data[8*b+:8] = pixels[8*b+:8];
            end
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            row_valid <= 0;
            active <= 0;
            arrived <= 0;
            in_row <= 0;
            in_chunk <= 0;
            in_part <= 0;
        end else begin
            if (load_enable && in_valid && in_ready) begin
                if (in_chunk == 7 && in_part == 4) begin
                    in_row <= in_row+1'b1;
                    in_chunk <= 0;
                    in_part <= 0;
                end else if (in_part == 5) begin
                    in_chunk <= in_chunk+1'b1;
                    in_part <= 0;
                end else in_part <= in_part+1'b1;
            end
            if (desc_valid && desc_ready) begin
                row_valid[desc_row[0]] <= 1;
                row_owner[desc_row[0]] <= desc_row;
                row_cut[desc_row[0]] <= desc_threshold;
                reads_issued[desc_row[0]] <= 0;
                writes_published[desc_row[0]] <= 0;
            end
            if (q_valid) begin
                held_data[q_slot] <= q_data;
                arrived[q_slot] <= 1;
            end
            if (fire) begin
                for (integer i=0; i<4; i++)
                    if (releasable[i]) begin
                        active[i] <= 0;
                        arrived[i] <= 0;
                    end
                writes_published[out_row[0]] <= writes_published[out_row[0]]+1'b1;
                if (row_finishing) row_valid[out_row[0]] <= 0;
            end
            if (rd_fire && !rd_repeat) begin
                reads_issued[old_row[0]] <= read_cursor+1'b1;
                if (keep) begin
                    active[alloc] <= 1;
                    arrived[alloc] <= 0;
                    held_word[alloc] <= rd_word;
                    last_dest[alloc] <= tail_of_raw;
                end
            end
        end
    end

    sce92_raw_pins pins (
        .clk(clk), .rst(rst), .req(pin_req), .write(pin_write), .address(pin_addr), .data(pin_data),
        .read_issue(rd_fire && !rd_repeat && keep), .read_slot(alloc), .read_word(rd_word),
        .q_valid(q_valid), .q_slot(q_slot), .q_word(q_word), .q_data(q_data), .pin_busy(pin_busy)
    );

`ifndef SYNTHESIS
    always @(posedge clk) if (!rst) begin
        if (fire && |(wb_bytes & aux_write)) $fatal(1,"WB and AUX collided %0d",publish_word);
        if (q_valid && (!active[q_slot] || held_word[q_slot] != q_word))
            $fatal(1,"old Q outlived its reservation w=%0d",q_word);
    end
`endif
endmodule
