    // Simulation-only monitor injected into a private copy of the RTL.
    reg seam_push;
    reg [4:0] seam_group;
    reg seam_transition;
    reg seam_cache;
    reg seam_redo;
    reg [14:0] seam_expected_bm;
    reg [17:0] seam_expected_tag;
    integer seam_loads = 0, seam_vetoes = 0, seam_updates = 0, seam_redos = 0;

    always @(posedge i_clk) begin
        seam_push <= dec && !xin;
        if (dec && !xin) seam_group <= tg3;
        if (seam_push)
            $display("TRACE %0d %0d %02h %0d", p - (seam_group == 0), seam_group,
                     {tdd[3], tdd[2], tdd[1], tdd[0]}, seam_group == 0 ? bcol : 0);

        seam_transition <= !rq_c && bt_done;
        seam_redo <= !rq_c && rdg;
        if (!rq_c && bt_done) begin
            seam_cache <= lkL;
            seam_expected_bm <= lkL ? sbm : 15'h7fff;
            seam_expected_tag <= {sbi, sbk, sbc, sbd};
            if (lkL) seam_loads++;
            if (lk_n && bclN) seam_vetoes++;
        end
        if (!rq_c && rdg) seam_redos++;
        if (!rq_c && gm) seam_updates++;
        if ($test$plusargs("CHECK_ARG") && !rq_c) begin
            if (seam_transition && (lk !== seam_cache || bms_q !== seam_cache ||
                bm !== seam_expected_bm || (seam_cache && {im, km, cmn, dm} !== seam_expected_tag)))
                $fatal(1, "argmin prefix initialization p=%0d lk=%b bms=%b bm=%0d want=%0d", p, lk, bms_q, bm, seam_expected_bm);
            if (seam_redo && (lk !== 1'b0 || bms_q !== 1'b0 || bm !== 15'h7fff))
                $fatal(1, "argmin redo initialization p=%0d lk=%b bms=%b bm=%0d", p, lk, bms_q, bm);
            if (gm && upd !== (ycv < bm))
                $fatal(1, "argmin update p=%0d chunk=%0d bm=%0d ycv=%0d upd=%b", p, yck, bm, ycv, upd);
        end
        if ($test$plusargs("TRACE_EDGE") && !rq_c) begin
            if (bt_done && c127 == lastj && !bclN)
                $display("EDGE p=%0d col=%0d skip=%b", p, c127, lkL);
            if (rdg) $display("REDO p=%0d width=%0d", p, wdp);
        end
        if ($test$plusargs("TRACE_ARG") && !rq_c) begin
            if (p == 17 && bt_done)
                $display("INIT %0t p=%0d width=%0d pp_w=%0d next_width=%0d wrp_next=%b lk_n=%b bcl=%b bclN=%b lkN=%b sbm=%0d sbc=%0d",
                         $time, p, wdp, pp_w, pp_wn, pp_wrn, lk_n, bcl, bclN, lkN, sbm, sbc);
            if (p == 18 && seam_transition)
                $display("LOAD %0t p=%0d lk=%b bm=%0d cmn=%0d bms=%b", $time, p, lk, bm, cmn, bms_q);
            if (p == 18 && s1v && !lk)
                for (integer lane = 0; lane < 24; lane++)
                    if (24 * s1k + lane < wdp)
                        $display("SUM %0d %0d %0d %0d %0d %0d", s1row, 24 * s1k + lane,
                                 sU_r[lane], sL_r[lane], sR_r[lane], cuA[lane]);
            if (p == 18 && s3v && !lk)
                for (integer lane = 0; lane < 24; lane++)
                    if (24 * s3k + lane < wdp)
                        $display("DP %0d %0d %0d %0d", s3row, 24 * s3k + lane,
                                 lane == 0 && s3k == 0 && s3row == 127 ? c0v : bs2[lane],
                                 dirr[2*lane +: 2]);
            if ((p == 17 || p == 18) && gm)
                $display("ARG %0t p=%0d k=%0d cand=%0d/%0d/%0d bm=%0d/%0d upd=%b c0s=%0d",
                         $time, p, yck, ycv, ycc, ycd, bm, cmn, upd, c0s);
            if (p == 18 && st == S_DRN && dn == DN && !`RDO)
                $display("END_ARG %0t c127=%0d d127=%0d bm=%0d c0s=%0d", $time, c127, d127, bm, c0s);
        end
    end
    final $display("ARG_CHECK loads=%0d vetoes=%0d updates=%0d redos=%0d", seam_loads, seam_vetoes, seam_updates, seam_redos);
