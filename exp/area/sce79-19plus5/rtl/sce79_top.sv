// Integration of the C19 fast path and the bounded 24-bank recovery path.
module sce79_top #(
    parameter bit ENABLE_RAW = 1
) (
    input  logic        i_clk, i_rst,
    input  logic [7:0]  i_seam_num,
    input  logic [31:0] i_in_data,
    input  logic        i_in_valid,
    output logic        o_in_ready,
    output logic        o_out_valid,
    output logic [31:0] o_out_data,
    output logic        o_fault,
    output logic        o_raw_mode,
    output logic        o_cut_valid,
    output logic [5:0]  o_cut_epoch,
    output logic [6:0]  o_cut_y,
    output logic [7:0]  o_cut_x
);
    typedef enum logic [3:0] {
        BOOT, INGRESS, TRACE_START, TRACE_RUN, SCAN_START, SCAN_RUN,
        EGRESS_START, EGRESS_RUN, MIGRATE_START, MIGRATE_RUN, RAW_START,
        RAW_RUN, FINISHED, FAILED
    } phase_t;
    phase_t phase;
    logic [5:0] epoch, target;
    logic [255:0] top_deleted, deleted;

    wire [23:0] req_ready, rsp_valid;
    logic [23:0] req_valid, req_write;
    logic [239:0] req_addr, req_tag;
    logic [191:0] req_data;
    wire [239:0] rsp_tag;
    wire [191:0] rsp_data;
    sce79_native_banks #(.TAG_W(10)) native (
        .i_clk(i_clk), .i_rst(i_rst), .i_hold(24'b0), .i_req_valid(req_valid),
        .o_req_ready(req_ready), .i_req_write(req_write), .i_req_addr(req_addr),
        .i_req_data(req_data), .i_req_tag(req_tag), .o_rsp_valid(rsp_valid),
        .o_rsp_data(rsp_data), .o_rsp_tag(rsp_tag)
    );

    logic enc_grant, enc_valid;
    wire enc_ready, enc_done, enc_overflow;
    wire [14:0] packed_size;
    wire [7:0] packed_rows, recovery_column, recovery_byte;
    wire [127:0] coded_rows;
    wire [18:0] enc_mask;
    wire [189:0] enc_addr;
    wire [151:0] enc_bytes;
    sce79_encode_ingress encoder (
        .i_clk(i_clk), .i_rst(i_rst), .i_data(i_in_data), .i_valid(enc_valid), .o_ready(enc_ready),
        .i_write_grant(enc_grant), .o_write_mask(enc_mask), .o_write_word(enc_addr),
        .o_write_byte(enc_bytes), .o_done(enc_done), .o_overflow(enc_overflow),
        .o_prefix(packed_size), .o_row(packed_rows), .o_rejected_bytes(), .o_coded_rows(coded_rows),
        .i_recover_column(recovery_column), .o_recover_byte(recovery_byte)
    );

    logic [191:0] ingress_pixels, ingress_vector;
    logic [2:0] ingress_beat, ingress_k;
    wire ingress_group = ingress_k == 7 ? ingress_beat == 4 : ingress_beat == 5;
    wire accepted_input = phase == INGRESS && o_in_ready && i_in_valid;
    always_comb begin
        ingress_vector = ingress_pixels;
        for (integer j = 0; j < 4; j++)
            ingress_vector[32*ingress_beat+8*j+:8] = i_in_data[31-8*j-:8];
    end

    wire reading = phase == SCAN_RUN || phase == EGRESS_RUN;
    wire read_start = phase == SCAN_START || phase == EGRESS_START;
    wire [18:0] scan_mask, scan_rsp;
    wire [9:0] scan_addr;
    wire [191:0] scan_pixels;
    wire scan_valid, scan_done;
    wire [6:0] scan_y;
    wire [2:0] scan_k;
    logic scan_ready, scan_grant;
    for (genvar b = 0; b < 19; b++)
        assign scan_rsp[b] = rsp_valid[b] && rsp_tag[10*b+:10] < 960;
    sce79_read_frame reader (
        .i_clk(i_clk), .i_rst(i_rst), .i_start(read_start), .i_prefix(packed_size),
        .i_coded_rows(coded_rows), .i_fetch_grant(scan_grant), .o_read_mask(scan_mask),
        .o_read_word(scan_addr), .i_q_valid(scan_rsp), .i_q_data(rsp_data[151:0]),
        .i_group_ready(scan_ready), .o_group_valid(scan_valid), .o_done(scan_done),
        .o_y(scan_y), .o_k(scan_k), .o_pixels(scan_pixels), .o_reserved()
    );

    wire history_q = rsp_valid[0] && rsp_tag[9:0] >= 960;
    wire [5:0] history_q_pair = 6'(rsp_tag[9:0] - 960);
    wire [127:0] history_q_data = rsp_data[127:0];
    logic [6:0] history_next, history_wanted;
    logic [127:0] history_cache [0:1];
    logic [5:0] history_index [0:1];
    logic [1:0] history_valid;
    logic scan_history_request, scan_history_ready;
    logic [63:0] scan_history_row;
    logic [255:0] scan_deleted;
    logic [23:0] scan_keep;
    always_comb begin
        logic [5:0] pair_id;
        logic [127:0] selected;
        pair_id = scan_y[6:1];
        selected = '0;
        history_wanted = 7'(pair_id) + 7'(scan_y[0] && scan_k >= 4);
        scan_history_request = reading && history_next < 64 && history_wanted >= history_next;
        scan_history_ready = history_valid[pair_id[0]] && history_index[pair_id[0]] == pair_id;
        if (scan_history_ready) selected = history_cache[pair_id[0]];
        if (history_q && history_q_pair == pair_id) begin
            selected = history_q_data;
            scan_history_ready = 1;
        end
        scan_history_row = scan_y[0] ? selected[127:64] : selected[63:0];
        scan_deleted = deleted;
        if (scan_k == 0 && scan_y != 0) begin
            for (integer j = 0; j < 32; j++)
                if (j < epoch)
                    scan_deleted[8*j+:8] = deleted[8*j+:8] + 8'(scan_history_row[2*j+:2]) - 1'b1;
        end
        scan_keep = scan_k == 7 ? 24'h0fffff : 24'hffffff;
        for (integer j = 0; j < 32; j++) begin
            integer lane;
            lane = int'(scan_deleted[8*j+:8]) - 24*int'(scan_k);
            if (j < epoch && lane >= 0 && lane < 24) scan_keep[lane] = 0;
        end
    end

    wire dp_start = phase == BOOT || phase == SCAN_START;
    wire dp_valid = phase == INGRESS ? i_in_valid && enc_ready && ingress_group :
                                       phase == SCAN_RUN && scan_valid && scan_history_ready;
    wire [7:0] dp_width = 8'd188 - 8'(epoch);
    wire [23:0] dp_keep = phase == INGRESS ? (ingress_k == 7 ? 24'h0fffff : 24'hffffff)
                                          : scan_keep;
    wire dp_ready, dp_done, parent_wr_valid, parent_wr_ready;
    logic dp_finished;
    wire [7:0] dp_bottom;
    wire [6:0] parent_wr_y;
    wire [2:0] parent_wr_k;
    wire [47:0] wr_parents;
    sce79_forward_dp forward (
        .i_clk(i_clk), .i_rst(i_rst), .i_start(dp_start), .i_width(dp_width),
        .i_raw_valid(dp_valid), .i_raw_pixels(phase == INGRESS ? ingress_vector : scan_pixels),
        .i_keep(dp_keep), .o_raw_ready(dp_ready),
        .i_parent_ready(parent_wr_ready), .o_parent_valid(parent_wr_valid),
        .o_parent_y(parent_wr_y), .o_parent_k(parent_wr_k), .o_parents(wr_parents),
        .o_done(dp_done), .o_bottom(dp_bottom)
    );

    wire trace_mode = phase == TRACE_START || phase == TRACE_RUN;
    wire trace_done, trace_fault;
    wire [255:0] trace_top;
    wire parent_rd_valid, parent_rd_ready, parent_q_valid;
    wire [5:0] parent_rd_pair, parent_q_pair;
    wire [3:0] parent_rd_half, parent_q_half;
    wire [23:0] parent_q_even, parent_q_odd;
    wire [4:0] parent_mask, parent_write;
    wire [49:0] parent_addr, parent_tag;
    wire [39:0] parent_data;
    wire parent_writing = phase == INGRESS || phase == SCAN_RUN;
    sce79_parent_halves parents (
        .i_clk(i_clk), .i_rst(i_rst), .i_wr_valid(parent_writing && parent_wr_valid),
        .o_wr_ready(parent_wr_ready), .i_wr_row(parent_wr_y), .i_wr_chunk(parent_wr_k),
        .i_wr_parents(wr_parents), .i_read_mode(trace_mode),
        .i_rd_valid(trace_mode && parent_rd_valid), .o_rd_ready(parent_rd_ready),
        .i_rd_pair(parent_rd_pair), .i_rd_half(parent_rd_half),
        .o_rd_valid(parent_q_valid), .o_rd_pair(parent_q_pair), .o_rd_half(parent_q_half),
        .o_even_parents(parent_q_even), .o_odd_parents(parent_q_odd),
        .i_bank_ready(req_ready[23:19]), .o_bank_valid(parent_mask), .o_bank_write(parent_write),
        .o_bank_addr(parent_addr), .o_bank_data(parent_data), .o_bank_tag(parent_tag),
        .i_bank_rsp_valid(trace_mode ? rsp_valid[23:19] : 5'b0),
        .i_bank_rsp_data(rsp_data[191:152]), .i_bank_rsp_tag(rsp_tag[239:190])
    );

    wire bt_h_valid, bt_h_write;
    wire [5:0] bt_h_pair;
    wire [127:0] bt_h_data;
    sce79_traceback traceback (
        .i_clk(i_clk), .i_rst(i_rst), .i_start(phase == TRACE_START),
        .i_epoch(epoch), .i_width(dp_width), .i_bottom_x(dp_bottom), .i_bottom_old(deleted),
        .o_busy(), .o_done(trace_done), .o_fault(trace_fault), .o_top(trace_top),
        .o_cut_valid(o_cut_valid), .o_cut_row(o_cut_y), .o_cut_x(o_cut_x),
        .o_parent_valid(parent_rd_valid), .i_parent_ready(parent_rd_ready),
        .o_parent_pair(parent_rd_pair), .o_parent_half(parent_rd_half),
        .i_parent_q_valid(parent_q_valid), .i_parent_q_pair(parent_q_pair),
        .i_parent_q_half(parent_q_half), .i_parent_q_even(parent_q_even), .i_parent_q_odd(parent_q_odd),
        .o_history_valid(bt_h_valid), .i_history_ready(&req_ready[15:0]),
        .o_history_write(bt_h_write), .o_history_pair(bt_h_pair), .o_history_data(bt_h_data),
        .i_history_q_valid(trace_mode && history_q), .i_history_q_pair(history_q_pair),
        .i_history_q_data(history_q_data)
    );
    assign o_cut_epoch = epoch;

    wire migrate_ready, migrated, raw_done, raw_valid;
    wire [31:0] raw_data;
    wire [23:0] mig_mask, mig_write, raw_mask, raw_write;
    wire [239:0] mig_addr, mig_tag, raw_addr, raw_tag;
    wire [191:0] mig_data, raw_wdata;
    if (ENABLE_RAW) begin : use_fallback
        sce79_recover_raw migrate (
            .i_clk(i_clk), .i_rst(i_rst), .i_start(phase == MIGRATE_START), .i_prefix(packed_size),
            .i_rejected_row(packed_rows[6:0]), .i_coded_rows(coded_rows),
            .o_recover_column(recovery_column), .i_recover_byte(recovery_byte),
            .i_valid(i_in_valid && phase == MIGRATE_RUN), .i_data(i_in_data), .o_ready(migrate_ready),
            .o_busy(), .o_done(migrated), .i_bank_ready(req_ready), .o_bank_valid(mig_mask),
            .o_bank_write(mig_write), .o_bank_addr(mig_addr), .o_bank_data(mig_data),
            .o_bank_tag(mig_tag), .i_bank_rsp_valid(phase == MIGRATE_RUN ? rsp_valid : 24'b0), .i_bank_rsp_data(rsp_data),
            .i_bank_rsp_tag(rsp_tag)
        );
        sce79_raw_carve raw (
            .i_clk(i_clk), .i_rst(i_rst), .i_start(phase == RAW_START), .i_seam_num(8'(target)),
            .i_bank_ready(req_ready), .i_bank_rsp_valid(phase == RAW_RUN ? rsp_valid : 24'b0),
            .i_bank_rsp_data(rsp_data),
            .i_bank_rsp_tag(rsp_tag), .o_bank_valid(raw_mask), .o_bank_write(raw_write),
            .o_bank_addr(raw_addr), .o_bank_data(raw_wdata), .o_bank_tag(raw_tag),
            .o_out_valid(raw_valid), .o_out_data(raw_data), .o_done(raw_done)
        );
    end else begin : no_fallback
        assign {recovery_column, migrate_ready, migrated, raw_done, raw_valid, raw_data} = '0;
        assign {mig_mask, mig_write, mig_addr, mig_data, mig_tag} = '0;
        assign {raw_mask, raw_write, raw_addr, raw_wdata, raw_tag} = '0;
    end

    logic [7:0] out_fifo [0:191];
    logic [7:0] out_used, out_head, out_tail;
    logic [5:0] egress_warm;
    logic fast_valid;
    logic [31:0] fast_data;
    integer take_n, out_total, pushed_n;
    always_comb begin
        fast_valid = phase == EGRESS_RUN && (egress_warm == 32 || scan_done) && out_used >= 4;
        fast_data = '0;
        for (integer j = 0; j < 4; j++)
            fast_data[31-8*j-:8] = out_fifo[(int'(out_head)+j) % 192];
        take_n = fast_valid ? 4 : 0;
        pushed_n = 0;
        for (integer j = 0; j < 24; j++)
            if (scan_keep[j]) pushed_n++;
        out_total = int'(out_used) - take_n + ((scan_valid && scan_ready) ? pushed_n : 0);
    end

    always_comb begin
        enc_grant = phase == INGRESS && !(|(enc_mask & ~req_ready[18:0]));
        enc_valid = phase == INGRESS && i_in_valid && (!ingress_group || dp_ready);
        o_in_ready = !i_rst &&
            ((phase == INGRESS && enc_ready && (!ingress_group || dp_ready)) ||
             (phase == MIGRATE_RUN && migrate_ready));
        scan_grant = reading && !scan_history_request && !(|(scan_mask & ~req_ready[18:0]));
        scan_ready = scan_history_ready &&
            ((phase == SCAN_RUN && dp_ready) || (phase == EGRESS_RUN && out_used <= 168));
        o_out_valid = !i_rst && (fast_valid || (phase == RAW_RUN && raw_valid));
        o_out_data = phase == RAW_RUN ? raw_data : fast_data;
        o_raw_mode = phase == MIGRATE_START || phase == MIGRATE_RUN ||
                     phase == RAW_START || phase == RAW_RUN;
        o_fault = phase == FAILED || (trace_mode && trace_fault);

        req_valid = '0;
        req_write = '0;
        req_addr = '0;
        req_tag = '0;
        req_data = '0;
        case (phase)
            INGRESS, SCAN_RUN, EGRESS_RUN, TRACE_START, TRACE_RUN: begin
                req_valid[23:19] = parent_mask;
                req_write[23:19] = parent_write;
                req_addr[239:190] = parent_addr;
                req_tag[239:190] = parent_tag;
                req_data[191:152] = parent_data;
                if (phase == INGRESS && enc_grant) begin
                    req_valid[18:0] = enc_mask;
                    req_write[18:0] = enc_mask;
                    req_addr[189:0] = enc_addr;
                    req_data[151:0] = enc_bytes;
                end
                if (reading && scan_grant) begin
                    req_valid[18:0] = scan_mask;
                    req_addr[189:0] = {19{scan_addr}};
                    req_tag[189:0] = {19{scan_addr}};
                end
                if (scan_history_request || (trace_mode && bt_h_valid)) begin
                    req_valid[15:0] = &req_ready[15:0] ? 16'hffff : 16'h0000;
                    req_write[15:0] = {16{trace_mode && bt_h_write}};
                    req_addr[159:0] = {16{10'd960 + 10'(trace_mode ? bt_h_pair : history_next)}};
                    req_tag[159:0] = req_addr[159:0];
                    req_data[127:0] = bt_h_data;
                end
            end
            MIGRATE_START, MIGRATE_RUN: begin
                req_valid = mig_mask;
                req_write = mig_write;
                req_addr = mig_addr;
                req_tag = mig_tag;
                req_data = mig_data;
            end
            RAW_START, RAW_RUN: begin
                req_valid = raw_mask;
                req_write = raw_write;
                req_addr = raw_addr;
                req_tag = raw_tag;
                req_data = raw_wdata;
            end
            default: ;
        endcase
    end

    always_ff @(posedge i_clk) begin
        if (i_rst) begin
            phase <= BOOT;
            dp_finished <= 0;
            epoch <= 0;
            target <= 0;
            top_deleted <= 0;
            deleted <= 0;
            ingress_beat <= 0;
            ingress_k <= 0;
            ingress_pixels <= 0;
            history_next <= 0;
            history_valid <= 0;
            out_head <= 0;
            out_tail <= 0;
            out_used <= 0;
            egress_warm <= 0;
        end else begin
            if (dp_start) dp_finished <= 0;
            else if (dp_done) dp_finished <= 1;
            if (accepted_input) begin
                ingress_pixels <= ingress_vector;
                ingress_beat <= ingress_group ? 0 : ingress_beat + 1'b1;
                if (ingress_group) ingress_k <= ingress_k + 1'b1;
            end
            if (read_start) begin
                history_next <= 0;
                history_valid <= 0;
                deleted <= top_deleted;
            end
            if (reading) begin
                if (scan_history_request && (&req_ready[15:0])) history_next <= history_next + 1'b1;
                if (history_q) begin
                    history_valid[history_q_pair[0]] <= 1;
                    history_cache[history_q_pair[0]] <= history_q_data;
                    history_index[history_q_pair[0]] <= history_q_pair;
                end
                if (scan_valid && scan_ready && scan_k == 0) deleted <= scan_deleted;
            end
            if (phase == EGRESS_START) begin
                out_head <= 0;
                out_tail <= 0;
                out_used <= 0;
                egress_warm <= 0;
            end
            if (phase == EGRESS_RUN) begin
                if (egress_warm < 32) egress_warm <= egress_warm + 1'b1;
                if (fast_valid) out_head <= 8'((int'(out_head)+4) % 192);
                out_used <= 8'(out_total);
                if (scan_ready && scan_valid) begin
                    integer dest;
                    dest = int'(out_tail);
                    for (integer j = 0; j < 24; j++) begin
                        if (scan_keep[j]) begin
                            out_fifo[dest] <= scan_pixels[8*j+:8];
                            dest = dest == 191 ? 0 : dest + 1;
                        end
                    end
                    out_tail <= 8'(dest);
                end
            end

            case (phase)
                BOOT: begin
                    target <= i_seam_num[5:0];
                    phase <= INGRESS;
                end
                INGRESS: begin
                    if (enc_overflow) phase <= ENABLE_RAW ? MIGRATE_START : FAILED;
                    else if (enc_done && (dp_done || dp_finished) && !parent_wr_valid) phase <= TRACE_START;
                end
                TRACE_START: phase <= TRACE_RUN;
                TRACE_RUN: begin
                    if (trace_fault) phase <= FAILED;
                    else if (trace_done) begin
                        epoch <= epoch + 1'b1;
                        top_deleted <= trace_top;
                        phase <= epoch + 1'b1 == target ? EGRESS_START : SCAN_START;
                    end
                end
                SCAN_START: phase <= SCAN_RUN;
                SCAN_RUN: if (scan_done && (dp_done || dp_finished) && !parent_wr_valid) phase <= TRACE_START;
                EGRESS_START: phase <= EGRESS_RUN;
                EGRESS_RUN: if (scan_done && out_total == 0) phase <= FINISHED;
                MIGRATE_START: phase <= MIGRATE_RUN;
                MIGRATE_RUN: if (migrated) phase <= RAW_START;
                RAW_START: phase <= RAW_RUN;
                RAW_RUN: if (raw_done) phase <= FINISHED;
                default: ;
            endcase
        end
    end

`ifndef SYNTHESIS
    always @(posedge i_clk) begin
        if (!i_rst && trace_mode && trace_fault)
            $fatal(1, "traceback timing/address fault epoch=%0d row=%0d", epoch, o_cut_y);
        if (!i_rst && reading && history_q && rsp_valid[15:0] !== 16'hffff)
            $fatal(1, "partial history Q pair=%0d", history_q_pair);
        if (!i_rst && phase == EGRESS_RUN && (out_total < 0 || out_total > 192))
            $fatal(1, "egress capacity at row=%0d k=%0d total=%0d", scan_y, scan_k, out_total);
    end
`endif
endmodule
