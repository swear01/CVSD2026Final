// The full RAW front end publishes compact63. Each actual map result
// releases its band to the live SRAM gather and mixed-G4 back end.
module sce255_raw_full_scan (
    input  logic         i_clk, i_rst, i_start,
    input  logic [7:0]   i_seam_num,
    input  logic          i_load_valid,
    input  logic [6:0]    i_load_row,
    input  logic [7:0]    i_load_x,
    input  logic [31:0]   i_load_data,
    output logic          o_load_ready,
    // SCE321: o_load_ready one edge ahead, for a registered o_in_ready. _h: no load this
    // cycle, same load position; _a: a load this cycle, next position i_acc_row/i_acc_x.
    input  logic [6:0]    i_acc_row,
    input  logic [7:0]    i_acc_x,
    output logic          o_load_ready_next_h, o_load_ready_next_a,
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
        INGRESS_ROW=8, WB_BOTTOM=9, MAP_START=11, MAP_WAIT, G4_START, G4_WAIT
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
    logic        g4_done, cone_done, cone_phase;
    logic [23:0] cone_r_valid, cone_r_grant, cone_q_valid, map_q_valid;
    logic [239:0] cone_r_addr;
    logic [23:0] cone_r_ready;
    logic [9:0] cone_reserved;
    logic [4:0] cone_cells;
    logic [7:0]  g4_band_row_valid, g4_band_row_ready;
    logic [39:0] g4_band_row_depth;
    logic [271:0] g4_band_row_dirs;
    logic [1:0]  g4_issue, g4_result_valid;
    logic [5:0]  g4_issue_band, g4_result_band, g4_result_count;
    logic [7:0]  g4_issue_chunk;
    logic [13:0] g4_result_y;
    logic [63:0] g4_result_x;
    logic [15:0] g4_result_prior;
    logic [23:0] read_valid, read_p_valid, raw_q_valid, raw_p_valid;
    logic [23:0] wb_valid, wb_p_grant, wb_grant, wb_pending;
    logic [239:0] raw_q_tag, raw_p_addr;
    logic [191:0] raw_q_data, raw_p_data, wb_data;
    logic [23:0] map_w_valid, map_w_grant, map_r_valid, map_r_grant;
    logic [239:0] map_w_addr, map_r_addr;
    logic [191:0] map_w_data;
    logic [7:0] map_bottom, map_answer;
    wire [7:0] map_bottom_primed, read_answer_primed;
    wire map_bottom_valid; // SCE318 B: the registered o_bottom_ancestor is current
    wire [69:0] mirror_count;
    logic map_input_ready, map_idle, map_query_ready, map_result;
    logic [2:0] read_band;
    wire [7:0] read_answer;
    logic read_result;
    logic [6:0] warm_valid;
    logic warm_started;
    logic selected_row;
    logic [7:0] pixels [0:1][0:187];
    logic [15:0] costs [0:187];
    // SCE319: word views. Every live scan index is word*24+lane with a fixed lane,
    // so reads select among 8 words (16 with the slot) instead of 188/376 entries.
    function automatic logic [2:0] word_of(input logic [7:0] x); // floor(x/24), exact
        return 3'(x[7:3]/5'd3);
    endfunction
    function automatic logic [4:0] div24(input logic [8:0] y); // floor(y/24), exact for 9 bits
        return 5'(y[8:3]/6'd3);
    endfunction
    function automatic logic [4:0] mod24(input logic [8:0] y);
        return 5'(y-9'(24*int'(div24(y))));
    endfunction
    wire [7:0]  pw [0:1][0:7][0:23];
    wire [15:0] cw [0:7][0:23];
    for (genvar w=0;w<8;w++) begin : G_WORD_VIEW
        for (genvar l=0;l<24;l++) begin : G_LANE
            if (24*w+l<188) begin
                assign pw[0][w][l]=pixels[0][24*w+l];
                assign pw[1][w][l]=pixels[1][24*w+l];
                assign cw[w][l]=costs[24*w+l];
            end else begin
                assign pw[0][w][l]=8'd0;
                assign pw[1][w][l]=8'd0;
                assign cw[w][l]=16'd0;
            end
        end
    end
    logic [HIST_W-1:0] cuts;
    logic [2:0] pending;
    logic fused_wb, wb_active, wb_row_done, dp_row_done, row_retire;
    logic [7:0] store_width;
    wire epoch_wb_retire=row_retire && fused_wb && row==127;
    // SCE327: the history registers its write decode, so the last G4 row lands one edge after
    // g4_done. Retire one edge later so the next pass never reads a stale row.
    logic retire_due;
    wire cut_retire=state==G4_WAIT && retire_due;
    always_ff @(posedge i_clk) retire_due<=!i_rst && state==G4_WAIT && g4_done && cone_done && !retire_due;

    logic [3:0] rd_issue, rd_take;
    logic [3:0] wb_word [0:23];
    logic [7:0] forward_read_row; // 128 marks the end of the read stream
    logic checkpoint_skip, seam_unsafe, map_seed_ready;
    logic checkpoint_wide, seam_below_wide;
    // SCE302 mirror skip: a FULL epoch keeps column E (24/48/72) of every row;
    // a later pass whose cuts all lie left of E recomputes only x < E-k.
    logic checkpoint_mirror, epoch_mirror;
    logic [1:0] mirror_esel;
    logic seam_m_unsafe, seam_below_96, seam_hi12, seam_hi36, seam_hi60;
    // E = smallest of 24/48/72 with widest cut column + margin <= E.
    // SCE305: margin 20 for E=24/48 (eligible x<=4, x<=28), 12 for E=72 (x<=60).
    localparam int MIRROR_MARGIN_24=20;   // SCE316: E=24 stays at 20 (eligible x<=4)
    localparam int MIRROR_MARGIN_48=22;   // SCE316: E=48 20 -> 22 (eligible x<=26)
    localparam int MIRROR_MARGIN_HI=12;
    wire [7:0] mirror_e=mirror_esel==2'd0 ? 8'd24 : mirror_esel==2'd1 ? 8'd48 : 8'd72;
    wire [3:0] mirror_word={2'b0,mirror_esel}+4'd1; // word E/24: pixels at L, L+1
    wire [7:0] checkpoint_boundary=checkpoint_wide ? 8'd120 : 8'd96;
    wire [3:0] checkpoint_word=checkpoint_wide ? 4'd5 : 4'd4;
    wire [7:0] collar_wrap, collar_left, collar_guard_left, collar_upper;
    logic [1:0] retry_drain;
    logic [6:0] bottom_left_x; // leftmost minimum of the retained prefix on the bottom row
    wire [191:0] checkpoint_tags, map_query_data;
    wire checkpoint_restart;
    wire g4_y112_valid;
    wire [7:0] g4_y112_x;
    wire [3:0] first_read_word=checkpoint_skip ? checkpoint_word : 4'd0;
    wire [7:0] first_dp_x=checkpoint_skip ? checkpoint_boundary : 8'd0;
    logic [7:0] column;
    logic [15:0] old_left, best_value;
    logic [7:0] best_x;

    logic [7:0] carry [0:2];
    logic [1:0] carry_size;

    logic prefetch, fetch_slot, fetch_allowed, fetch_done;
    logic [6:0] fetch_row;
    integer word_count, write_words, emit_count, emit_next;
    logic [31:0] fetch_cuts;
    logic wb_seed_done, wb_seed_valid, wb_seed_fire, wb_ahead_read;
    logic wb_wrap_return;
    logic [7:0] wb_wrap_stored;
    logic [4:0] wb_wrap_lane;
    logic [2:0] wb_wrap_word, read_word;
    wire merge_issue, merge_last, merge_last_dp; // SCE309: merged mirror read / the row's merged final group
    logic [6:0] dp_row;
    logic [7:0] dp_column;
    logic dp_slot;
    wire stream_forward=job==FORWARD && width!=188 && !fused_wb && word_count==write_words;
    wire forward_scan=stream_forward && (state==READ_ROW || state==DP_ROW);
    wire [6:0] read_row=forward_scan ? forward_read_row[6:0] :
                        wb_ahead_read ? row+1'b1 : fetch_row;
    wire [9:0] returned_word=raw_q_tag[9:0]; // logical lane zero is always present
    logic [2:0] bt_prefetch_flight;
    wire bt_prefetch_q=bt_prefetch_flight[2] && cone_phase;
    wire tagged_raw_q=forward_scan || bt_prefetch_q;
    wire [6:0] pixel_row=tagged_raw_q ? returned_word[9:3] : fetch_row;
    wire [2:0] pixel_word=tagged_raw_q ? returned_word[2:0] : rd_take[2:0];
    wire pixel_slot=tagged_raw_q ? pixel_row[0] : fetch_slot;
    wire dp_valid=wb_seed_valid || (state==DP_ROW && (!stream_forward || row==127 || raw_q_valid[0]));
    wire map_writer_ready;

    // Streamed Q cannot stall. Wait to start fetching if its corresponding
    // S3 row would start another terminal map before the writer is idle.
    wire stream_can_issue=!forward_read_row[7] && retry_drain==0 &&
                          (rd_issue!=first_read_word || read_row[3:0]!=1 || map_idle);
    logic [3:0] first_write_word;
    logic dp_step, load_last;
    integer free_upper_end, first_changed;
    logic read_accepted, accepted;
    logic [15:0] dp_value [0:DP_LANES-1];
    logic [16:0] mirror_lpost [0:DP_LANES-1];
    logic [2*DP_LANES-1:0] dp_dirs;
    logic [15:0] left_next;
    wire [23:0] min_tree0;
    wire [23:0] mirror_right_min;
    wire [23:0] bottom_prior=dp_column!=first_dp_x ? {best_value,best_x} :
                         checkpoint_skip ? {costs[95],1'b0,bottom_left_x} :
                         checkpoint_mirror ? mirror_right_min : 24'hffffff;
    wire [23:0] bottom_min_next=min_tree0<bottom_prior ? min_tree0 : bottom_prior;
    logic [7:0] visible_lane [0:23];

    assign store_width=width+8'(pending);
    assign fused_wb=job==FORWARD && pending==4;
    assign wb_active=fused_wb && (state==DP_ROW || state==WRITE_ROW);
    assign wb_row_done=~|wb_pending;
    // SCE319 loop cut: the WRITE_ROW seed test sees the WRITE_ROW read vector. There the read
    // admission is prefetch && row!=127 on word rd_issue at fetch_row (no WB-ahead, no merge).
    wire [23:0] read_valid_wr, read_p_valid_wr, wb_p_grant_wr, wb_grant_wr, wb_pending_wr;
    wire wb_row_done_wr=~|wb_pending_wr;
    assign map_input_ready=dp_valid && map_writer_ready;
    assign dp_step=map_input_ready;
    assign dp_row_done=state==DP_ROW && dp_step &&
                       (int'(column)+DP_LANES>=int'(width) || merge_last);
    assign row_retire=(dp_row_done && (!fused_wb || wb_row_done)) ||
                      (state==WRITE_ROW && wb_row_done);

    // The next row reuses the upper slot. Kept pixels only move left,
    // so a retired prefix also licenses that prefix of incoming words.
    assign prefetch=state==OUTPUT_ROW || (fused_wb && (state==DP_ROW || state==WRITE_ROW));
    assign fetch_row=prefetch ? row+1'b1 : row;
    assign fetch_slot=prefetch ? !selected_row : selected_row;
    assign fetch_cuts=row_cuts_of(cuts,pixel_row);
    assign free_upper_end=int'(column)+(dp_step ? DP_LANES : 0);
    // SCE319 loop cut: in DP_ROW the WB seed is idle (it needs READ_ROW/WRITE_ROW), so the
    // DP_ROW-only read admission uses the DP_ROW form of dp_step, which has no seed term.
    wire dp_step_dp=state==DP_ROW && (!stream_forward || row==127 || raw_q_valid[0]) && map_writer_ready;
    wire dp_row_done_dp=dp_step_dp && (int'(column)+DP_LANES>=int'(width) || merge_last_dp);
    wire [8:0] free_upper_dp=9'(column)+(dp_step_dp ? 9'd24 : 9'd0);
    assign fetch_allowed=forward_scan ? stream_can_issue : state==READ_ROW || (prefetch && row!=127 &&
        (state!=DP_ROW || dp_row_done_dp || 24*(int'(rd_issue)+1)<=int'(free_upper_dp)));
    assign fetch_done=int'(rd_take)==word_count ||
                       ((|raw_q_valid) && int'(rd_take)+1==word_count);
    // The first 48 stored bytes contain at least 44 survivors. That
    // covers x0..24. The only other tap of the first DP group is wrap L.
    // Use the registered Q byte directly if its real row/word owns wrap.
    // SCE319 (ii): the WB seed's wrap column depends only on registers that are stable for the
    // whole seed window (width, pending, cuts, row; fetch_row = row or row+1). Precompute both
    // candidates one cycle ahead; the sim check below proves the registered value is current.
    logic [7:0] wb_wrap_q [0:1];
    always_ff @(posedge i_clk) begin
        wb_wrap_q[0]<=8'(stored_column(int'(width)-1,row_cuts_of(cuts,row),pending));
        wb_wrap_q[1]<=8'(stored_column(int'(width)-1,row_cuts_of(cuts,7'(row+1'b1)),pending));
    end
    logic [7:0] wb_wrap_width_q; logic [2:0] wb_wrap_pend_q; logic [6:0] wb_wrap_row_q;
    // Right after row advances by one, last cycle's row+1 entry is this row's value.
    wire wb_wrap_stepped=wb_wrap_row_q+1'b1==row;
    assign wb_wrap_stored=wb_wrap_stepped ? wb_wrap_q[1] : wb_wrap_q[prefetch];
    // The precompute is current unless width, pending, row or the seam history moved in the last
    // two edges (a history result lands one edge after g4_result_valid). A seed in that window
    // waits; this is rare (a seam retiring while a fused WB pass is already reading).
    logic [1:0] wb_wrap_hist_q;
    // Only a G4 result in the band of row or row+1 can move those rows' cuts.
    wire [6:0] wb_wrap_rm1=row-1'b1;
    wire [2:0] wb_wrap_b0=wb_wrap_rm1[6:4], wb_wrap_b1=row[6:4];
    wire wb_wrap_g4_ev=(g4_result_valid[0] && (g4_result_band[2:0]==wb_wrap_b0 || g4_result_band[2:0]==wb_wrap_b1)) ||
                       (g4_result_valid[1] && (g4_result_band[5:3]==wb_wrap_b0 || g4_result_band[5:3]==wb_wrap_b1));
    wire wb_wrap_hist_ev=i_start || cut_retire || epoch_wb_retire || wb_wrap_g4_ev ||
                         (state==MAP_WAIT && map_result && map_index==0);
    always_ff @(posedge i_clk) begin
        wb_wrap_width_q<=width; wb_wrap_pend_q<=pending; wb_wrap_row_q<=row;
        wb_wrap_hist_q<={wb_wrap_hist_q[0],wb_wrap_hist_ev};
    end
    wire wb_wrap_fresh=wb_wrap_width_q==width && wb_wrap_pend_q==pending && wb_wrap_hist_q==2'b00 &&
                       (wb_wrap_row_q==row || (wb_wrap_stepped && !prefetch));
`ifndef SYNTHESIS
    always_ff @(posedge i_clk)
        // used exactly when wb_seed_valid's last term is evaluated (non-skip seed window)
        if (!i_rst && wb_wrap_fresh && fused_wb && !wb_seed_done && !checkpoint_skip && rd_take>=first_read_word+4'd2 &&
            ((state==READ_ROW && row!=0) || (state==WRITE_ROW && row!=127 && wb_row_done_wr)) &&
            (wb_wrap_stored!=8'(stored_column(int'(width)-1,fetch_cuts,pending)) || fetch_row!=7'(row+prefetch)))
            $fatal(1,"SCE319 precomputed wb_wrap is stale: q=%0d comb=%0d",wb_wrap_stored,
                   8'(stored_column(int'(width)-1,fetch_cuts,pending)));
`endif
    assign wb_wrap_word=3'(div24({1'b0,wb_wrap_stored}));
    assign wb_wrap_lane=mod24({1'b0,wb_wrap_stored});
    assign wb_wrap_return=rd_take==4'(wb_wrap_word) && raw_q_valid[wb_wrap_lane] &&
        raw_q_tag[10*wb_wrap_lane+:10]=={fetch_row,wb_wrap_word};
    // SCE307: a WB-skip seed starts at x=B (words B/24, B/24+1); its wrap is the collar.
    assign wb_seed_valid=fused_wb && !wb_seed_done && rd_take>=first_read_word+4'd2 &&
        ((state==READ_ROW && row!=0) || (state==WRITE_ROW && row!=127 && wb_row_done_wr)) &&
        (checkpoint_skip || (wb_wrap_fresh && (rd_take>4'(wb_wrap_word) || wb_wrap_return)));
    assign wb_seed_fire=wb_seed_valid && map_writer_ready;
    assign dp_row=wb_seed_valid ? fetch_row : row;
    assign dp_column=wb_seed_valid ? first_dp_x : column;
    assign dp_slot=wb_seed_valid ? fetch_slot : selected_row;

    // This slot's first upper prefix is dead. Previous W is drained in
    // READ_ROW, and all current R issued before this next-row word. The
    // ordered Q flight therefore lands after the row-slot handoff.
    assign wb_ahead_read=fused_wb && state==READ_ROW && row!=127 &&
                         (wb_seed_done || wb_seed_fire) && int'(rd_issue)==word_count;
    assign read_word=wb_ahead_read ? first_read_word[2:0] : rd_issue[2:0];
    logic [2:0] lane_word [0:23];
    assign first_changed=changed_from(fetch_cuts);
    wire [7:0] first_changed8=8'(first_changed); // a cut column, < 188
    wire [4:0] first_changed_lane=5'(first_changed8-8'(24*int'(word_of(first_changed8))));
    assign first_write_word=first_changed>=int'(width) ? 4'(write_words) : {1'b0,word_of(first_changed8)};
    // At depth one every U cost is zero and a side adds a nonnegative
    // cost. U wins equal costs. The published top cut therefore also
    // gives the current cut at row 1, before its G4 packet retires.
    logic [31:0] pixel_cuts;
    always_comb begin
        pixel_cuts=fetch_cuts;
        if (bt_prefetch_q) pixel_cuts[8*pending[1:0]+:8]=anchors[0];
    end
    wire [2:0] q_word [0:23], q_shift [0:23];
    wire [23:0] q_hit;
    for (genvar lane=0;lane<24;lane++) begin : G_Q_LANE
        assign q_word[lane]=tagged_raw_q ? raw_q_tag[10*lane+:3] : pixel_word;
        wire [7:0] stored=8'(24*int'(q_word[lane])+lane);
        assign q_shift[lane]=stored[2:0]-visible_lane[lane][2:0]; // stored-visible <= 4
        assign q_hit[lane]=raw_q_valid[lane] && visible_lane[lane]!=8'hff;
    end
    // SCE319 (i): lane-aligned Q ingress. Output lane l takes lane b=(l+d)%24 whose shift is d,
    // landing in word q_word[b]-(l+d>=24). Within one returned word d is monotone in the lane,
    // so each l has at most one match; a merged return holds two words, so keep the lowest-d
    // (1) and highest-d (2) matches. Each pixel then selects among 2 sources instead of 5.
    logic [23:0] ing_v1, ing_v2;
    logic [2:0] ing_w1 [0:23], ing_w2 [0:23];
    logic [7:0] ing_d1 [0:23], ing_d2 [0:23];
    always_comb begin
        for (int l=0;l<24;l++) begin
            ing_v1[l]=0; ing_w1[l]=0; ing_d1[l]=0;
            ing_v2[l]=0; ing_w2[l]=0; ing_d2[l]=0;
            for (int d=4;d>=0;d--)
                if (q_hit[(l+d)%24] && int'(q_shift[(l+d)%24])==d) begin
                    ing_v1[l]=1;
                    ing_w1[l]=3'(int'(q_word[(l+d)%24])-(l+d>=24 ? 1 : 0));
                    ing_d1[l]=raw_q_data[8*((l+d)%24)+:8];
                end
            for (int d=0;d<=4;d++)
                if (q_hit[(l+d)%24] && int'(q_shift[(l+d)%24])==d) begin
                    ing_v2[l]=1;
                    ing_w2[l]=3'(int'(q_word[(l+d)%24])-(l+d>=24 ? 1 : 0));
                    ing_d2[l]=raw_q_data[8*((l+d)%24)+:8];
                end
        end
    end
`ifndef SYNTHESIS
    // Equivalence with the per-pixel form: every pixel gets the same single source.
    always_ff @(posedge i_clk) if (!i_rst && (|raw_q_valid) && retry_drain==0) begin
        for (int x=0;x<188;x++) begin
            int n; logic [7:0] v; logic hn; logic [7:0] vn;
            n=0; v=0;
            for (int b=0;b<24;b++)
                if ((b-x%24+24)%24<=4 && q_hit[b] && int'(q_shift[b])==(b-x%24+24)%24 &&
                    int'(q_word[b])==x/24+(x%24+(b-x%24+24)%24>=24 ? 1 : 0)) begin
                    n++; v=raw_q_data[8*b+:8];
                end
            hn=0; vn=0;
            if (ing_v1[x%24] && int'(ing_w1[x%24])==x/24) begin hn=1; vn=ing_d1[x%24]; end
            if (ing_v2[x%24] && int'(ing_w2[x%24])==x/24) begin hn=1; vn=ing_d2[x%24]; end
            if (n>1 || hn!=(n==1) || (hn && vn!=v))
                $fatal(1,"SCE319 lane-aligned ingress differs at x=%0d n=%0d",x,n);
        end
        for (int l=0;l<24;l++) begin
            int m; m=0;
            for (int d=0;d<=4;d++) if (q_hit[(l+d)%24] && int'(q_shift[(l+d)%24])==d) m++;
            if (m>2 || (m==2 && ing_w1[l]==ing_w2[l]))
                $fatal(1,"SCE319 ingress lane %0d has %0d matches",l,m);
        end
    end
`endif
    for (genvar lane=0;lane<24;lane++)
        assign visible_lane[lane]=visible_column(24*int'(tagged_raw_q ?
                   raw_q_tag[10*lane+:3] : pixel_word)+lane,pixel_cuts,
                   bt_prefetch_q ? pending+3'd1 : pending);

    // An accepting DP group samples the old upper FFs before ingress
    // replaces them at that edge.
    assign load_last=i_load_valid && i_load_x==184;
    // Next-edge o_load_ready under a hypothesis for this cycle's load (ll: it is the row's last word).
    // Exact for the pass-1 transitions it covers, 0 (conservative) otherwise; free_upper_end is a lower
    // bound for next cycle's: column only grows by 24 on dp_step inside one DP row.
    // A DP row (re)starting at the next edge steps there iff compact63 is ready: in pass 1 without
    // fused WB/skip/mirror that holds except on a terminal group (s3 row % 16 == 0), where compact63
    // must also be idle after this edge.
    logic map_busy_next;
    function automatic logic dp_step_next(input logic [6:0] r);
        return !fused_wb && !checkpoint_skip && !checkpoint_mirror && (r[3:0]!=0 || (r!=0 && !map_busy_next));
    endfunction
    function automatic logic load_ready_next(input logic [6:0] nr, input logic [7:0] nx, input logic ll);
        if (checkpoint_restart) return 1'b0;
        if (row_retire) return width==188 && row!=127 && (ll ?
            row+1'b1!=127 && nr==row+2'd2 && int'(nx)+4<=int'(wb_seed_fire ? first_dp_x+8'(DP_LANES) : first_dp_x)+
                                                       (dp_step_next(row+1'b1) ? DP_LANES : 0) :
            nr==row+1'b1);
        case (state)
            IDLE: return !i_start;
            INGRESS_ROW: return ll ? (row==0 ? nr==7'd1 :
                width==188 && row!=127 && nr==row+1'b1 && int'(nx)+4<=(dp_step_next(row) ? DP_LANES : 0)) : nr==row;
            DP_ROW: return !dp_row_done && width==188 && row!=127 && nr==row+1'b1 &&
                           !(checkpoint_mirror && column==mirror_e) && int'(nx)+4<=free_upper_end;
            default: return 1'b0;
        endcase
    endfunction
    // always_comb (not assign): it is also sensitive to the module signals the function reads.
    always_comb begin
        o_load_ready_next_h=load_ready_next(i_load_row,i_load_x,1'b0);
        o_load_ready_next_a=load_ready_next(i_acc_row,i_acc_x,i_load_x==184);
    end
    assign o_load_ready=state==IDLE || (state==INGRESS_ROW && i_load_row==row) ||
        (state==DP_ROW && width==188 && row!=127 && i_load_row==row+1'b1 &&
         int'(i_load_x)+4<=int'(free_upper_dp));

    sce280_wb_epoch history (
        .i_clk(i_clk), .i_rst(i_rst), .i_begin(i_start),
        .i_commit_seam(cut_retire), .i_commit_wb(epoch_wb_retire),
        .i_top_valid(state==MAP_WAIT && map_result && map_index==0), .i_top_x(map_answer),
        .i_result_valid(g4_result_valid), .i_result_count(g4_result_count),
        .i_result_y(g4_result_y), .i_result_band(g4_result_band), .i_result_x(g4_result_x), .i_result_prior(g4_result_prior), .o_pending(pending), .o_cuts(cuts)
    );


    function automatic logic [7:0] abs_diff(input logic [7:0] a, b);
        return a > b ? a - b : b - a;
    endfunction

    always_comb begin
        word_count = int'(div24(9'(store_width) + 9'd23));
        write_words = int'(div24(9'(width) + 9'd23));
        emit_count = 4 - int'(carry_size);
        emit_next = int'(column) + emit_count;

    end

    function automatic int previous_cost(input int x);
        return dp_row==1 ? 0 : int'(costs[x]);
    endfunction

    // SCE318 Option B: the writer registers a fired group's inputs and returns its tags/live32 at
    // T+2 (o_s3_tags_valid). Each tag consumer carries its fire gate and non-tag operands in a
    // two-stage packet and writes at T+2. Every store is read only in later phases (G4_START
    // copies, later epochs), so no bypass is needed; a packet never spans G4_START (asserted).
    typedef struct packed {
        logic fire;                 // any accepted group, checked against o_s3_tags_valid
        logic g3, live, pix, rec, term;
        logic [6:0] row;
        logic wide;
        logic [1:0] dirs;           // dp_dirs[1:0], collar tap2
        logic [15:0] ck;            // {dp_value[23][14:0], R}, cap checkpoint record
    } tag_pkt_t;
    tag_pkt_t pk1, pk2;
    wire [191:0] late_tags;
    wire [31:0] late_live32;
    wire late_tags_valid;
    wire [7:0] pk_boundary=pk2.wide ? 8'd120 : 8'd96;
    wire [6:0] pk_previous_row=pk2.row-1'b1;
    wire [2:0] pk_band=pk_previous_row[6:4];
    wire [3:0] pk_depth=pk2.row[3:0];

    `include "forward_checkpoint.svh"

    // ---------------------------------------------------------------- SCE302 mirror
    // k = cuts since the epoch; primed (epoch) coordinates are x' = x + k.
    wire [7:0] mirror_k=checkpoint_epoch_width-width;
    wire [7:0] mk=checkpoint_mirror ? mirror_k : 8'd0;
    wire [7:0] mirror_l=mirror_e-mirror_k;               // first column taken from the epoch
    wire [2:0] mirror_pe=pending-mirror_k[2:0];          // pending cuts of the epoch pass
    // SCE309 mirror read merge. A mirror row reads words 0..E/24 and the last word. Both are
    // the same SRAM row, so lane l of either word owns the same bank: merge the last two reads
    // into one command per bank, lanes l < split from word E/24 and lanes l >= split from the
    // last word. Logical x <= L+1 is stored at <= E+1+pending-k (lane <= 1+pe of word E/24);
    // the wrap pixel W-1 is stored at >= W-1, lane >= split = W-1-24(words-1). Pass-constant.
    wire [4:0] mirror_split=5'(int'(width)-1-24*(write_words-1));
    wire mirror_merge=checkpoint_mirror && stream_forward && int'(mirror_split)>=2+int'(mirror_pe);
    assign merge_issue=forward_scan && mirror_merge && rd_issue==mirror_word;
    assign merge_last=mirror_merge && dp_column==mirror_e;
    assign merge_last_dp=mirror_merge && column==mirror_e; // SCE319: DP_ROW form (dp_column==column)
    // The epoch's column-E record of the current row rides in the collar: tap0/tap1 = M(y,E),
    // tap2 = {tag(y,E)-E+16, dir(y,E)}; tap2 of the previous row gives its tag.
    wire [14:0] mirror_ck_m={collar_guard_left[6:0],collar_wrap};
    wire [1:0]  mirror_ck_dir=collar_left[1:0];
    wire [7:0]  mirror_ck_tag=mirror_e-8'd16+{2'b0,collar_left[7:2]};
    wire [7:0]  mirror_seed=mirror_e-8'd16+{2'b0,collar_upper[7:2]};   // primed tag of (y-1, E)
    wire [7:0]  mirror_hist;                             // primed tag of (y-1, L-1), pre-edge
    wire [31:0] mirror_live32;
    wire mirror_check_g=dp_valid && checkpoint_mirror && dp_column==mirror_e-8'd24;
    wire mirror_live_g=map_input_ready && checkpoint_mirror && dp_row!=0 && dp_row[3:0]==0 && dp_column==mirror_e;
    logic [16:0] mirror_lpost_l;
    always_comb begin
        mirror_lpost_l=0;
        for (int i=21;i<24;i++) if (i==24-int'(mirror_k)) mirror_lpost_l=mirror_lpost[i];
    end
    // U, L, R tie order: the epoch's L winner must reappear with the same cost and band
    // ancestor; otherwise the new L candidate must lose (>= U, > R).
    wire mirror_bad_dp=mirror_check_g &&
        (!checkpoint_full_valid || checkpoint_epoch_width<=width || mirror_k>3 ||
         (mirror_ck_dir==2'd1 ? (mirror_lpost_l!={2'b0,mirror_ck_m} ||
                                 (dp_row[3:0]!=4'd1 && mirror_hist!=mirror_ck_tag)) :
          mirror_ck_dir==2'd2 ? mirror_lpost_l<={2'b0,mirror_ck_m} :
          mirror_ck_dir==2'd0 ? mirror_lpost_l<{2'b0,mirror_ck_m} : 1'b1));
    // Wrap: column W-1's cost uses pixel 0; it must equal the epoch's pixel 0 (same word).
    logic mirror_bad_wrap;
    always_comb begin
        logic [7:0] pn, pe;
        pn=0; pe=0;
        for (int b=0;b<4;b++) begin
            if (visible_lane[b]==8'd0) pn=raw_q_data[8*b+:8];
            if (visible_column(b,fetch_cuts,mirror_pe)==8'd0) pe=raw_q_data[8*b+:8];
        end
        mirror_bad_wrap=checkpoint_mirror && forward_scan && retry_drain==0 && raw_q_valid[0] &&
                        pixel_word==0 && pixel_row!=0 && pn!=pe;
    end
    wire checkpoint_fail=checkpoint_bad || mirror_bad_dp || mirror_bad_wrap;
    // SCE307: a failed fused WB-skip cannot rewind (rows < y are compacted). It salvages:
    // the WB finishes on the skip geometry, commits, then the usual restart runs a B96 FULL.
    // The restart fires on the edge after the commit (pending 4 -> 0), from flops only:
    // the WB commit itself depends on the writer's ready, which the restart cancels.
    logic wb_salvage, pend_lo96, pend_lo120;
    wire salvage_begin=checkpoint_fail && fused_wb && !wb_salvage;
    wire salvage_end=wb_salvage && !fused_wb;
    assign checkpoint_restart=(checkpoint_fail && !fused_wb) || salvage_end;
    wire query_seed_valid=map_seed_ready || g4_y112_valid;
    wire [7:0] query_x=(map_index==6 && g4_y112_valid) ? g4_y112_x : map_column;
    typedef struct packed {
        logic at_last, below_120_halo, below_96_halo;
    } cut_bounds_t;
    function automatic cut_bounds_t cut_bounds(input logic [7:0] x);
        return {x>=width-1'b1,x<8'd122,x<8'd98};
    endfunction
    cut_bounds_t retired_bounds;
    always_comb begin
        retired_bounds='0;
        if (state==MAP_WAIT && map_result && map_index==0)
            retired_bounds=cut_bounds(map_answer);
        for (int u=0;u<2;u++)
            for (int j=0;j<4;j++)
                if (g4_result_valid[u] && j<int'(g4_result_count[3*u+:3]))
                    retired_bounds|=cut_bounds(g4_result_x[32*u+8*j+:8]);
    end
    wire unsafe_result=retired_bounds.at_last ||
                       (checkpoint_wide ? retired_bounds.below_120_halo : retired_bounds.below_96_halo);
    // Mirror: every cut since the epoch removed only epoch columns <= E-2. SCE311 (R1): admit only when
    // hi+k <= E-6; attempts at E-5..E-2 vetoed 8/8 in the SCE310 sample (they only decline reuse).
    localparam int MIRROR_ADMIT_GAP=6;
    typedef struct packed { logic m_unsafe, hi12, hi36, hi60; } mirror_bounds_t;
    function automatic mirror_bounds_t mirror_bounds(input logic [7:0] x);
        return {int'(x)+int'(mk)>int'(mirror_e)-MIRROR_ADMIT_GAP, int'(x)>24-MIRROR_MARGIN_24, int'(x)>48-MIRROR_MARGIN_48, int'(x)>72-MIRROR_MARGIN_HI};
    endfunction
    mirror_bounds_t mirror_rb;
    always_comb begin
        mirror_rb='0;
        if (state==MAP_WAIT && map_result && map_index==0)
            mirror_rb=mirror_bounds(map_answer);
        for (int u=0;u<2;u++)
            for (int j=0;j<4;j++)
                if (g4_result_valid[u] && j<int'(g4_result_count[3*u+:3]))
                    mirror_rb|=mirror_bounds(g4_result_x[32*u+8*j+:8]);
    end
    // The next pass streams with one DP group per word (width - 1 + pending + 1 stored).
    wire [4:0] width_words22=div24(9'(width)+9'd22);
    wire next_streams=div24(9'(width)+9'(pending)+9'd23)==width_words22;
    wire next_mirror=remaining>1 && pending<3 && checkpoint_full_valid && epoch_mirror &&
                     !seam_m_unsafe && !mirror_rb.m_unsafe && next_streams;
    // The existing FULL epoch authorizes a skip only when every retired
    // row preserves its entire prefix, both halo pixels, and the wrap end.
    // SCE307: the fused WB pass may also skip when this cut was itself an accepted skip
    // ("proven") and every pending cut kept x >= B+2, so stored words >= B/24 are logical >= B.
    wire wb_skip_proven=checkpoint_skip;
    wire wb_skip_ok=pending==3 && wb_skip_proven && !(checkpoint_wide ? pend_lo120 : pend_lo96);
    wire next_skip=remaining>1 && (pending<3 || wb_skip_ok) && checkpoint_full_valid && !epoch_mirror &&
                   !seam_unsafe && !unsafe_result;
    always @(posedge i_clk) begin
        if (i_rst || i_start) begin
            checkpoint_skip<=0;
            checkpoint_wide<=1;
            checkpoint_mirror<=0;
            epoch_mirror<=0;
            mirror_esel<=0;
            seam_m_unsafe<=0; seam_below_96<=0; seam_hi12<=0; seam_hi36<=0; seam_hi60<=0;
            seam_below_wide<=0;
            retry_drain<=0;
            seam_unsafe<=0;
            map_seed_ready<=0;
            wb_salvage<=0; pend_lo96<=0; pend_lo120<=0;
        end else begin
            if (epoch_wb_retire) begin
                pend_lo96<=0; pend_lo120<=0;
            end else begin
                if (retired_bounds.below_96_halo) pend_lo96<=1;
                if (retired_bounds.below_120_halo) pend_lo120<=1;
            end
            if (salvage_begin) wb_salvage<=1;
            if (salvage_end) wb_salvage<=0;
            if (state==G4_START) begin
                seam_unsafe<=0;
                seam_below_wide<=0;
                map_seed_ready<=0;
                seam_m_unsafe<=0; seam_below_96<=0; seam_hi12<=0; seam_hi36<=0; seam_hi60<=0;
            end else begin
                if (unsafe_result) seam_unsafe<=1;
                if (retired_bounds.below_120_halo) seam_below_wide<=1;
                if (retired_bounds.below_96_halo) seam_below_96<=1;
                if (mirror_rb.m_unsafe) seam_m_unsafe<=1;
                if (mirror_rb.hi12) seam_hi12<=1;
                if (mirror_rb.hi36) seam_hi36<=1;
                if (mirror_rb.hi60) seam_hi60<=1;
            end
            if (g4_y112_valid) map_seed_ready<=1;
            if (cut_retire) begin
                checkpoint_skip<=next_skip;
                checkpoint_mirror<=next_mirror;
                // Change geometry only when opening a new FULL source. A cut left of
                // x98 whose widest column + 12 fits E in {24,48,72} opens a mirror epoch.
                if (!next_skip && !next_mirror) begin
                    checkpoint_wide<=!(seam_below_wide || retired_bounds.below_120_halo);
                    epoch_mirror<=(seam_below_96 || retired_bounds.below_96_halo) &&
                                  !(seam_hi60 || mirror_rb.hi60);
                    mirror_esel<=!(seam_hi12 || mirror_rb.hi12) ? 2'd0 :
                                 !(seam_hi36 || mirror_rb.hi36) ? 2'd1 : 2'd2;
                end
            end
            if (retry_drain!=0) retry_drain<=retry_drain-1'b1;
            if (checkpoint_restart) begin
                checkpoint_skip<=0;
                checkpoint_wide<=0;
                checkpoint_mirror<=0;
                epoch_mirror<=0;    // a vetoed mirror epoch is not reopened by this cut
                retry_drain<=3;
            end
        end
    end

    // Packed {cost, x} preserves the leftmost column on equal costs.
    // A skipped prefix supplies its retained left-side winner.
    // x = dp_column+i: x<width is i < dp_rem; mirror x<L is i < dp_mrem, the E lane is i == dp_mrem.
    wire signed [9:0] dp_rem=$signed({2'b0,width})-$signed({2'b0,dp_column});
    wire signed [9:0] dp_mrem=$signed({2'b0,mirror_l})-$signed({2'b0,dp_column});
    logic [23:0] dp_lmask, dp_mmask, dp_emask, dp_redge;
    always_comb for (int i=0;i<24;i++) begin
        dp_lmask[i]=10'sd0+i<dp_rem;
        dp_mmask[i]=10'sd0+i<dp_mrem;
        dp_emask[i]=10'sd0+i==dp_mrem;
        dp_redge[i]=10'sd0+i+1>=dp_rem;   // no R: x+1 >= width
    end
    // Leftmost-wins min tree on the 16-bit cost, index built per level (valid costs < 2^15).
    wire [15:0] mt_v [0:62];
    wire [4:0] mt_i [0:62];
    for (genvar i=0;i<32;i++) begin : G_WB_MIN_LEAF
        if (i<DP_LANES) assign mt_v[31+i]=dp_lmask[i] && (!checkpoint_mirror || dp_mmask[i]) ? dp_value[i] : 16'hffff;
        else assign mt_v[31+i]=16'hffff;
        assign mt_i[31+i]=5'(i);
    end
    for (genvar i=0;i<31;i++) begin : G_WB_MIN_NODE
        wire rgt=mt_v[2*i+2]<mt_v[2*i+1];
        assign mt_v[i]=rgt ? mt_v[2*i+2] : mt_v[2*i+1];
        assign mt_i[i]=rgt ? mt_i[2*i+2] : mt_i[2*i+1];
    end
    assign min_tree0=mt_v[0]==16'hffff ? 24'hffffff : {mt_v[0],dp_column+{3'd0,mt_i[0]}};
`ifndef SYNTHESIS
    wire [23:0] ref_min_tree [0:62];
    for (genvar i=0;i<32;i++) begin : G_REF_MIN_LEAF
        if (i<DP_LANES) begin
            wire [7:0] x=dp_column+8'(i);
            assign ref_min_tree[31+i]=x<width && (!checkpoint_mirror || x<mirror_l) ? {dp_value[i],x} : 24'hffffff;
        end else assign ref_min_tree[31+i]=24'hffffff;
    end
    for (genvar i=0;i<31;i++) begin : G_REF_MIN_NODE
        assign ref_min_tree[i]=ref_min_tree[2*i+1]<ref_min_tree[2*i+2] ? ref_min_tree[2*i+1] : ref_min_tree[2*i+2];
    end
    always_ff @(posedge i_clk) if (!i_rst && dp_valid && min_tree0!==ref_min_tree[0])
        $fatal(1,"SCE319 min tree differs %h vs %h",min_tree0,ref_min_tree[0]);
`endif

    `include "forward_collar.svh"

    // SCE318 B packet. The bad skip group (registered checkpoint_bad) was refused at T before B;
    // now it fires and its packet is dropped as the restart cancels the pass at T+1. Any other
    // pending packet lands even under restart/i_start, as its write landed at T before B.
    always_ff @(posedge i_clk) begin
        if (i_rst) begin
            pk1<='0;
            pk2<='0;
        end else begin
            pk2<=pk1;
            if (checkpoint_bad && !ck_bad_fused_r) begin
                pk2.g3<=0; pk2.live<=0; pk2.pix<=0; pk2.rec<=0; pk2.term<=0;
            end
            pk1.fire<=map_input_ready;
            pk1.g3<=checkpoint_full_g3;
            pk1.live<=mirror_live_g;
            pk1.pix<=checkpoint_skip_g4 && checkpoint_depth==0 && checkpoint_band<7;
            pk1.rec<=mirror_rec;
            pk1.term<=mirror_term;
            pk1.row<=dp_row;
            pk1.wide<=checkpoint_wide;
            pk1.dirs<=dp_dirs[1:0];
            pk1.ck<={dp_value[23][14:0],dp_dirs[47:46]==2'd2};
        end
    end
`ifdef SCE319_B_SHIM
    // Sim-only stand-in for writer B on writer A: A's tags are valid at T, delay them to T+2.
    logic [191:0] shim_tags1, shim_tags2;
    logic [31:0] shim_live1, shim_live2;
    always_ff @(posedge i_clk) begin
        shim_tags1<=checkpoint_tags; shim_tags2<=shim_tags1;
        shim_live1<=mirror_live32;   shim_live2<=shim_live1;
    end
    assign late_tags=shim_tags2;
    assign late_live32=shim_live2;
    assign late_tags_valid=pk2.fire;
    assign map_bottom_valid=1'b1;
`else
    assign late_tags=checkpoint_tags;
    assign late_live32=mirror_live32;
`endif
`ifndef SYNTHESIS
    always_ff @(posedge i_clk) if (!i_rst) begin
        if (state==G4_START && ({pk1.g3,pk1.live,pk1.pix,pk1.rec,pk1.term,pk2.g3,pk2.live,pk2.pix,pk2.rec,pk2.term}!=0))
            $fatal(1,"SCE319 B tag packet pending at G4_START");
        if (pk2.fire!==late_tags_valid)
            $fatal(1,"SCE319 B packet/o_s3_tags_valid disagree fire=%b valid=%b",pk2.fire,late_tags_valid);
        if ((pk2.rec || pk2.term) && (collar_restore || collar_full))
            $fatal(1,"SCE319 B collar packet collides with a FULL/restore collar write");
    end
`endif

    // dp_column is a multiple of 24 whenever dp_valid (asserted below), so lane i reads
    // word dp_word lane i, its neighbours, and the edge lanes of words dp_word-1/+1.
    wire [2:0] dp_word=word_of(dp_column);
    wire [2:0] dp_word_lo=dp_word-3'd1, dp_word_hi=dp_word+3'd1;
    wire [7:0]  dp_up [0:23], dp_lraw [0:23], dp_rraw [0:23];
    wire [15:0] dp_c0 [0:23], dp_c1 [0:23];
    wire [7:0]  dp_wrap_left=pixels[dp_slot][width-1'b1];
    wire [7:0]  dp_pixel0=dp_slot ? pixels[1][0] : pixels[0][0];
    for (genvar i=0;i<24;i++) begin : G_DP_TAP
        assign dp_up[i]=pw[!dp_slot][dp_word][i];
        if (i==0) assign dp_lraw[i]=pw[dp_slot][dp_word_lo][23];
        else assign dp_lraw[i]=pw[dp_slot][dp_word][i-1];
        if (i==23) begin
            assign dp_rraw[i]=pw[dp_slot][dp_word_hi][0];
            assign dp_c1[i]=cw[dp_word_hi][0];
        end else begin
            assign dp_rraw[i]=pw[dp_slot][dp_word][i+1];
            assign dp_c1[i]=cw[dp_word][i+1];
        end
        assign dp_c0[i]=cw[dp_word][i];
    end

    // SCE319 R0 narrow DP (after Fable p9_dp_new): per-word lane masks instead of per-lane int
    // compares, single-subtract abs, 16-bit sums, parallel L<U, R<U, R<L. M(y,x) <= 255*y < 2^15,
    // so the original 65535 saturation is unreachable (checked against the reference in sim).
    wire dp_at_zero=dp_column==8'd0;
    wire dp_at_boundary=checkpoint_skip && dp_column==checkpoint_boundary;
    wire [15:0] dp_left0=dp_at_boundary ? checkpoint_prev_cost95 : old_left;
    wire [7:0] dp_left_pix0=dp_at_boundary ? collar_left :
                            dp_at_zero && wb_seed_valid && wb_wrap_return ? raw_q_data[8*wb_wrap_lane+:8] :
                            dp_at_zero ? dp_wrap_left : dp_lraw[0];
    wire [7:0] dp_right_edge=checkpoint_skip ? collar_wrap : dp_pixel0;
    function automatic logic [7:0] absd(input logic [7:0] a, b);
        logic [8:0] d;
        d={1'b0,a}-{1'b0,b};
        return d[8] ? 8'(~d[7:0])+8'd1 : d[7:0];
    endfunction
    logic [23:0] dp_live, dp_elane;
    logic [15:0] dp_old [0:23];
    always_comb begin : data_path
        dp_dirs=0;
        for (int i=0;i<DP_LANES;i++) begin
            logic [7:0] u, l, r, a, bb, c;
            logic [15:0] mu, ml, mr;
            logic [16:0] sl, sr;
            logic lw, ru, rl, rw, nol, nor_;
            dp_live[i]=dp_valid && dp_lmask[i] && (!checkpoint_mirror || dp_mmask[i]);
            dp_elane[i]=dp_valid && checkpoint_mirror && dp_emask[i];
            dp_old[i]=dp_row==1 ? 16'd0 : dp_c0[i];
            u=dp_up[i];
            l=i==0 ? dp_left_pix0 : dp_lraw[i];
            r=dp_lmask[i] && dp_redge[i] ? dp_right_edge : dp_rraw[i];
            mu=dp_old[i];
            ml=i==0 ? dp_left0 : (dp_row==1 ? 16'd0 : dp_c0[i-1]);
            mr=dp_row==1 ? 16'd0 : dp_c1[i];
            a=absd(u,l); bb=absd(u,r); c=absd(r,l);
            sl={1'b0,ml}+{9'd0,a};
            sr={1'b0,mr}+{9'd0,bb};
            nol=i==0 && dp_at_zero;
            nor_=dp_redge[i];
            lw=!nol && sl<{1'b0,mu};
            ru=!nor_ && sr<{1'b0,mu};
            rl=!nor_ && sr<sl;
            rw=lw ? rl : ru;
            dp_value[i]=dp_live[i] ? 16'((rw ? sr : lw ? sl : {1'b0,mu})+{9'd0,c}) :
                        dp_elane[i] ? {1'b0,mirror_ck_m} : 16'd0;
            mirror_lpost[i]=dp_elane[i] ? 17'({1'b0,ml}+{9'd0,absd(u,dp_lraw[i])}+{9'd0,absd(dp_rraw[i],dp_lraw[i])}) : 17'd0;
            if (dp_live[i]) dp_dirs[2*i+:2]=rw ? 2'd2 : lw ? 2'd1 : 2'd0;
        end
        left_next=dp_left0;
        for (int i=0;i<DP_LANES;i++) if (dp_live[i]) left_next=dp_old[i];
    end
`ifndef SYNTHESIS
    logic [15:0] ref_dp_value [0:DP_LANES-1];
    logic [16:0] ref_mirror_lpost [0:DP_LANES-1];
    logic [2*DP_LANES-1:0] ref_dp_dirs;
    logic [15:0] ref_left_next;
    always_comb begin : data_path_ref
        integer x, upper, right, left, old, side, best;
        logic [1:0] direction;
        ref_dp_dirs = 0;
        ref_left_next = checkpoint_skip && dp_column==checkpoint_boundary ? checkpoint_prev_cost95 : old_left;
        for (integer i = 0; i < DP_LANES; i++) begin
            x = int'(dp_column) + i;
            ref_dp_value[i] = 0;
            ref_mirror_lpost[i] = 0;
            if (dp_valid && checkpoint_mirror && x==int'(mirror_l)) begin
                // Epoch column E: its own L candidate is the only input that changed.
                // Keep M(y,E) in costs[L] as the next row's R neighbour of L-1.
                upper = int'(dp_up[i]);
                left = int'(dp_lraw[i]);
                right = int'(dp_rraw[i]);
                ref_mirror_lpost[i] = 17'(int'(ref_left_next) + int'(abs_diff(8'(upper), 8'(left))) +
                                      int'(abs_diff(8'(right), 8'(left))));
                ref_dp_value[i] = {1'b0,mirror_ck_m};
            end else if (dp_valid && x<int'(width) && (!checkpoint_mirror || x<int'(mirror_l))) begin
                old = dp_row==1 ? 0 : int'(dp_c0[i]);
                upper = int'(dp_up[i]);
                left = checkpoint_skip && x==int'(checkpoint_boundary) ? int'(collar_left) :
                       x==0 && wb_seed_valid && wb_wrap_return ?
                       int'(raw_q_data[8*wb_wrap_lane+:8]) :
                       x==0 ? int'(dp_wrap_left) : int'(dp_lraw[i]);
                right = checkpoint_skip && x+1==int'(width) ? int'(collar_wrap) :
                        x+1==int'(width) ? int'(dp_pixel0) : int'(dp_rraw[i]);
                best = old;
                direction = 0;
                if (x != 0) begin
                    side = int'(ref_left_next) + int'(abs_diff(8'(upper), 8'(left)));
                    if (side < best) begin
                        best = side;
                        direction = 1;
                    end
                end
                if (x+1 < int'(width)) begin
                    side = (dp_row==1 ? 0 : int'(dp_c1[i])) +
                           int'(abs_diff(8'(upper), 8'(right)));
                    if (side < best) begin
                        best = side;
                        direction = 2;
                    end
                end
                ref_dp_value[i] = best>=65535 ? 16'hffff : 16'(best + int'(abs_diff(8'(right), 8'(left))));
                ref_dp_dirs[2*i+:2] = direction;
                ref_left_next=16'(old);
            end
        end
    end

    always_ff @(posedge i_clk) if (!i_rst) begin
        if (dp_dirs!==ref_dp_dirs || left_next!==ref_left_next)
            $fatal(1,"SCE319 narrow DP dirs/left differ");
        for (int i=0;i<DP_LANES;i++)
            if (dp_value[i]!==ref_dp_value[i] || mirror_lpost[i]!==ref_mirror_lpost[i])
                $fatal(1,"SCE319 narrow DP lane %0d differs: %0d vs %0d",i,dp_value[i],ref_dp_value[i]);
    end
`endif

    // An atomic read vector has priority. Each write head walks the
    // suffix for its own lane on accepted edges, including mixed edges.
    assign read_accepted=!i_rst && (|read_p_valid) && !(|(read_p_valid & ~i_bank_ready));
    assign accepted=read_accepted || (|wb_p_grant); // RAW traffic observer
    for (genvar lane=0;lane<24;lane++) begin : G_WB_HEAD
        wire [7:0] x=8'(24*int'(wb_word[lane])+lane);
        wire lane_wrap=merge_issue && lane>=int'(mirror_split);
        assign lane_word[lane]=lane_wrap ? 3'(write_words-1) : read_word;
        assign read_valid[lane]=(wb_ahead_read || (fetch_allowed && int'(rd_issue)<word_count)) &&
                                lane+24*int'(lane_word[lane])<int'(store_width);
        assign wb_valid[lane]=wb_active && (24*int'(wb_word[lane])+lane)<int'(width);
        assign wb_data[8*lane+:8]=wb_valid[lane] ? pw[selected_row][wb_word[lane][2:0]][lane] : 8'd0;
        assign read_valid_wr[lane]=prefetch && row!=127 && int'(rd_issue)<word_count &&
                                   lane+24*int'(rd_issue[2:0])<int'(store_width);
        assign wb_pending_wr[lane]=wb_valid[lane] &&
                               (!wb_grant_wr[lane] || (24*int'(wb_word[lane])+lane+24)<int'(width));
        assign wb_pending[lane]=wb_valid[lane] &&
                               (!wb_grant[lane] || (24*int'(wb_word[lane])+lane+24)<int'(width));
    end

    // The normal RAW path uses the existing row-phase rotation. The map
    // and cone issue in physical order. Bank/address ownership is disjoint:
    // a live RAW sample never uses an x188..191 hole.
    assign cone_phase=state==G4_START || state==MAP_START || state==MAP_WAIT || state==G4_WAIT;
    // Only an ordinary FULL pass may reuse the scan pixel slots here.
    // The MAP chain has published y0 and no later result can undo a veto.
    // Keep the last row1 word for the ordinary READ_ROW -> DP_ROW handoff.
    wire bt_next_full=remaining>1 && pending<3 &&
                      (!checkpoint_full_valid || (epoch_mirror ? (seam_m_unsafe || mirror_rb.m_unsafe || !next_streams) :
                                                                 (seam_unsafe || unsafe_result))) &&
                      word_count==int'(width_words22);
    wire bt_prefetch_fire=state==G4_WAIT && bt_next_full && !i_rst &&
                          (!forward_read_row[0] || int'(rd_issue)+1<word_count) &&
                          !(|(raw_p_valid | map_r_grant | map_w_grant | cone_r_grant)) &&
                          (&i_bank_ready);
    wire bt_word_wrap=bt_prefetch_fire && int'(rd_issue)+1==word_count;
    wire [3:0] bt_next_word=bt_word_wrap ? 4'd0 : rd_issue+4'(bt_prefetch_fire);
    wire [7:0] bt_next_row=forward_read_row+8'(bt_word_wrap);
    wire [23:0] bt_prefetch_mask;
    always_ff @(posedge i_clk) begin
        if (i_rst) bt_prefetch_flight<=0;
        else bt_prefetch_flight<={bt_prefetch_flight[1:0],bt_prefetch_fire};
    end

    // SCE327: raw read descriptor, aligned with the banks' fixed 3-edge read latency. Only the
    // hole banks return a tag, so raw rebuilds the {row,word} of its own lanes from this pipe.
    typedef struct packed { logic [6:0] row; logic [2:0] word, alt; logic [4:0] split; logic merge; } rdesc_t;
    rdesc_t rdesc_now, rdesc [0:2];
    always_comb begin
        rdesc_now.row=bt_prefetch_fire ? forward_read_row[6:0] : read_row;
        rdesc_now.word=bt_prefetch_fire ? rd_issue[2:0] : read_word;
        rdesc_now.alt=3'(write_words-1);
        rdesc_now.split=mirror_split;
        rdesc_now.merge=!bt_prefetch_fire && merge_issue;
    end
    always_ff @(posedge i_clk) begin
        rdesc[0]<=rdesc_now; rdesc[1]<=rdesc[0]; rdesc[2]<=rdesc[1];
    end
    for (genvar b=0;b<24;b++) begin : G_BANK_ROUTE
        localparam int PEER=(b+12)%24;
        assign bt_prefetch_mask[b]=bt_prefetch_fire &&
                    24*int'(rd_issue)+(forward_read_row[0] ? PEER : b)<int'(store_width);
        wire wb_offer=row[0] ? wb_valid[PEER] : wb_valid[b];
        wire [2:0] wb_addr_word=row[0] ? wb_word[PEER][2:0] : wb_word[b][2:0];

        assign read_p_valid[b]=read_row[0] ? read_valid[PEER] : read_valid[b];
        assign wb_p_grant[b]=!i_rst && wb_offer && !read_p_valid[b] && i_bank_ready[b];
        assign wb_grant[b]=row[0] ? wb_p_grant[PEER] : wb_p_grant[b];
        assign read_p_valid_wr[b]=fetch_row[0] ? read_valid_wr[PEER] : read_valid_wr[b];
        assign wb_p_grant_wr[b]=!i_rst && wb_offer && !read_p_valid_wr[b] && i_bank_ready[b];
        assign wb_grant_wr[b]=row[0] ? wb_p_grant_wr[PEER] : wb_p_grant_wr[b];
        assign raw_p_valid[b]=read_p_valid[b] || wb_p_grant[b];
        assign raw_p_addr[10*b+:10]=read_p_valid[b] ? {read_row,read_row[0] ? lane_word[PEER] : lane_word[b]} :
                                                      {row,wb_addr_word};
        assign raw_p_data[8*b+:8]=read_p_valid[b] ? 8'd0 :
                                   row[0] ? wb_data[8*PEER+:8] : wb_data[8*b+:8];

        assign map_r_grant[b]=map_r_valid[b] && !raw_p_valid[b] && i_bank_ready[b];
        assign map_w_grant[b]=map_w_valid[b] && !map_r_valid[b] && !raw_p_valid[b] &&
                              i_bank_ready[b];
        assign cone_r_ready[b]=!map_r_valid[b] && !map_w_valid[b] &&
                               !raw_p_valid[b] && i_bank_ready[b];
        assign cone_r_grant[b]=cone_r_valid[b] && cone_r_ready[b];
        assign o_bank_valid[b]=(read_accepted && read_p_valid[b]) || wb_p_grant[b] ||
                               map_r_grant[b] || map_w_grant[b] || cone_r_grant[b] || bt_prefetch_mask[b];
        assign o_bank_write[b]=wb_p_grant[b] || map_w_grant[b];
        assign o_bank_addr[10*b+:10]=bt_prefetch_mask[b] ? {forward_read_row[6:0],rd_issue[2:0]} :
                                      raw_p_valid[b] ? raw_p_addr[10*b+:10] :
                                      map_r_valid[b] ? map_r_addr[10*b+:10] :
                                      map_w_valid[b] ? map_w_addr[10*b+:10] : cone_r_addr[10*b+:10];
        assign o_bank_data[8*b+:8]=raw_p_valid[b] ? raw_p_data[8*b+:8] : map_w_data[8*b+:8];
        assign o_bank_tag[10*b+:10]=o_bank_addr[10*b+:10];

        wire choose_peer=i_bank_rsp_valid[PEER] && rdesc[2].row[0];
        wire hole=(&i_bank_rsp_tag[10*b+:3]) &&
                  (i_bank_rsp_tag[10*b+3] ? b>=8 && b<=11 : b>=20 && b<=23);
        assign map_q_valid[b]=cone_phase && !bt_prefetch_q && i_bank_rsp_valid[b] && hole;
        assign cone_q_valid[b]=cone_phase && !bt_prefetch_q && i_bank_rsp_valid[b] && !hole;
        wire [8:0] reply_slot={i_bank_rsp_tag[10*b+4+:6],3'(b%4+(b>=20 ? 4 : 0))};
        // SCE319: compact63_query reads i_q_data only at its hole banks 8..11 and 20..23
        // (lane_bank); the other 16 patch lanes are dead.
        if (!((b>=8 && b<=11) || b>=20)) assign map_query_data[8*b+:8]=8'd0;
        else assign map_query_data[8*b+:8]=checkpoint_mirror ?
                                              mirror_patch(i_bank_rsp_data[8*b+:8],int'(reply_slot)-63*int'(read_band),read_band) :
                                              checkpoint_patch(i_bank_rsp_data[8*b+:8],
                                              int'(reply_slot)-63*int'(read_band),read_band);
        assign raw_q_valid[b]=(!cone_phase || bt_prefetch_q) &&
                         ((i_bank_rsp_valid[b] && !rdesc[2].row[0]) || choose_peer);
        assign raw_q_data[8*b+:8]=choose_peer ? i_bank_rsp_data[8*PEER+:8] : i_bank_rsp_data[8*b+:8];
        assign raw_q_tag[10*b+:10]={rdesc[2].row,rdesc[2].merge && b>=int'(rdesc[2].split) ? rdesc[2].alt : rdesc[2].word};
    end

    sce255_compact63_write #(.LANES(DP_LANES)) map_write (
        .i_clk(i_clk), .i_rst(i_rst), .i_cancel(checkpoint_restart),
        .i_s3_valid(dp_valid), .o_s3_ready(map_writer_ready),
        .i_s3_row(dp_row), .i_s3_x(dp_column+mk), .i_width(width+mk), .i_s3_dirs(dp_dirs),
        .i_skip(checkpoint_skip), .i_left_seed(checkpoint_prev_tag95), .i_anchor_x(best_x+mk), .o_bottom_ancestor(map_bottom_primed),
        .o_w_valid(map_w_valid), .o_w_addr(map_w_addr), .o_w_data(map_w_data), .i_w_grant(map_w_grant),
        .o_quiescent(map_idle), .o_busy_next(map_busy_next), .o_table_done(), .o_done_band(), .o_s3_tags(checkpoint_tags),
`ifndef SCE319_B_SHIM
        .o_s3_tags_valid(late_tags_valid),
        .i_s3_word(dp_word),
        .o_bottom_valid(map_bottom_valid),
`endif
       
        .o_prev_f96(checkpoint_last_f96), .i_wide_boundary(checkpoint_wide),
        .i_mirror(checkpoint_mirror), .i_mk(mirror_k), .i_mesel(mirror_esel), .i_mseed(mirror_seed),
        .i_mcount(mirror_count), .o_mhist(mirror_hist), .o_live32(mirror_live32), .i_s3_last(merge_last)
    );
    assign map_bottom=map_bottom_primed-mk;

    // The forward bound is an address hint for the immutable seven tables.
    // Only the real G4 result can accept the first architectural query.
    wire [7:0] warm_hint=anchors[7];
    wire hint_miss=g4_y112_valid && warm_started && g4_y112_x!=warm_hint;
    wire first_read=map_idle && !warm_started &&
                    (state==G4_START || state==MAP_START || state==MAP_WAIT);
    wire continue_read=read_result && read_band!=0;
    wire read_start=(first_read || continue_read) && map_query_ready;
    wire [7:0] first_read_x=(state==MAP_WAIT || query_seed_valid && state==MAP_START)
                             ? query_x : warm_hint;
    wire returning_demand=read_result && read_band==map_index;
    assign map_result=state==MAP_WAIT && (warm_valid[map_index] || returning_demand);
    assign map_answer=returning_demand ? read_answer : anchors[map_index];
    wire map_next=map_result && map_index!=0;
    wire arch_query_accept=(state==MAP_START && map_idle && query_seed_valid) || map_next;
    wire [2:0] arch_query_band=map_next ? map_index-3'd1 : map_index;
    wire [7:0] arch_query_x=map_next ? map_answer : query_x;

    always_ff @(posedge i_clk) begin
        if (i_rst || i_start || cut_retire || hint_miss) begin
            warm_valid<=0;
            warm_started<=0;
        end else begin
            if (first_read && read_start) warm_started<=1;
            if (read_result) warm_valid[read_band]<=1;
        end
    end

    assign read_answer=read_answer_primed-mk;
    // SCE319/SCE325: (read_answer-mk)+mk == o_ancestor and width+mk == epoch width when mirrored
    // (mod 256), so drive the query without the sub/add chains (bit-identical).
    wire [7:0] map_width_mk=checkpoint_mirror ? checkpoint_epoch_width : width;
`ifndef SYNTHESIS
    always_ff @(posedge i_clk) if (!i_rst && map_width_mk!=8'(width+mk))
        $fatal(1, "SCE319 map_width_mk differs from width+mk");
`endif
    sce255_compact63_query #(.CHAIN(1)) map_read (
        .i_clk(i_clk), .i_rst(i_rst), .i_cancel(hint_miss),
        .i_query_valid(first_read || continue_read), .o_query_ready(map_query_ready),
        .i_query_col(continue_read ? read_answer_primed : 8'(first_read_x+mk)), .i_width(map_width_mk),
        .i_query_band(continue_read ? read_band-3'd1 : 3'd6),
        .i_rank_base(mk),
        .o_m_valid(map_r_valid), .o_m_addr(map_r_addr), .i_m_grant(map_r_grant),
        .i_q_valid(map_q_valid),
        .i_q_addr(i_bank_rsp_tag), .i_q_data(map_query_data),
        .o_result_valid(read_result), .o_ancestor(read_answer_primed), .i_result_ready(1'b1),
        .o_quiescent(), .o_response_band(read_band)
    );

    for (genvar a=0;a<9;a++)
        assign g4_anchors[8*a+:8]=anchors[a];

    // A completed physical MAP lookup can prepare a private CAP/G4 plane.
    // Architectural MAP retirement alone permits tracing that plane into
    // the cut history. Geometry and authorization have distinct lifetimes.
    wire [7:0] prepared_bands;
    // The bottom cone keeps its original geometry until true y112 retires.
    // A bad address hint can yield an unusable provisional upper endpoint.
    wire band6_in_range=abs_diff(anchors[7],anchors[6])<=16;
    wire [6:0] prepare=warm_valid & ~prepared_bands[6:0];
    wire [7:0] geometry_valid={state==G4_START,prepare[6] && band6_in_range,prepare[5:0]};
    wire [7:0] trace_permit;
    assign trace_permit[7]=1'b1;
    for (genvar b=0;b<7;b++) begin : G_TRACE_PERMIT
        assign trace_permit[b]=state==G4_WAIT || (state==MAP_WAIT &&
                            (int'(map_index)<b || (int'(map_index)==b && map_result)));
    end

    sce255_cap128_cone #(.SHARE_CK(1),.SHARE_COLLAR(1)) cap (
        .i_collar_write(collar_write[0+:203]), .i_collar_data(collar_data[0+:1624]),
        .o_collar_live(collar_live[0+:1624]),
        .i_frontier_mask(pk2.live ? {32'd0,32'hffffffff} : checkpoint_f_write_mask),
        .i_frontier_data(pk2.live ? {32'd0,late_live32} : checkpoint_f_write_data),
        .i_frontier_summary({checkpoint_next_d,6'(int'(checkpoint_tag95)-int'(pk_boundary)+17)}),
        .o_frontier_snapshot(checkpoint_frontier_staging),
        .i_ck_write(pk2.g3 || pk2.live), .i_ck_row(pk2.row),
        .i_ck_data(pk2.ck), .o_ck_snapshot(checkpoint_staging),
        .i_clk(i_clk), .i_rst(i_rst), .i_cancel(1'b0), .i_begin(state==G4_START), .i_rewind(hint_miss),
        .i_width(width), .i_pending(pending), .i_cuts(cuts),
        .i_band_valid(geometry_valid), .i_anchors(g4_anchors),
        .o_r_valid(cone_r_valid), .o_r_addr(cone_r_addr), .i_r_ready(cone_r_ready), .i_r_grant(cone_r_grant),
        .i_q_valid(cone_q_valid), .i_q_addr(i_bank_rsp_tag), .i_q_data(i_bank_rsp_data),
        .o_row_valid(g4_band_row_valid), .i_row_ready(g4_band_row_ready),
        .o_row_depth(g4_band_row_depth), .o_row_dirs(g4_band_row_dirs),
        .o_reserved(cone_reserved), .o_cells(cone_cells), .o_done(cone_done)
    );

    sce255_g4_trace #(.SHARE_COLLAR(1)) g4 (
        .i_collar_write(collar_write[203+:181]), .i_collar_data(collar_data[1624+:1448]),
        .o_collar_live(collar_live[1624+:1448]),
        .i_clk(i_clk), .i_rst(i_rst), .i_cancel(1'b0),
        .i_begin(state==G4_START), .i_width(width), .i_anchors(g4_anchors),
        .i_band_valid(geometry_valid), .i_trace_permit(trace_permit),
        .i_rewind(hint_miss), .o_prepared(prepared_bands),
        .i_row_valid(g4_band_row_valid), .o_row_ready(g4_band_row_ready),
        .i_row_depth(g4_band_row_depth), .i_row_dirs(g4_band_row_dirs),
        .o_issue(g4_issue), .o_issue_band(g4_issue_band), .o_issue_chunk(g4_issue_chunk),
        .o_result_valid(g4_result_valid), .o_result_band(g4_result_band),
        .o_result_y(g4_result_y), .o_result_count(g4_result_count), .o_result_x(g4_result_x), .o_result_prior(g4_result_prior),
        .o_y112_valid(g4_y112_valid), .o_y112_x(g4_y112_x), .o_done(g4_done)
    );

    // Egress window: bytes column..column+6 lie in words column/24 and lanes 0..5 of the next.
    wire [2:0] out_word=word_of(column);
    wire [4:0] out_off=5'(column-8'(24*int'(out_word)));
    wire [2:0] out_word_hi=out_word+3'd1;
    wire [7:0] out_cat [0:29];
    logic [7:0] out_win [0:6];
    for (genvar l=0;l<30;l++) begin : G_OUT_CAT
        if (l<24) assign out_cat[l]=pw[selected_row][out_word][l];
        else assign out_cat[l]=pw[selected_row][out_word_hi][l-24];
    end
    always_comb for (int j=0;j<7;j++) out_win[j]=out_cat[int'(out_off)+j];

    always_comb begin : output_order
        o_done = state == DONE;
        o_out_valid = !i_rst && state == OUTPUT_ROW && emit_next <= int'(width);
        o_out_data = 0;
        for (integer i = 0; i < 4; i++) begin
            if (o_out_valid) begin
                if (i < int'(carry_size))
                    o_out_data[31-i*8-:8] = carry[i];
                else
                    o_out_data[31-i*8-:8] = out_win[i-int'(carry_size)];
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
            map_column <= 0;
            map_index <= 0;
            selected_row <= 0;
            rd_issue <= 0;
            rd_take <= 0;
            forward_read_row <= 0;
            for (int b=0;b<24;b++) wb_word[b]<=0;
            column <= 0;
            old_left <= 0;
            wb_seed_done <= 0;
            best_value <= 16'hffff;
            best_x <= 0;
            carry_size <= 0;
        end else begin
            if (read_result) anchors[read_band]<=read_answer;
            for (int b=0;b<24;b++) begin
                if ((state==READ_ROW && fetch_done && fused_wb) ||
                    (row_retire && fused_wb && row!=127 && fetch_done)) begin
                    wb_word[b]<=first_write_word+4'(first_changed<int'(width) && b<int'(first_changed_lane));
                end else if (wb_grant[b]) wb_word[b]<=wb_word[b]+1'b1;
            end
            // At bottom handoff these right-side costs and row FFs are
            // retired. A forced-FULL next-cut prefetch may take priority.
            if (state==G4_START) begin
                for (int x=0;x<92;x++) begin
                    costs[96+x]<=collar_live[16*x+:16];
                    pixels[0][96+x]<=collar_live[8*(184+x)+:8];
                    pixels[1][96+x]<=collar_live[8*(276+x)+:8];
                end
                for (int x=0;x<5;x++) pixels[0][91+x]<=collar_live[8*(368+x)+:8];
                for (int x=0;x<11;x++) pixels[1][84+x]<=collar_live[8*(373+x)+:8];
            end
            if (!forward_scan && state!=G4_WAIT) forward_read_row<=0;
            if (bt_prefetch_fire) begin
                rd_issue<=bt_next_word;
                forward_read_row<=bt_next_row;
            end
            if (read_accepted) begin
                if (forward_scan && (int'(rd_issue)+1==word_count || merge_issue)) begin
                    rd_issue<=first_read_word;
                    forward_read_row<=forward_read_row+1'b1;
                end else if (forward_scan && checkpoint_mirror && rd_issue==mirror_word)
                    rd_issue<=4'(word_count-1);
                else rd_issue<=rd_issue+1'b1;
            end
            if ((|raw_q_valid) && retry_drain==0) begin
                // Lane b lands at x = stored - d, d in 0..4: x's sources are lanes x%24+d.
                // SCE319 (i): the lane-aligned select (ing_*) picks them once per lane l = x%24.
                for (int x=0;x<188;x++) begin
                    if (ing_v1[x%24] && int'(ing_w1[x%24])==x/24) pixels[pixel_slot][x]<=ing_d1[x%24];
                    if (ing_v2[x%24] && int'(ing_w2[x%24])==x/24) pixels[pixel_slot][x]<=ing_d2[x%24];
                end
                if (!tagged_raw_q) rd_take<=rd_take+1'b1;
            end
            if (i_load_valid) begin
                // i_load_x is 24*word+4*quad (SCE.sv): byte x comes from quad x/4, byte x%4.
                for (int x=0;x<188;x++)
                    if (int'(i_load_x[7:2])==x/4)
                        pixels[i_load_row[0]][x]<=i_load_data[31-8*(x%4)-:8];
            end
            if (pk2.pix) begin // SCE318 B: checkpoint_skip_g4 && depth==0 && band<7, at T+2
                for (int n=0;n<28;n++) begin
                    if (int'(pk_band)==n/4) begin
                        if (n<21) pixels[0][70+n]<=checkpoint_next_r[8*(n%4)+:8];
                        else pixels[1][77+n-21]<=checkpoint_next_r[8*(n%4)+:8];
                    end
                end
            end
            if (dp_step) begin
                if (dp_row==127) begin
                    {best_value,best_x}<=bottom_min_next;
                    if (checkpoint_full_g3) bottom_left_x<=bottom_min_next[6:0];
                end
                for (int x=0;x<188;x++) begin
                    if (int'(dp_word)==x/24 && x<int'(width) && (!checkpoint_mirror || x<=int'(mirror_l)))
                        costs[x]<=dp_value[x%24];
                end
                old_left<=left_next;
                if (wb_seed_fire) wb_seed_done<=1;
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
                        job <= i_seam_num==0 ? EMIT : FORWARD;
                        state <= i_load_valid ? INGRESS_ROW : READ_ROW;
                    end
                end
                INGRESS_ROW: if (load_last) begin
                    column<=0;
                    old_left<=0;
                    if (row==0) begin
                        row<=1;
                        selected_row<=1;
                    end else state<=DP_ROW;
                end
                READ_ROW: if (forward_scan) begin
                    if (retry_drain==0 && raw_q_valid[0] && pixel_row==1 &&
                        (int'(pixel_word)+1==word_count || (mirror_merge && pixel_word==mirror_word[2:0]))) begin
                        row<=1;
                        selected_row<=1;
                        column<=first_dp_x;
                        old_left<=0;
                        state<=DP_ROW;
                    end
                end else if (fetch_done) begin
                    rd_issue<=(fused_wb ? first_read_word : 4'd0)+4'(fused_wb && ((wb_ahead_read && read_accepted) ||
                                            int'(rd_issue)>word_count));
                    rd_take<=fused_wb ? first_read_word : 4'd0;
                    column<=(wb_seed_done || wb_seed_fire) ? first_dp_x+8'(DP_LANES) : first_dp_x;
                    if (!(wb_seed_done || wb_seed_fire)) old_left<=0;
                    wb_seed_done<=0;
                    case (job)
                        FORWARD: begin
                            if (row==0) begin
                                if (fused_wb) state<=WRITE_ROW;
                                else begin
                                    row<=row+1'b1;
                                    selected_row<=!selected_row;
                                end
                            end else state<=DP_ROW;
                        end
                        EMIT: state<=OUTPUT_ROW;
                        default: state<=IDLE;
                    endcase
                end
                DP_ROW: if (map_input_ready) begin
                    column<=checkpoint_mirror && column==mirror_e ? 8'(24*(word_count-1)) : column+8'(DP_LANES);
                    if (dp_row_done && !row_retire) state<=WRITE_ROW;
                end
                // SCE318 B: o_bottom_ancestor is registered; G4_START latches anchors[7] into the
                // bottom cone, so wait here until the writer reports it current.
                BOTTOM, WB_BOTTOM: if (map_bottom_valid) begin
                    anchors[8]<=best_x;
                    anchors[7]<=map_bottom; // endpoint bound for the independent bottom G4 cone
                    map_index<=3'd6;
                    state<=G4_START;
                end
                G4_START: begin
                    rd_issue<=0;
                    if (!checkpoint_skip) begin
                        // At this edge the final WB has retired and CAP has
                        // not consumed any new data. Use pre-edge DP costs
                        // for the left minimum before reassigning the slots.
                        costs[95]<=costs[bottom_left_x];
                        for (int n=0;n<72;n++) pixels[1][4+n]<=checkpoint_frontier_staging[8*n+:8];
                        pixels[1][76]<={2'b0,checkpoint_frontier_staging[576+:6]};
                        for (int y=1;y<=94;y++) costs[y-1]<=checkpoint_staging[16*(y-1)+:16];
                        for (int y=95;y<=127;y++) begin
                            pixels[0][4+2*(y-95)]<=checkpoint_staging[16*(y-1)+:8];
                            pixels[0][5+2*(y-95)]<=checkpoint_staging[16*(y-1)+8+:8];
                        end
                    end
                    state<=MAP_START;
                end
                MAP_START: begin
                    if (g4_y112_valid) begin
                        map_column<=g4_y112_x;
                        anchors[7]<=g4_y112_x;
                    end
                    if (arch_query_accept) state<=MAP_WAIT;
                end
                MAP_WAIT: if (map_result) begin
                    anchors[map_index]<=map_answer;
                    if (map_index!=0) begin
                        map_column<=map_answer;
                        map_index<=map_index-1'b1;
                    end else begin
                        state<=G4_WAIT;
                    end
                end
                G4_WAIT: if (cut_retire) begin
                    rd_issue<=next_skip ? checkpoint_word : bt_next_word;
                    rd_take<=next_skip && pending==3 ? checkpoint_word : 4'd0;
                    forward_read_row<=bt_next_row;
                    row<=0;
                    selected_row<=0;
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
                                    carry[i] <= out_win[4-int'(carry_size)+i];
                            end
                            carry_size <= 2'(int'(width)-emit_next);
                            if (row==127) state<=DONE;
                            else begin
                                row<=row+1'b1;
                                selected_row<=!selected_row;
                                if (fetch_done) begin
                                    rd_issue<=0;
                                    rd_take<=0;
                                    column<=0;
                                end else state<=READ_ROW;
                            end
                        end
                    end
                end
                default: state <= IDLE;
            endcase
            if (row_retire) begin
                wb_seed_done<=wb_seed_fire && !fetch_done;
                if (row==127) begin
                    column<=0;
                    if (wb_salvage) state<=READ_ROW; // committed; salvage_end restarts next edge
                    else if (fused_wb && state==WRITE_ROW && map_bottom_valid) begin
                        // The last DP group has already updated compact63 history.
                        anchors[8]<=best_x;
                        anchors[7]<=map_bottom;
                        map_index<=3'd6;
                        state<=G4_START;
                    end else begin
                        state<=fused_wb ? WB_BOTTOM : BOTTOM;
                    end
                end else begin
                    row<=row+1'b1;
                    selected_row<=!selected_row;
                    column<=wb_seed_fire ? first_dp_x+8'(DP_LANES) : first_dp_x;
                    if (!wb_seed_fire) old_left<=0;
                    if (width==188)
                        state<=load_last ? DP_ROW : INGRESS_ROW;
                    else if (stream_forward) state<=DP_ROW;
                    else if (fused_wb && fetch_done) begin
                        rd_issue<=first_read_word;
                        rd_take<=first_read_word;
                        state<=DP_ROW;
                    end else state<=READ_ROW;
                end
            end
            if (checkpoint_restart) begin
                // No BT, seam or RAW write has committed this speculative pass.
                // Ignore its remaining three return stages, then rebuild FULL.
                state<=READ_ROW;
                row<=0; selected_row<=0; rd_issue<=0; rd_take<=0;
                forward_read_row<=0; column<=0; old_left<=0;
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
            if (i_load_valid && !o_load_ready)
                $fatal(1,"ingress replaced live upper pixels");
            if (read_accepted && forward_scan && checkpoint_mirror && rd_issue==0 && forward_read_row==0)
                $display("K309P width=%0d pend=%0d k=%0d split=%0d merge=%0d",width,pending,mirror_k,mirror_split,mirror_merge);
            if (dp_valid && dp_column%24!=0)
                $fatal(1,"SCE319 unaligned DP column=%0d",dp_column);
            if (state==DP_ROW && (dp_step!==dp_step_dp || free_upper_end!=int'(free_upper_dp) ||
                                  dp_row_done!==dp_row_done_dp))
                $fatal(1,"SCE319 DP_ROW step split");
            if (state==WRITE_ROW && wb_row_done!==wb_row_done_wr)
                $fatal(1,"SCE319 WRITE_ROW wb split");
            if (i_load_valid && i_load_x[1:0]!=0)
                $fatal(1,"SCE319 unaligned load x=%0d",i_load_x);
            if (first_changed<0 || first_changed>255)
                $fatal(1,"SCE319 first_changed=%0d",first_changed);
            for (int b=0;b<24;b++)
                if (raw_q_valid[b] && retry_drain==0 && visible_lane[b]!=8'hff &&
                    !(24*int'(q_word[b])+b-int'(visible_lane[b]) inside {[0:4]}))
                    $fatal(1,"SCE319 lane %0d shift stored=%0d visible=%0d",b,24*int'(q_word[b])+b,visible_lane[b]);
            if (wb_seed_fire)
                $display("Z287D %0d %0d %0d %0d",188-int'(width),dp_row,state,wb_wrap_return);
            if (wb_ahead_read && read_accepted)
                $display("Z287R %0d %0d",188-int'(width),read_row);
            if (dp_valid && !map_writer_ready && stream_forward && !checkpoint_restart)
                $fatal(1,"unaccepted streamed S3 row=%0d column=%0d",row,column);
            if ((|raw_q_valid) && retry_drain==0) begin
                if (!(tagged_raw_q || state==READ_ROW || (prefetch && row!=127)) ||
                    int'(pixel_word)>=word_count)
                    $fatal(1,"unexpected RAW Q row=%0d state=%0d",pixel_row,state);
                if (forward_scan && state==DP_ROW &&
                    (int'(pixel_row)!=int'(row)+1 || 24*int'(pixel_word)!=int'(column)))
                    $fatal(1,"wrong Q for streamed S3 row=%0d column=%0d",row,column);
                for (int b=0;b<24;b++) begin
                    automatic logic [2:0] qw=forward_scan && mirror_merge && pixel_word==mirror_word[2:0] &&
                                             b>=int'(mirror_split) ? 3'(write_words-1) : pixel_word;
                    if (raw_q_valid[b] !== (24*int'(qw)+b<int'(store_width)))
                        $fatal(1,"partial RAW Q row=%0d word=%0d lane=%0d",pixel_row,qw,b);
                    if (raw_q_valid[b] && raw_q_tag[10*b+:10] !== {pixel_row,qw})
                        $fatal(1,"stale RAW Q row=%0d word=%0d lane=%0d",pixel_row,pixel_word,b);
                    if (prefetch && state==DP_ROW && raw_q_valid[b] && visible_lane[b]!=8'hff &&
                        int'(visible_lane[b])>=int'(column))
                        $fatal(1,"WB prefetch replaced live upper pixels row=%0d lane=%0d",row,b);
                end
            end
            if (state == OUTPUT_ROW && (!o_out_valid ||
                (row == 127 && emit_next + 4 > int'(width) && emit_next != int'(width))))
                $fatal(1, "raw egress pack row=%0d width=%0d column=%0d carry=%0d", row, width, column, carry_size);
        end
    end
`endif
`ifdef SCE319_DPTRACE
    // SCE319 (iv) cycle model input: every accepted DP group and every BOTTOM entry.
    int dpt_cyc=0;
    always @(posedge i_clk) begin
        dpt_cyc<=dpt_cyc+1;
        if (!i_rst && dp_step)
            $display("DPT G %0d %0d %0d %0d %0d %0d",dpt_cyc,dp_row,dp_column,width,checkpoint_skip,checkpoint_mirror);
        if (!i_rst && (state==BOTTOM || state==WB_BOTTOM || (row_retire && row==127)))
            $display("DPT B %0d %0d",dpt_cyc,state);
        if (!i_rst && checkpoint_restart) $display("DPT R %0d",dpt_cyc);
    end
`endif
endmodule
