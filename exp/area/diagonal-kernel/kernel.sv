module kernel #(
    parameter EDGE = 0
)(
    input i_clk,
    input issue, first_chunk, last_chunk, bottom, correct_prev0,
    input [4:0] last_lane,
    input [2:0] chunk,
    input [207:0] current_px,
    input [191:0] above_px,
    input [374:0] m_tap,
    input [7:0] cz,
    input dummy, checkpoint_restore,
    input [14:0] checkpoint,
    input bt_done, lk_request, right_edge_veto, restart_argmin,
    output reg dp_valid,
    output reg [359:0] dp_m,
    output reg [47:0] dp_dir,
    output reg [14:0] raw_right95,
    output reg [14:0] best_m,
    output reg [7:0] best_col,
    output reg [1:0] best_dir
`ifdef FORMAL
    , output [14:0] formal_col0
    , output [1:0] formal_col0_dir
`endif
);
    function [8:0] sgx(input [8:0] d);
        sgx = {d[8], d[7:0] ^ {8{d[8]}}};
    endfunction

    // q0 source boundary. m_tap is the selected FL / ML / bs2 line read;
    // the pixel port already includes the col0 substitution and the right pixel wrap.
    reg [207:0] cwr;
    reg [191:0] ur;
    reg [374:0] tap_q;
    reg [7:0] cz_q;
    reg q0v, first_q, last_q, bottom_q, correct_q, dummy_q;
    reg [4:0] last_lane_q;
    reg [2:0] chunk_q;
    reg restore_q, bt_done_q, lk_q, restart_q;
    reg [14:0] checkpoint_q;
    always @(posedge i_clk) begin
        cwr <= current_px; ur <= above_px; tap_q <= m_tap;
        cz_q <= cz; correct_q <= correct_prev0;
        q0v <= issue; first_q <= first_chunk; last_q <= last_chunk;
        last_lane_q <= last_lane; chunk_q <= chunk; bottom_q <= bottom; dummy_q <= dummy;
        restore_q <= checkpoint_restore; checkpoint_q <= checkpoint;
        bt_done_q <= bt_done; lk_q <= lk_request && !right_edge_veto;
        restart_q <= restart_argmin;
    end

    reg qav, s1v, s2v, s3v, first_a, last_a, bottom_a, bottom1, bottom2, bottom3;
    reg dmA, dmS, aL0, p0x, p0xd;
    reg [4:0] last_lane_a;
    reg [2:0] chunk_a, chunk1, chunk2, chunk3;
    reg [23:0] aRm, pad1, padm;
    reg [14:0] msave, mprev;
    reg [7:0] czm;
    wire [14:0] tap [0:24];
    reg [14:0] mwr [0:24];
    wire [14:0] fixed_tap0 = tap[0] + (correct_q ? {7'd0, cz_q} : 15'd0);
    wire [14:0] prev [0:24];
    assign prev[0] = mwr[0] + {7'd0, czm};
    always @(posedge i_clk) begin
        {s3v, s2v, s1v, qav} <= {s2v, s1v, qav, q0v};
        {bottom3, bottom2, bottom1, bottom_a} <= {bottom2, bottom1, bottom_a, bottom_q};
        {chunk3, chunk2, chunk1, chunk_a} <= {chunk2, chunk1, chunk_a, chunk_q};
        first_a <= first_q; last_a <= last_q; last_lane_a <= last_lane_q;
        aL0 <= !first_a;
        p0x <= qav && first_a && bottom_a;
        p0xd <= p0x;
        czm <= correct_q ? cz_q : 8'd0;
        dmA <= dummy_q; dmS <= dmA;
        if (restore_q) mprev <= checkpoint_q;
        if (qav) msave <= mwr[23];
        else if (dmA) msave <= mprev;
    end

    wire [7:0] lr [0:23], rr [0:23], up [0:23];
    wire [14:0] sL [0:23], sR [0:23];
    reg [14:0] sU [0:23];
    wire [22:0] edge_dir_1;
    wire [14:0] edge_sum [0:22];

    genvar lane;
    for (lane = 0; lane < 25; lane = lane + 1) begin : g_tap
        assign tap[lane] = tap_q[15*lane +: 15];
        if (lane != 0) assign prev[lane] = mwr[lane];
        always @(posedge i_clk) mwr[lane] <= tap[lane];
    end
    if (EDGE) begin : g_oriented
        for (lane = 0; lane < 23; lane = lane + 1) begin : g_edge
            // On equality either orientation is legal because both destinations prefer U.
            wire to_right = ((lane == 0) ? fixed_tap0 : tap[lane]) < tap[lane+1];
            wire [7:0] pixel_u = to_right ? up[lane+1] : up[lane];
            wire [7:0] pixel_lr = to_right ? lr[lane+1] : rr[lane];
            reg dir_a, dir1;
            reg [8:0] qd;
            reg [14:0] sum1;
            wire [14:0] source_m = dir_a ? prev[lane] : prev[lane+1];
            always @(posedge i_clk) begin
                dir_a <= to_right;
                qd <= sgx({1'b0, pixel_u} - {1'b0, pixel_lr});
                dir1 <= dir_a;
                sum1 <= source_m + {7'd0, qd[7:0]} + {14'd0, qd[8]};
            end
            assign edge_dir_1[lane] = dir1;
            assign edge_sum[lane] = sum1;
        end
    end

    reg [5:0] w [0:23];
    reg [9:0] lu [0:23], ll [0:23], lr_low [0:23];
    reg [23:0] ltl, ltr;
    wire [14:0] sel [0:23];
    wire [1:0] dir [0:23];
    reg [14:0] bs2 [0:23];
    reg [1:0] dirr [0:23];
    reg [7:0] cu1 [0:23];
    reg [5:0] w0l, w23r;
    for (lane = 0; lane < 24; lane = lane + 1) begin : g_pe
        assign lr[lane] = cwr[8*lane +: 8];
        assign rr[lane] = cwr[8*(lane+2) +: 8];
        assign up[lane] = ur[8*lane +: 8];
        reg [8:0] qcu;
        wire left_eligible, right_eligible;
        if (lane == 0 || !EDGE) begin : g_left
            reg [8:0] qd;
            reg [14:0] s;
            always @(posedge i_clk) begin
                qd <= sgx({1'b0, up[lane]} - {1'b0, lr[lane]});
                s <= ((lane == 0) ? msave : prev[(lane+23)%24]) + {7'd0, qd[7:0]} + {14'd0, qd[8]};
            end
            assign sL[lane] = s;
            assign left_eligible = (lane != 0) || aL0;
        end else begin : g_shared_left
            assign sL[lane] = edge_sum[lane-1];
            assign left_eligible = edge_dir_1[lane-1];
        end
        if (lane == 23 || !EDGE) begin : g_right
            reg [8:0] qd;
            reg [14:0] s;
            always @(posedge i_clk) begin
                qd <= sgx({1'b0, up[lane]} - {1'b0, rr[lane]});
                s <= prev[lane+1] + {7'd0, qd[7:0]} + {14'd0, qd[8]};
            end
            assign sR[lane] = s;
            assign right_eligible = !aRm[lane];
        end else begin : g_shared_right
            assign sR[lane] = edge_sum[lane];
            assign right_eligible = !aRm[lane] && !edge_dir_1[lane];
        end

        wire [5:0] wl = (lane == 0) ? w0l : w[(lane+23)%24];
        wire [5:0] wr = (lane == 23) ? w23r : w[(lane+1)%24];
        wire [15:0] m = ltr[lane] ? {wr, lr_low[lane]} : ltl[lane] ? {wl, ll[lane]} : {w[lane], lu[lane]};
        assign sel[lane] = {m[15:10] + {5'd0, m[9]}, m[8:0]};
        assign dir[lane] = padm[lane] ? 2'd0 : ltr[lane] ? 2'd2 : ltl[lane] ? 2'd1 : 2'd0;
        always @(posedge i_clk) begin
            qcu <= sgx({1'b0, rr[lane]} - {1'b0, lr[lane]});
            sU[lane] <= prev[lane];
            cu1[lane] <= qcu[7:0] + {7'd0, qcu[8]};
            aRm[lane] <= last_a && last_lane_a == lane;
            pad1[lane] <= last_a && last_lane_a < lane;
            padm[lane] <= pad1[lane];
            ltl[lane] <= left_eligible && sL[lane] < sU[lane];
            ltr[lane] <= right_eligible && sR[lane] < sU[lane] &&
                         (!left_eligible || sR[lane] < sL[lane]);
            w[lane] <= sU[lane][14:9];
            lu[lane] <= {1'b0, sU[lane][8:0]} + {2'd0, cu1[lane]};
            ll[lane] <= ({1'b0, sL[lane][8:0]} + {2'd0, cu1[lane]}) |
                        {(lane != 0) && (sL[lane][9] ^ sU[(lane+23)%24][9]), 9'd0};
            lr_low[lane] <= ({1'b0, sR[lane][8:0]} + {2'd0, cu1[lane]}) |
                            {(lane != 23) && (sR[lane][9] ^ sU[(lane+1)%24][9]), 9'd0};
            bs2[lane] <= sel[lane] | {15{padm[lane] || (lane == 0 && p0xd)}};
            dirr[lane] <= dir[lane];
            if (s3v) dp_m[15*lane +: 15] <= bs2[lane];
            dp_dir[2*lane +: 2] <= dirr[lane];
        end
    end

`ifdef FORMAL
    assign formal_col0 = sel[0];
    assign formal_col0_dir = dir[0];
`endif
    reg [14:0] nR95, c0v, c0s;
    reg [1:0] c0d;
    always @(posedge i_clk) begin
        w0l <= sL[0][14:9]; w23r <= sR[23][14:9];
        if (dmS) nR95 <= sR[23] + {7'd0, cu1[23]};
        raw_right95 <= nR95;
        if (p0xd) begin c0v <= sel[0]; c0d <= dir[0]; end
        c0s <= c0v + {7'd0, cz_q};
        dp_valid <= s3v;
    end

    // r24 bottom argmin reduction and lookahead for the running minimum.
    reg [5:0] f4 [0:5];
    reg [14:0] w4 [0:5], w6 [0:5], f6;
    reg [4:0] w4i [0:5], w6i [0:5];
    reg [1:0] w4d [0:5], w6d [0:5];
    reg [14:0] w4n [0:5], yvn;
    reg [4:0] w4in [0:5], yin;
    reg [1:0] w4dn [0:5], ydn;
    reg [3:0] wsel [0:5], bvp;
    reg [5:0] ysel;
    reg [2:0] bkp [0:3], yck;
    reg [14:0] yv, ycv, bm, sbm;
    reg [4:0] yi;
    reg [1:0] yd, ycd, dm, sbd;
    reg [7:0] ycc, cmn, sbc;
    reg gm, c0l, ynz, ylt_y, ylt_b, ylt_s, bmi_q, bms_q, bmu_q, lk;
    wire upd = gm && (bmi_q ? (bms_q ? ylt_s : ynz) : bmu_q ? ylt_y : ylt_b);
    function integer fidx(input integer i, j);
        fidx = 5*i - (i*(i-1))/2 + j - i - 1;
    endfunction
    integer a, b;
    always @* begin
        for (a = 0; a < 6; a = a + 1) begin
            wsel[a][0] = !f4[a][0] && !f4[a][1] && !f4[a][2];
            wsel[a][1] =  f4[a][0] && !f4[a][3] && !f4[a][4];
            wsel[a][2] =  f4[a][1] &&  f4[a][3] && !f4[a][5];
            wsel[a][3] =  f4[a][2] &&  f4[a][4] &&  f4[a][5];
            w4n[a] = 15'd0; w4in[a] = 5'd0; w4dn[a] = 2'd0;
            for (b = 0; b < 4; b = b + 1)
                if (wsel[a][b]) begin
                    w4n[a] = w4n[a] | dp_m[15*(4*a+b) +: 15];
                    w4in[a] = w4in[a] | (4*a+b);
                    w4dn[a] = w4dn[a] | dp_dir[2*(4*a+b) +: 2];
                end
        end
        for (a = 0; a < 6; a = a + 1) begin
            ysel[a] = 1'b1;
            for (b = 0; b < 6; b = b + 1)
                if (b < a) ysel[a] = ysel[a] && f6[fidx(b, a)];
                else if (b > a) ysel[a] = ysel[a] && !f6[fidx(a, b)];
        end
        yvn = 15'd0; yin = 5'd0; ydn = 2'd0;
        for (a = 0; a < 6; a = a + 1)
            if (ysel[a]) begin
                yvn = yvn | w6[a]; yin = yin | w6i[a]; ydn = ydn | w6d[a];
            end
    end
    integer i, j;
    always @(posedge i_clk) begin
        for (i = 0; i < 6; i = i + 1) begin
            f4[i] <= {bs2[4*i+3] < bs2[4*i+2], bs2[4*i+3] < bs2[4*i+1], bs2[4*i+2] < bs2[4*i+1],
                      bs2[4*i+3] < bs2[4*i],   bs2[4*i+2] < bs2[4*i],   bs2[4*i+1] < bs2[4*i]};
            w4[i] <= w4n[i]; w4i[i] <= w4in[i]; w4d[i] <= w4dn[i];
            w6[i] <= w4[i]; w6i[i] <= w4i[i]; w6d[i] <= w4d[i];
        end
        for (i = 0; i < 6; i = i + 1)
            for (j = i+1; j < 6; j = j + 1) f6[fidx(i,j)] <= w4[j] < w4[i];
        yv <= yvn; yi <= yin; yd <= ydn;
        bvp <= restart_q ? 4'd0 : {bvp[2:0], s3v && bottom3};
        bkp[0] <= chunk3;
        for (i = 1; i < 4; i = i + 1) bkp[i] <= bkp[i-1];
        ycv <= yv; ycd <= yd; yck <= bkp[3];
        ycc <= {bkp[3], 4'd0} + {1'b0, bkp[3], 3'd0} + {3'd0, yi};
        gm <= !restart_q && bvp[3];
        ynz <= yv != 15'h7fff; ylt_y <= yv < ycv; ylt_b <= yv < bm; ylt_s <= yv < sbm;
        bmi_q <= restart_q || bt_done_q;
        bms_q <= !restart_q && bt_done_q && lk_q;
        bmu_q <= upd;
        if (gm && yck == 3'd3 && !lk) begin
            sbm <= upd ? ycv : bm; sbc <= upd ? ycc : cmn; sbd <= upd ? ycd : dm;
        end
        if (restart_q || bt_done_q) begin
            lk <= !restart_q && bt_done_q && lk_q;
            bm <= (!restart_q && bt_done_q && lk_q) ? sbm : 15'h7fff;
            if (!restart_q && bt_done_q && lk_q) begin
                cmn <= sbc; dm <= sbd;
            end
        end else if (upd) begin
            bm <= ycv; cmn <= ycc; dm <= ycd;
        end
        c0l <= upd ? c0s <= ycv : c0s <= bm;
        best_m <= c0l ? c0s : bm;
        best_col <= c0l ? 8'd0 : cmn;
        best_dir <= c0l ? c0d : dm;
    end
endmodule
