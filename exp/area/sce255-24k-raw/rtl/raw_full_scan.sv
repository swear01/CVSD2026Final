// The full RAW front end publishes compact63. Each actual map result
// releases its band to the live SRAM gather and mixed-G4 back end.
module sce255_raw_full_scan (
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
        IDLE, READ_ROW, DP_ROW, BOTTOM, WRITE_ROW=5, OUTPUT_ROW, DONE,
        MAP_START=11, MAP_WAIT, G4_START, G4_WAIT
    } state_t;
    typedef enum logic [1:0] { FORWARD, EMIT=2 } row_job_t;
    localparam int DP_LANES=24;
    import sce280_wb_layout::*;
    state_t state;
    row_job_t job;

    logic [7:0] width, remaining;
    logic [6:0] row;
    logic [7:0] anchors [0:8];
    logic [2:0] map_index;
    logic [7:0] map_column;
    logic [71:0] g4_anchors;
    logic [7:0]  band_disclosed;
    logic        g4_done, cone_done, cone_phase;
    logic [23:0] cone_r_valid, cone_r_grant, cone_q_valid, map_q_valid;
    logic [239:0] cone_r_addr;
    logic [6:0] cone_reserved;
    logic [4:0] cone_cells;
    logic [7:0]  g4_band_row_valid, g4_band_row_ready;
    logic [39:0] g4_band_row_depth;
    logic [271:0] g4_band_row_dirs;
    logic [1:0]  g4_issue, g4_result_valid;
    logic [5:0]  g4_issue_band, g4_result_band, g4_result_count;
    logic [7:0]  g4_issue_chunk;
    logic [13:0] g4_result_y;
    logic [63:0] g4_result_x;
    logic [23:0] raw_valid, raw_w, raw_q_valid, raw_p_valid;
    logic [239:0] raw_addr, raw_q_tag, raw_p_addr;
    logic [191:0] raw_data, raw_q_data, raw_p_data;
    logic [23:0] map_w_valid, map_w_grant, map_r_valid, map_r_grant;
    logic [239:0] map_w_addr, map_r_addr;
    logic [191:0] map_w_data;
    logic [7:0] map_bottom, map_answer;
    logic map_input_ready, map_idle, map_query_ready, map_result;
    logic selected_row;
    logic [7:0] pixels [0:1][0:187];
    logic [15:0] costs [0:187];
    logic [4095:0] cuts;
    logic [2:0] pending;
    logic fused_wb, wb_active, wb_step, wb_row_done, dp_row_done, row_retire;
    logic [7:0] store_width;
    wire epoch_wb_retire=row_retire && fused_wb && row==127;
    wire cut_retire=state==G4_WAIT && g4_done && cone_done;

    logic [3:0] rd_issue, rd_take, wr_word;
    logic [7:0] column;
    logic [15:0] old_left, best_value;
    logic [7:0] best_x;

    logic [7:0] carry [0:2];
    logic [1:0] carry_size;

    logic [23:0] mask;
    logic write_cmd, accepted;
    logic [15:0] dp_value [0:DP_LANES-1];
    logic [2*DP_LANES-1:0] dp_dirs;
    logic [15:0] left_next, min_value_next;
    logic [7:0] min_x_next;
    integer word_count, write_words, emit_count, emit_next;
    // Non-WB passes may consume DP(y,g) on the RAW return for (y+1,g).
    // WB retains the serial row fill and the existing DP/write retirement.
    logic [7:0] forward_read_row; // 128 marks the end of the read stream
    wire stream_forward=job==FORWARD && !fused_wb && word_count==write_words;
    wire forward_scan=stream_forward && (state==READ_ROW || state==DP_ROW);
    wire [6:0] read_row=forward_scan ? forward_read_row[6:0] : row;
    wire [9:0] returned_word=raw_q_tag[9:0]; // logical lane 0 is always present
    wire [6:0] pixel_row=forward_scan ? returned_word[9:3] : row;
    wire [2:0] pixel_word=forward_scan ? returned_word[2:0] : rd_take[2:0];
    wire [31:0] row_cuts=cuts[32*pixel_row+:32];
    wire dp_valid=state==DP_ROW && (!stream_forward || row==127 || raw_q_valid[0]);
    wire map_writer_ready;
    assign map_input_ready=dp_valid && map_writer_ready;

    // The return cannot stall. Reserve the start of the next terminal DP
    // row only after the previous table's pending writes have drained.
    wire stream_can_issue=!forward_read_row[7] &&
                          (rd_issue!=0 || read_row[3:0]!=1 || map_idle);
    logic [7:0] visible_lane [0:23];

    assign store_width=width+8'(pending);
    assign fused_wb=job==FORWARD && pending==4;
    assign wb_active=fused_wb && (state==DP_ROW || state==WRITE_ROW) && int'(wr_word)<write_words;
    assign wb_step=wb_active && (accepted || (~|mask));
    assign wb_row_done=int'(wr_word)>=write_words ||
                       (wb_step && int'(wr_word)+1==write_words);
    assign dp_row_done=state==DP_ROW && map_input_ready &&
                       int'(column)+DP_LANES>=int'(width);
    assign row_retire=(dp_row_done && (!fused_wb || wb_row_done)) ||
                      (state==WRITE_ROW && wb_row_done);

    for (genvar lane=0;lane<24;lane++)
        assign visible_lane[lane]=visible_column(24*int'(pixel_word)+lane,row_cuts,pending);

    sce280_wb_epoch history (
        .i_clk(i_clk), .i_rst(i_rst), .i_begin(i_start),
        .i_commit_seam(cut_retire), .i_commit_wb(epoch_wb_retire),
        .i_top_valid(state==MAP_WAIT && map_result && map_index==0), .i_top_x(map_answer),
        .i_result_valid(g4_result_valid), .i_result_count(g4_result_count),
        .i_result_y(g4_result_y), .i_result_x(g4_result_x), .o_pending(pending), .o_cuts(cuts)
    );


    function automatic logic [7:0] abs_diff(input logic [7:0] a, b);
        return a > b ? a - b : b - a;
    endfunction

    always_comb begin
        word_count = (int'(store_width) + 23) / 24;
        write_words = (int'(width) + 23) / 24;
        emit_count = 4 - int'(carry_size);
        emit_next = int'(column) + emit_count;

    end

    function automatic int previous_cost(input int x);
        return row==1 ? 0 : int'(costs[x]);
    endfunction

    always_comb begin : data_path
        integer x, upper, right, left, old, side, best;
        logic [1:0] direction;
        dp_dirs = 0;
        left_next = old_left;
        min_value_next = best_value;
        min_x_next = best_x;
        for (integer i = 0; i < DP_LANES; i++) begin
            x = int'(column) + i;
            dp_value[i] = 0;
            if (state == DP_ROW && x < int'(width)) begin
                old = previous_cost(x);
                upper = int'(pixels[!selected_row][x]);
                left = int'(pixels[selected_row][x == 0 ? int'(width)-1 : x-1]);
                right = int'(pixels[selected_row][x+1 == int'(width) ? 0 : x+1]);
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
                    side = previous_cost(x+1) +
                           int'(abs_diff(8'(upper), 8'(right)));
                    if (side < best) begin
                        best = side;
                        direction = 2;
                    end
                end
                dp_value[i] = best>=65535 ? 16'hffff : 16'(best + int'(abs_diff(8'(right), 8'(left))));
                dp_dirs[2*i+:2] = direction;
                left_next=16'(old);
            end
        end
        for (integer i = 0; i < 4; i++) begin
            x = int'(column) + i;
            if (state == BOTTOM && x < int'(width) && costs[x] < min_value_next) begin
                min_value_next = costs[x];
                min_x_next = 8'(x);
            end
        end
    end

    // Disjoint command groups share the physical bus. A whole selected group
    // accepts together, including a partial pixel word or a straddling parent quartet.
    always_comb begin : requests
        integer p;
        mask = 0;
        write_cmd = 0;
        raw_addr = 0;
        raw_data = 0;

        if (forward_scan ? stream_can_issue : state==READ_ROW) begin
            for (int b=0;b<24;b++) begin
                if (rd_issue<word_count && b+24*int'(rd_issue)<int'(store_width)) begin
                    mask[b]=1;
                    raw_addr[10*b+:10]={read_row,rd_issue[2:0]};
                end
            end
        end
        // All old words of the immutable owner row have already returned.
        // Write shifted columns only, from the same shortened row used by DP.
        if (wb_active) begin
            write_cmd=1;
            for (int b=0;b<24;b++) begin
                p=b+24*int'(wr_word);
                if (p<int'(width) && p>=changed_from(row_cuts)) begin
                    mask[b]=1;
                    raw_addr[10*b+:10]={row,wr_word[2:0]};
                    raw_data[8*b+:8]=pixels[selected_row][p];
                end
            end
        end
        accepted = !i_rst && (|mask) && !(|(raw_p_valid & ~i_bank_ready));
        raw_valid = mask;
        raw_w = {24{write_cmd}};
    end

    // The normal RAW path uses the existing row-phase rotation. The map
    // and cone issue in physical order. Bank/address ownership is disjoint:
    // a live RAW sample never uses an x188..191 hole.
    assign cone_phase=state==G4_START || state==MAP_START || state==MAP_WAIT || state==G4_WAIT;
    for (genvar b=0;b<24;b++) begin : G_BANK_ROUTE
        localparam int PEER=(b+12)%24;
        wire straight=raw_valid[b] && !raw_addr[10*b+3];
        wire rotate=raw_valid[PEER] && raw_addr[10*PEER+3];
        wire raw_write=rotate ? raw_w[PEER] : raw_w[b];
        assign raw_p_valid[b]=straight || rotate;
        assign raw_p_addr[10*b+:10]=rotate ? raw_addr[10*PEER+:10] : raw_addr[10*b+:10];
        assign raw_p_data[8*b+:8]=rotate ? raw_data[8*PEER+:8] : raw_data[8*b+:8];

        assign map_r_grant[b]=map_r_valid[b] && !raw_p_valid[b] && i_bank_ready[b];
        assign map_w_grant[b]=map_w_valid[b] && !map_r_valid[b] && !raw_p_valid[b] &&
                              i_bank_ready[b];
        assign cone_r_grant[b]=cone_r_valid[b] && !map_r_valid[b] && !map_w_valid[b] &&
                               !raw_p_valid[b] && i_bank_ready[b];
        assign o_bank_valid[b]=(accepted && raw_p_valid[b]) || map_r_grant[b] ||
                               map_w_grant[b] || cone_r_grant[b];
        assign o_bank_write[b]=(accepted && raw_p_valid[b] && raw_write) || map_w_grant[b];
        assign o_bank_addr[10*b+:10]=raw_p_valid[b] ? raw_p_addr[10*b+:10] :
                                      map_r_valid[b] ? map_r_addr[10*b+:10] :
                                      map_w_valid[b] ? map_w_addr[10*b+:10] : cone_r_addr[10*b+:10];
        assign o_bank_data[8*b+:8]=raw_p_valid[b] ? raw_p_data[8*b+:8] : map_w_data[8*b+:8];
        assign o_bank_tag[10*b+:10]=o_bank_addr[10*b+:10];

        wire choose_peer=i_bank_rsp_valid[PEER] && i_bank_rsp_tag[10*PEER+3];
        wire hole=(&i_bank_rsp_tag[10*b+:3]) &&
                  (i_bank_rsp_tag[10*b+3] ? b>=8 && b<=11 : b>=20 && b<=23);
        assign map_q_valid[b]=state==MAP_WAIT && i_bank_rsp_valid[b] && hole;
        assign cone_q_valid[b]=cone_phase && i_bank_rsp_valid[b] && !hole;
        assign raw_q_valid[b]=!cone_phase &&
                         ((i_bank_rsp_valid[b] && !i_bank_rsp_tag[10*b+3]) || choose_peer);
        assign raw_q_data[8*b+:8]=choose_peer ? i_bank_rsp_data[8*PEER+:8] : i_bank_rsp_data[8*b+:8];
        assign raw_q_tag[10*b+:10]=choose_peer ? i_bank_rsp_tag[10*PEER+:10] : i_bank_rsp_tag[10*b+:10];
        `ifndef SYNTHESIS
        always @(posedge i_clk)
            if (!i_rst && straight && rotate) $fatal(1,"RAW phase12 request collision B%0d",b);
        `endif
    end

    sce255_compact63_write #(.LANES(DP_LANES)) map_write (
        .i_clk(i_clk), .i_rst(i_rst), .i_cancel(1'b0),
        .i_s3_valid(dp_valid), .o_s3_ready(map_writer_ready),
        .i_s3_row(row), .i_s3_x(column), .i_width(width), .i_s3_dirs(dp_dirs),
        .i_skip(1'b0), .i_left_seed(8'd95), .i_anchor_x(min_x_next), .o_bottom_ancestor(map_bottom),
        .o_w_valid(map_w_valid), .o_w_addr(map_w_addr), .o_w_data(map_w_data), .i_w_grant(map_w_grant),
        .o_quiescent(map_idle), .o_table_done(), .o_done_band()
    );

    sce255_compact63_query map_read (
        .i_clk(i_clk), .i_rst(i_rst), .i_cancel(1'b0),
        .i_query_valid(state==MAP_START && map_idle), .o_query_ready(map_query_ready),
        .i_query_col(map_column), .i_width(width), .i_query_band(map_index),
        .o_m_valid(map_r_valid), .o_m_addr(map_r_addr), .i_m_grant(map_r_grant),
        .i_q_valid(map_q_valid),
        .i_q_addr(i_bank_rsp_tag), .i_q_data(i_bank_rsp_data),
        .o_result_valid(map_result), .o_ancestor(map_answer), .i_result_ready(1'b1), .o_quiescent()
    );

    for (genvar a=0;a<9;a++)
        assign g4_anchors[8*a+:8]=anchors[a];

    sce255_cap128_cone cap (
        .i_clk(i_clk), .i_rst(i_rst), .i_cancel(1'b0), .i_begin(state==G4_START),
        .i_width(width), .i_pending(pending), .i_cuts(cuts),
        .i_band_valid(band_disclosed), .i_anchors(g4_anchors),
        .o_r_valid(cone_r_valid), .o_r_addr(cone_r_addr), .i_r_grant(cone_r_grant),
        .i_q_valid(cone_q_valid), .i_q_addr(i_bank_rsp_tag), .i_q_data(i_bank_rsp_data),
        .o_row_valid(g4_band_row_valid), .i_row_ready(g4_band_row_ready),
        .o_row_depth(g4_band_row_depth), .o_row_dirs(g4_band_row_dirs),
        .o_reserved(cone_reserved), .o_cells(cone_cells), .o_done(cone_done)
    );

    sce255_g4_trace g4 (
        .i_clk(i_clk), .i_rst(i_rst), .i_cancel(1'b0),
        .i_begin(state==G4_START), .i_width(width), .i_anchors(g4_anchors),
        .i_band_valid(band_disclosed),
        .i_row_valid(g4_band_row_valid), .o_row_ready(g4_band_row_ready),
        .i_row_depth(g4_band_row_depth), .i_row_dirs(g4_band_row_dirs),
        .o_issue(g4_issue), .o_issue_band(g4_issue_band), .o_issue_chunk(g4_issue_chunk),
        .o_result_valid(g4_result_valid), .o_result_band(g4_result_band),
        .o_result_y(g4_result_y), .o_result_count(g4_result_count), .o_result_x(g4_result_x),
        .o_done(g4_done)
    );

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
            band_disclosed <= 0;
            map_column <= 0;
            map_index <= 0;
            selected_row <= 0;
            forward_read_row <= 0;
            rd_issue <= 0;
            rd_take <= 0;
            wr_word <= 0;
            column <= 0;
            old_left <= 0;
            best_value <= 16'hffff;
            best_x <= 0;
            carry_size <= 0;
        end else begin
            band_disclosed<=0;
            if (wb_step) wr_word<=wr_word+1'b1;
            if (!forward_scan) forward_read_row<=0;
            else if (accepted) begin
                if (int'(rd_issue)+1==word_count) begin
                    rd_issue<=0;
                    forward_read_row<=forward_read_row+1'b1;
                end else rd_issue<=rd_issue+1'b1;
            end
            // Deleting pending seams only shifts pixels left. Every surviving
            // lane writes into the group DP samples on this edge or one it
            // has already retired. The current row stays intact for wrap.
            if ((forward_scan || state==READ_ROW) && raw_q_valid[0]) begin
                for (int b=0;b<24;b++)
                    if (raw_q_valid[b] && visible_lane[b]!=8'hff)
                        pixels[forward_scan ? pixel_row[0] : selected_row][visible_lane[b]]<=raw_q_data[8*b+:8];
            end
            case (state)
                IDLE, DONE: begin
                    if (i_start) begin
                        width <= 188;
                        remaining <= i_seam_num;
                        row <= 0;
                        selected_row <= 0;
                        rd_issue <= 0;
                        rd_take <= 0;
                        carry_size <= 0;
                        wr_word <= 0;
                        job <= i_seam_num==0 ? EMIT : FORWARD;
                        state <= READ_ROW;
                    end
                end
                READ_ROW: if (forward_scan) begin
                    if (raw_q_valid[0] && pixel_row==1 && int'(pixel_word)+1==word_count) begin
                        row<=1;
                        selected_row<=1;
                        column<=0;
                        old_left<=0;
                        state<=DP_ROW;
                    end
                end else begin
                    if (accepted) rd_issue <= rd_issue + 1'b1;
                    if (|raw_q_valid) begin
                        rd_take <= rd_take + 1'b1;
                        if (int'(rd_take)+1 == word_count) begin
                            rd_issue <= 0;
                            rd_take <= 0;
                            column <= 0;
                            old_left <= 0;
                            case (job)
                                FORWARD: begin
                                    if (row==0) begin
                                        if (fused_wb) state<=WRITE_ROW;
                                        else begin
                                            row <= row + 1'b1;
                                            selected_row <= !selected_row;
                                        end
                                    end else state <= DP_ROW;
                                end
                                EMIT: state <= OUTPUT_ROW;
                                default: state <= IDLE;
                            endcase
                        end
                    end
                end
                DP_ROW: if (map_input_ready) begin
                    for (int i=0;i<DP_LANES;i++) begin
                        if (int'(column)+i<int'(width))
                            costs[int'(column)+i]<=dp_value[i];
                    end
                    old_left<=left_next;
                    column<=column+8'(DP_LANES);
                    if (dp_row_done && !row_retire) state<=WRITE_ROW;
                end
                BOTTOM: begin
                    best_value <= min_value_next;
                    best_x <= min_x_next;
                    column <= column + 8'd4;
                    if (int'(column)+4 >= int'(width)) begin
                        anchors[8] <= min_x_next;
                        anchors[7] <= map_bottom;
                        map_column <= map_bottom;
                        map_index <= 3'd6;
                        state <= G4_START;
                    end
                end
                G4_START: begin
                    band_disclosed<=8'h80;
                    state<=MAP_START;
                end
                MAP_START: if (map_idle && map_query_ready) state<=MAP_WAIT;
                MAP_WAIT: if (map_result) begin
                    anchors[map_index]<=map_answer;
                    band_disclosed[map_index]<=1;
                    if (map_index!=0) begin
                        map_column<=map_answer;
                        map_index<=map_index-1'b1;
                        state<=MAP_START;
                    end else begin
                        state<=G4_WAIT;
                    end
                end
                G4_WAIT: if (cut_retire) begin
                    row<=0;
                    selected_row<=0;
                    wr_word<=0;
                    width<=width-1'b1;
                    remaining<=remaining-1'b1;
                    job<=remaining==1 ? EMIT : FORWARD;
                    state<=READ_ROW;
                end
                WRITE_ROW: begin end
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
            if (row_retire) begin
                wr_word<=0;
                if (row==127) begin
                    column<=0;
                    best_value<=16'hffff;
                    best_x<=0;
                    state<=BOTTOM;
                end else begin
                    row<=row+1'b1;
                    selected_row<=!selected_row;
                    if (stream_forward) begin
                        column<=0;
                        old_left<=0;
                        state<=DP_ROW;
                    end else state<=READ_ROW;
                end
            end
        end
    end

`ifndef SYNTHESIS
    // Q association is carried by the native wrapper. The sequencer never
    // reads image or parent bytes before their version's ordered commit.
    always @(posedge i_clk) begin
        if (!i_rst) begin
            if (i_start && (state == IDLE || state == DONE) &&
                i_seam_num > 32)
                $fatal(1, "invalid raw seam count %0d", i_seam_num);
            if (dp_valid && !map_writer_ready && stream_forward)
                $fatal(1,"unaccepted streamed S3 row=%0d column=%0d",row,column);
            if (|raw_q_valid) begin
                if (state!=READ_ROW && !(forward_scan && state==DP_ROW))
                    $fatal(1,"unexpected RAW response state=%0d",state);
                if (forward_scan && state==DP_ROW &&
                    (int'(pixel_row)!=int'(row)+1 || 24*int'(pixel_word)!=int'(column)))
                    $fatal(1,"wrong Q for streamed S3 row=%0d column=%0d",row,column);
                for (int b=0;b<24;b++) begin
                    if (raw_q_valid[b] !== (24*int'(pixel_word)+b<int'(store_width)))
                        $fatal(1,"partial RAW Q row=%0d word=%0d bank=%0d",pixel_row,pixel_word,b);
                    if (raw_q_valid[b] && raw_q_tag[10*b+:10] !== {pixel_row,pixel_word})
                        $fatal(1,"stale RAW Q row=%0d word=%0d bank=%0d",pixel_row,pixel_word,b);
                end
            end
            if (state == OUTPUT_ROW && (!o_out_valid ||
                (row == 127 && emit_next + 4 > int'(width) && emit_next != int'(width))))
                $fatal(1, "raw egress pack row=%0d width=%0d column=%0d carry=%0d", row, width, column, carry_size);
        end
    end
`endif
endmodule
