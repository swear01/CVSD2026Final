// Address/value slice for raw old-to-new aperture overlap. The existing
// scheduler owns the times of raw word requests and chunk publication;
// no pixel mask, write address or write data is supplied by that scheduler.
module sce94_raw_wb (
    input  wire         clk, rst,
    input  wire         credit_clear,
    input  wire [7:0]   credit_capacity,
    input  wire [3:0]   credit_born,
    input  wire         p0_enable, p0_publish,
    input  wire [23:0]  p0_read,
    input  wire [39:0]  p0_words,
    output wire         p0_ready, p0_complete,
    output wire [9:0]   p0_consumer,
    output wire [191:0] p0_current, p0_upper,
    output wire [15:0]  p0_halos,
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
    input  wire         rd_req,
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

    wire freeze_enter;
    sce94_wb_credit credit (.clk(clk), .clear(rst || credit_clear), .capacity(credit_capacity),
                             .born(credit_born), .grant(credit_clear ? 24'd0 : aux_write), .freeze_enter(freeze_enter));
    reg [6:0] in_row;
    reg [2:0] in_chunk, in_part;
    assign in_ready = load_enable && !rst;
    reg [1:0] ingress_valid;
    reg [31:0] ingress_first, ingress_last;
    wire ingress_write = ingress_valid[1];

    // Four raw-word entries. Old Q feeds either resident bytes or the
    // same-edge forwarding path at t+3. No scattered byte write crossbar.
    reg [3:0] active, arrived;
    reg [9:0] held_word [0:3];
    reg [2:0] last_dest [0:3];
    reg [191:0] held_data [0:1];
    reg [3:0] payload_sel;
    reg next_payload;
    reg [3:0] canceled;
    wire [3:0] freeze_cancel;
    wire q_valid, pin_busy;
    wire [1:0] q_slot;
    wire [9:0] q_word;
    wire [191:0] q_data;
    wire [23:0] p0_registered_read;
    wire [39:0] p0_registered_words;
    wire [23:0] p0_capture_cur, p0_capture_up;
    sce94_p0_lanes p0 (
        .clk(clk), .clear(rst), .enable(p0_enable), .pin_read(p0_registered_read), .pin_words(p0_registered_words),
        .publish(p0_publish), .q_data(q_data), .prior_tail(p0_current[191:184]), .capture_cur(p0_capture_cur),
        .capture_up(p0_capture_up), .consumer(p0_consumer), .ready(p0_ready), .complete(p0_complete), .halos(p0_halos)
    );
    assign aperture_retired = active == 0 && row_valid == 0 && !pin_busy && ingress_valid == 0;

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
    wire [191:0] left_data;
    wire [55:0] right_data;
    reg [2:0] left_src, right_src;
    reg left_valid, right_valid, lanes_ready;
    reg [3:0] releasable;
    wire row_finishing = publish_ready && publish_req && 4'(out_chunk)+4'd1 == visible_words;
    wire fire = publish_ready && publish_req;
    always @* begin
        left_src = 0;
        right_src = 0;
        left_valid = 0;
        right_valid = 0;
        releasable = 0;
        for (integer i=0; i<4; i++) begin
            if (active[i] && (arrived[i] || (q_valid && q_slot == i && q_word == held_word[i]))) begin
                if (held_word[i] == publish_word) begin
                    left_valid = 1;
                    left_src[arrived[i] ? {1'b0,payload_sel[i]} : 2'd2] = 1;
                end
                if (out_chunk != 7 && held_word[i] == publish_word + 10'd1) begin
                    right_valid = 1;
                    right_src[arrived[i] ? {1'b0,payload_sel[i]} : 2'd2] = 1;
                end
                if (held_word[i][9:3] == out_row && last_dest[i] <= out_chunk)
                    releasable[i] = 1;
            end
        end
    end
    wire [247:0] neighborhood = {right_data, left_data};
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
    wire rd_repeat;
    assign rd_ready = 4'(old_chunk) < read_words && !(|(old_bytes & (wb_bytes | aux_write))) &&
                      (rd_repeat || old_owner && read_cursor == 4'(old_chunk) &&
                       (!keep || |available));
    wire rd_fire = rd_req && rd_ready;
    reg repeat_match;
    reg [1:0] repeat_slot;
    always @* begin
        repeat_match=0;
        repeat_slot=0;
        for (integer i=0; i<4; i++) begin
            if (active[i] && canceled[i] && !arrived[i] && held_word[i]==rd_word) begin
                repeat_match=1;
                repeat_slot=2'(i);
            end
        end
    end
    assign rd_repeat = repeat_match;
    wire repeat_capture = rd_fire && repeat_match;
    wire wb_capture = q_valid && (!fire || !releasable[q_slot]);
    for (genvar bank=0; bank<24; bank=bank+1) begin : shared_capture
        wire [7:0] resident_cur = held_data[0][8*bank+:8];
        wire [7:0] resident_up = held_data[1][8*bank+:8];
        wire [7:0] returned = q_data[8*bank+:8];
        wire [2:0] cur_src = p0_enable ? {p0_capture_cur[bank],1'b0,!p0_capture_cur[bank]} : left_src;
        assign left_data[8*bank+:8] = (resident_cur & {8{cur_src[0]}}) |
                                      (resident_up & {8{cur_src[1]}}) | (returned & {8{cur_src[2]}});
        assign p0_current[8*bank+:8] = left_data[8*bank+:8];
        if (bank<7) begin : shared_halo
            wire [2:0] up_src = p0_enable ? {p0_capture_up[bank],!p0_capture_up[bank],1'b0} : right_src;
            assign right_data[8*bank+:8] = (resident_cur & {8{up_src[0]}}) |
                                           (resident_up & {8{up_src[1]}}) | (returned & {8{up_src[2]}});
            assign p0_upper[8*bank+:8] = right_data[8*bank+:8];
        end else begin : upper_only
            assign p0_upper[8*bank+:8] = p0_capture_up[bank] ? returned : resident_up;
        end
        always @(posedge clk) begin
            if (p0_capture_cur[bank] || wb_capture && !next_payload)
                held_data[0][8*bank+:8] <= q_data[8*bank+:8];
            if (p0_capture_up[bank] || wb_capture && next_payload)
                held_data[1][8*bank+:8] <= q_data[8*bank+:8];
        end
    end

    always @* begin
        pin_req = aux_write;
        pin_write = aux_write;
        pin_addr = aux_addr;
        pin_data = aux_data;
        for (integer b=0; b<24; b++) begin
            if (p0_enable && p0_read[b]) begin
                pin_req[b] = 1;
                pin_write[b] = 0;
                pin_addr[10*b+:10] = p0_words[10*(b/6)+:10];
            end
            if (ingress_write && b/4 == in_part) begin
                pin_req[b] = 1;
                pin_write[b] = 1;
                pin_addr[10*b+:10] = {in_row,in_chunk};
                pin_data[8*b+:8] = ingress_last[31-8*(b%4)-:8];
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
            next_payload <= 0;
            canceled <= 0;
            ingress_valid <= 0;
            in_row <= 0;
            in_chunk <= 0;
            in_part <= 0;
        end else begin
            ingress_valid <= {ingress_valid[0],in_valid && in_ready};
            if (in_valid && in_ready) ingress_first <= in_data;
            if (ingress_valid[0]) ingress_last <= ingress_first;
            if (ingress_write) begin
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
            for (integer i=0; i<4; i++)
                if (freeze_cancel[i]) canceled[i] <= 1;
            if (repeat_capture) canceled[repeat_slot] <= 0;
            if (q_valid) begin
                next_payload <= ~next_payload;
                if (wb_capture) begin
                    payload_sel[q_slot] <= next_payload;
                    arrived[q_slot] <= 1;
                end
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
                    canceled[alloc] <= 0;
                    held_word[alloc] <= rd_word;
                    last_dest[alloc] <= tail_of_raw;
                end
            end
        end
    end

    sce94_raw_pins pins (
        .clk(clk), .rst(rst), .freeze_enter(freeze_enter), .freeze_cancel(freeze_cancel), .req(pin_req), .write(pin_write), .address(pin_addr), .data(pin_data),
        .read_issue(rd_fire && !rd_repeat && keep || repeat_capture),
        .read_slot(rd_repeat ? repeat_slot : alloc), .read_word(rd_word),
        .q_valid(q_valid), .q_slot(q_slot), .q_word(q_word), .q_data(q_data), .pin_busy(pin_busy),
        .p0_enable(p0_enable), .p0_words(p0_words), .p0_registered_read(p0_registered_read),
        .p0_registered_words(p0_registered_words)
    );

`ifndef SYNTHESIS
    always @(posedge clk) if (!rst) begin
        if (|(freeze_cancel & (~active | arrived | canceled)))
            $fatal(1,"freeze attempted to cancel a nonpending old tag mask=%b",freeze_cancel);
        if (p0_enable && (rd_req || publish_req || q_valid || |active))
            $fatal(1,"p0/WB capture phase overlap");
        if (p0_enable && ((p0_read & aux_write) != 0 ||
             (ingress_write && (24'hf << (4*in_part)) & (p0_read | aux_write))))
            $fatal(1,"p0 bank command collision");
        if (q_valid && canceled[q_slot]) $fatal(1,"canceled Q reached capture word=%0d",q_word);
        if (fire && |(wb_bytes & aux_write)) $fatal(1,"WB and AUX collided %0d",publish_word);
        if (q_valid && (!fire || !releasable[q_slot])) begin
            for (integer i=0; i<4; i++) begin
                if (arrived[i] && payload_sel[i] == next_payload && (!fire || !releasable[i]))
                    $fatal(1,"TWO SLOT live alias Q word=%0d resident=%0d active=%b arrived=%b words=%0d/%0d/%0d/%0d publish=%0d:%0d",
                           q_word,held_word[i],active,arrived,held_word[0],held_word[1],held_word[2],held_word[3],fire,publish_word);
            end
        end
        if (q_valid && (!active[q_slot] || held_word[q_slot] != q_word))
            $fatal(1,"old Q outlived its reservation w=%0d",q_word);
    end
`endif
endmodule
