    // Simulation-only checks, injected into an isolated copy of the DUT.
    reg [4:0] check_trace_group;
    reg check_push;
    reg check_arg_load, check_arg_cache, check_arg_redo;
    reg [14:0] check_arg_bm;
    reg [17:0] check_arg_tag;
    integer check_redo = 0, check_skip = 0, check_flush = 0, check_done = 0;
    integer check_phase [0:9];
    initial for (integer phase = 0; phase < 10; phase++) check_phase[phase] = 0;

    always @(posedge i_clk) begin
        check_arg_load <= !rq_c && bt_done;
        check_arg_redo <= !rq_c && rdg;
        if (!rq_c && bt_done) begin
            check_arg_cache <= lkL;
            check_arg_bm <= lkL ? sbm : 15'h7fff;
            check_arg_tag <= {sbi, sbk, sbc, sbd};
        end
        if (!rq_c) begin
            if (check_arg_load && (lk !== check_arg_cache || bms_q !== check_arg_cache ||
                bm !== check_arg_bm || (check_arg_cache && {im, km, cmn, dm} !== check_arg_tag)))
                $fatal(1, "ARG initialization p=%0d lk=%b bms=%b bm=%0d want=%0d", p, lk, bms_q, bm, check_arg_bm);
            if (check_arg_redo && (lk !== 1'b0 || bms_q !== 1'b0 || bm !== 15'h7fff))
                $fatal(1, "ARG redo initialization p=%0d", p);
            if (gm && upd !== (ycv < bm))
                $fatal(1, "ARG update p=%0d k=%0d bm=%0d ycv=%0d", p, yck, bm, ycv);
            if ($test$plusargs("TPTR_SEED7")) begin
                if (p == 17 && bt_done)
                    $display("SEED7 VETO lk_n=%b bclN=%b lkN=%b", lk_n, bclN, lkN);
                if (p == 18 && check_arg_load)
                    $display("SEED7 LOAD lk=%b bms=%b bm=%0d", lk, bms_q, bm);
                if (p == 18 && st == S_DRN && dn == DN && !`RDO)
                    $display("SEED7 ARG p=%0d col=%0d cost=%0d", p, c127, bm);
            end
        end
        check_push <= dec && !xin;
        if (dec && !xin) check_trace_group <= tg3;
        if (check_push)
            $display("TRACE %0d %0d %02h %0d", p - (check_trace_group == 0), check_trace_group,
                     {tdd[3], tdd[2], tdd[1], tdd[0]}, check_trace_group == 0 ? bcol : 0);
        if (!rq_c && !i_rst && st != S_END) check_phase[st]++;
        if (rdg) check_redo++;
        if (lkL) check_skip++;
        if (flush) check_flush++;
        if (bt_done) check_done++;
    end

    final begin
        $display("PHASE %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d",
                 check_phase[0], check_phase[1], check_phase[2], check_phase[3], check_phase[4],
                 check_phase[5], check_phase[6], check_phase[7], check_phase[8], check_phase[9]);
        $display("COVER redo=%0d skip=%0d flush=%0d seams=%0d", check_redo, check_skip, check_flush, check_done);
    end

`ifdef TPTR_CANDIDATE
    reg [7:0] check_saved [0:3][0:31];
    reg [31:0] check_seen [0:3];
    reg [1:0] check_dir [0:128*192-1];
    reg [4:0] check_q;
    reg check_bt;
    integer check_next = 31;
    integer check_reads = 0, check_borrow = 0, check_gaps = 0, check_out = 0;
    integer check_epoch = 0;
    integer check_cache_epoch [0:3][0:3], check_tsd_epoch [0:3];
    reg [4:0] check_cache_group [0:3][0:3], check_tsd_group [0:3];
    integer check_rebuild = 0;
    integer check_writes = 0, check_deferred = 0, check_steps = 0, check_pointers = 0;

    always @(posedge i_clk) begin
        check_bt <= bt;
        check_q <= qs1;
        if (pa) check_epoch++;
        for (integer slot = 0; slot < 4; slot++) begin
            check_tsd_epoch[slot] <= check_cache_epoch[hist_step_bank_bits][hist_step_bank_bits ^ slot];
            check_tsd_group[slot] <= check_cache_group[hist_step_bank_bits][hist_step_bank_bits ^ slot];
        end
        if (rq_c) begin
            for (integer slot = 0; slot < 4; slot++) check_seen[slot] = 0;
        end else begin
            if (bt && !check_bt) begin
                check_seen[pins] = 0;
                check_next = 31;
            end
            if (tup) begin
                if (hist_group != check_next)
                    $fatal(1, "TPTR group order p=%0d got=%0d want=%0d", p, hist_group, check_next);
                check_next--;
                check_saved[pins][hist_group] = hist_byte;
                check_seen[pins][hist_group] = 1;
            end
            if (hist_write) check_writes++;
            if (hist_want && flush) check_deferred++;
            if ((hist_write && (issue || hist_read != 0)) ||
                (hist_borrow && (!pwr || !s3l || !hist_tail)) ||
                (hist_gap_read && pwr) ||
                (hist_dp_row && !hist_tail && s3rm[1:0] == 0 && hist_gap_pending))
                $fatal(1, "TPTR port schedule p=%0d width=%0d row=%0d", p, wdp, s3row);
            for (integer bank = 0; bank < 4; bank++)
                if (hist_r0[bank] && (pcen_r[bank] !== 1'b0 || pwen_r[bank] !== 1'b1 ||
                    pa_r[bank] !== hist_addr(hist_rg0, hist_rg0[1:0] ^ bank[1:0], bank[1:0])))
                    $fatal(1, "TPTR read pin p=%0d bank=%0d group=%0d", p, bank, hist_rg0);
            if (hist_borrow && hist_read != 0) check_borrow++;
            if (hist_gap_read && hist_read != 0) check_gaps++;
            if (hist_out_read && hist_read != 0) check_out++;
            for (integer bank = 0; bank < 4; bank++) begin
                if (hist_r1[bank]) begin
                    integer slot;
                    slot = bank ^ int'(hist_rg1[1:0]);
                    check_cache_epoch[hist_rg1[1:0]][bank] <= check_epoch;
                    check_cache_group[hist_rg1[1:0]][bank] <= hist_rg1;
                    check_reads++;
                    if (!check_seen[slot][hist_rg1] || pq[8*bank +: 8] !== check_saved[slot][hist_rg1])
                        $fatal(1, "TPTR byte p=%0d width=%0d bank=%0d slot=%0d g=%0d got=%h want=%h", p,
                               wdp, bank, slot, hist_rg1, pq[8*bank +: 8], check_saved[slot][hist_rg1]);
                end
            end
            if (!rq_t && !pa && (prep_d || rot)) begin
                integer row;
                row = prep_d ? 0 : ((int'(ar) + 1) & 127);
                if (!prep_d && hist_step_row != row)
                    $fatal(1, "TPTR row index p=%0d ar=%0d row=%0d", p, ar, hist_step_row);
                for (integer slot = 0; slot < pend; slot++) begin
                    check_steps++;
                    if (row >= 8 && (check_tsd_epoch[slot] !== check_epoch || check_tsd_group[slot] !== 5'(row/4)))
                        $fatal(1, "TPTR late/stale prefetch p=%0d width=%0d row=%0d slot=%0d", p, wdp, row, slot);
                    if (!check_seen[slot][row/4] || tsd[slot] !== check_saved[slot][row/4][2*(row%4) +: 2])
                        $fatal(1, "TPTR step p=%0d width=%0d row=%0d slot=%0d got=%0d want=%0d", p,
                               wdp, row, slot, tsd[slot], check_saved[slot][row/4][2*(row%4) +: 2]);
                end
            end
            if (pwr) for (integer lane = 0; lane < 24; lane++)
                check_dir[192*s3row + 24*s3k + lane] = dirr[2*lane +: 2];
            if (bt && tv2) for (integer j = 0; j < 4; j++) if (enj[j])
                for (integer lane = 0; lane < 6; lane++) if (6*check_q + lane < wdp) begin
                    check_pointers++;
                    if (hist_rebuild) check_rebuild++;
                    if ({rRj[j][lane], rLj[j][lane]} !== check_dir[(4*tg2 + 1 + j)*192 + 6*check_q + lane])
                        $fatal(1, "TPTR pointer p=%0d width=%0d g=%0d j=%0d q=%0d lane=%0d", p,
                               wdp, tg2, j, check_q, lane);
                end
        end
    end

    final $display("PTR reads=%0d borrow=%0d gaps=%0d out=%0d writes=%0d defer=%0d steps=%0d pointers=%0d rebuilt=%0d",
                   check_reads, check_borrow, check_gaps, check_out, check_writes, check_deferred,
                   check_steps, check_pointers, check_rebuild);
`endif
