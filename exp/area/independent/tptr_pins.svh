    // Read-only scoreboard for the four registered, single-port PTR interfaces.
    integer ind_count [0:255][0:7][0:3];
    integer ind_flush [0:255][0:1];
    integer ind_redo [0:255];
    integer ind_defer [0:255];
    integer ind_u [0:255], ind_l [0:255];
    integer ind_kind [0:3], ind_addr [0:3], ind_width;
    bit ind_pending = 0;
    initial begin
        for (integer w = 0; w < 256; w++) begin
            for (integer k = 0; k < 8; k++)
                for (integer b = 0; b < 4; b++) ind_count[w][k][b] = 0;
            for (integer k = 0; k < 2; k++) ind_flush[w][k] = 0;
            ind_u[w] = 0; ind_l[w] = 0;
            ind_redo[w] = 0; ind_defer[w] = 0;
        end
    end

    function automatic integer ind_history(input integer bank, slot, group);
        ind_history = slot < 2 ? 31*32 + (group/4)*4 + ((bank+1-slot)&3) : group*32 + 31;
    endfunction

    function automatic bit ind_live(input integer bank, addr, slots);
        integer grp;
        begin
            ind_live = 0;
            for (integer s = 0; s < slots; s++)
                for (integer g = 2; g < 32; g++)
                    if ((s ^ (g&3)) == bank && ind_history(bank, s, g) == addr) ind_live = 1;
        end
    endfunction

    // 0 idle, 1 DP write, 2 BT read, 3 history batch write,
    // 4 borrow read, 5 gap read, 6 output read, 7 live same-cycle DP write.
    always @(posedge i_clk) begin
        if (ind_pending) for (integer b = 0; b < 4; b++) begin
            if (pcen_r[b] !== (ind_kind[b] == 0))
                $fatal(1, "IND CEN width=%0d bank=%0d kind=%0d CEN=%b", ind_width, b, ind_kind[b], pcen_r[b]);
            if (ind_kind[b] != 0) begin
                if (pa_r[b] !== ind_addr[b][9:0] ||
                    pwen_r[b] !== (ind_kind[b] inside {2,4,5,6}))
                    $fatal(1, "IND pins width=%0d bank=%0d kind=%0d addr=%0d expected=%0d WEN=%b",
                           ind_width, b, ind_kind[b], pa_r[b], ind_addr[b], pwen_r[b]);
                ind_count[ind_width][ind_kind[b]][b]++;
            end
        end
        ind_pending = !rq_c && !i_rst && wdp >= 156 && wdp <= 188;
        ind_width = int'(wdp);
        if (ind_pending) begin
            integer tailq, q, g, s, reads, writes, group_bt, q_bt;
            bit omit, tail_from_width;
            tailq = 4*((ind_width-1)/24)+3;
            tail_from_width = ind_width <= 187 && (ind_width >= 169 || ind_width <= 163);
            reads = 0; writes = 0;
            if (rdg) ind_redo[ind_width]++;
            if (hist_want && flush) ind_defer[ind_width]++;
            if (flush && int'(bq) == (ind_width-1)/6) ind_flush[ind_width][0]++;
            if (flush && int'(q_i) == (ind_width-1)/6) ind_flush[ind_width][1]++;
            if ((ind_width == 187 || ind_width == 163) && pwr && s3l) begin
                if (!(dirr[37:36] inside {2'd0, 2'd1}))
                    $fatal(1, "IND invalid last lane direction at width %0d", ind_width);
                if (dirr[36]) ind_l[ind_width]++; else ind_u[ind_width]++;
            end
            for (integer b = 0; b < 4; b++) begin
                ind_kind[b] = 0;
                ind_addr[b] = 0;
                q = 4*int'(s3k) + ((b-int'(s3row))&3);
                omit = tail_from_width && q == tailq;
                if (!bt && pwr && !omit) begin
                    ind_kind[b] = hist_borrow ? 7 : 1;
                    ind_addr[b] = (((int'(s3row)-1)&127)/4)*32 + q;
                    if (ind_live(b, ind_addr[b], int'(pend)))
                        $fatal(1, "IND DP overwrites live history width=%0d row=%0d bank=%0d addr=%0d",
                               ind_width, s3row, b, ind_addr[b]);
                    writes++;
                end
                if (bt && issue) begin
                    q_bt = int'(q_i);
                    group_bt = int'(grp_i);
                    if (group_bt == 31 && ((b-1-q_bt)&3) >= 2) group_bt = 30;
                    if (!(tail_from_width && q_bt == tailq)) begin
                        ind_kind[b] = 2;
                        ind_addr[b] = group_bt*32 + q_bt;
                        if (ind_live(b, ind_addr[b], int'(pins)+1))
                            $fatal(1, "IND BT reads history alias width=%0d bank=%0d addr=%0d",
                                   ind_width, b, ind_addr[b]);
                    end
                end
                if (hist_read[b]) begin
                    if (ind_kind[b] != 0 || !(hist_borrow || hist_gap_read || hist_out_read))
                        $fatal(1, "IND history read bank collision width=%0d bank=%0d", ind_width, b);
                    g = int'(hist_rgroup);
                    s = b ^ (g&3);
                    if (g < 2 || s >= int'(pend))
                        $fatal(1, "IND history read out of ownership width=%0d bank=%0d", ind_width, b);
                    ind_kind[b] = hist_borrow ? 4 : hist_gap_read ? 5 : 6;
                    ind_addr[b] = ind_history(b, s, g);
                    reads++;
                end
                if (hist_write) begin
                    if (ind_kind[b] != 0 || !bt)
                        $fatal(1, "IND history write bank collision width=%0d bank=%0d", ind_width, b);
                    g = (int'(hist_wbase)&28) + (b ^ int'(pins));
                    if (g >= 2) begin
                        ind_kind[b] = 3;
                        ind_addr[b] = ind_history(b, int'(pins), g);
                        if (ind_live(b, ind_addr[b], int'(pins)))
                            $fatal(1, "IND history write aliases a live slot width=%0d bank=%0d", ind_width, b);
                    end
                end
            end
            if ((hist_borrow && hist_read != 0 && (reads != 1 || writes != 3)) ||
                (hist_gap_read && (pwr || issue)) ||
                (hist_write && (flush || issue || reads != 0)))
                $fatal(1, "IND dual demand width=%0d reads=%0d writes=%0d", ind_width, reads, writes);
        end
    end

    final for (integer w = 163; w <= 187; w++) if (w == 187 || w <= 168) begin
        $display("IND w=%0d U=%0d L=%0d tail_exits=%0d tail_entries=%0d defer=%0d redo=%0d",
                 w, ind_u[w], ind_l[w], ind_flush[w][0], ind_flush[w][1], ind_defer[w], ind_redo[w]);
        for (integer b = 0; b < 4; b++)
            $display("BANK w=%0d b=%0d DP=%0d BT=%0d HW=%0d borrow=%0d gap=%0d out=%0d coDP=%0d", w, b,
                     ind_count[w][1][b], ind_count[w][2][b], ind_count[w][3][b],
                     ind_count[w][4][b], ind_count[w][5][b], ind_count[w][6][b], ind_count[w][7][b]);
    end
