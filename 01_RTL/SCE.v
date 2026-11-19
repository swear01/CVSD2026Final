// Seam Carving Engine, architecture v1 (see final/NOTES.md).
// Image: 24 banks of 1024x8, column j -> bank j%24, address row*8 + j/24.
// Back pointers: 6 banks of 1024x8, 2 bits per cell (0 = up, 1 = left, 2 = right), same address map.
// One DP pass per seam, one "slot" per row i:
//   - read row i, dropping the previous seam's pixel on the fly into nb
//   - write the compacted row i-1 (prv) back from the seam chunk onwards
//   - compute DP row i-1 (nb, before it is overwritten) against row i-2 (prv), 24 cells per cycle in two stages
// nb and prv are the only row buffers: chunk k of nb is consumed at cycle k of the slot and overwritten by the next
// row from cycle k+2, prv chunk k takes the old nb chunk k at the end of cycle k. Row end pixels are staged in hd/pl.
// Then argmin over the bottom row and a 1-row-per-cycle backtrace into the seam shift register.
module SCE (                // DO NOT modify interface
    input         i_clk,
    input         i_rst,
    input  [ 7:0] i_seam_num,
    input  [31:0] i_in_data,
    input         i_in_valid,
    output        o_in_ready,
    output [31:0] o_out_data,
    output        o_out_valid
);

    localparam NL = 3;          // seams that may be pending (not yet written back) per row
    localparam S_IN = 3'd0, S_PREP = 3'd1, S_DP = 3'd2, S_ARG = 3'd3, S_BT = 3'd4, S_OUT = 3'd5, S_END = 3'd6, S_TAIL = 3'd7, S_DRN = 4'd8, S_PRE = 4'd9;

    function [3:0] nck;     // ceil(x / 24) for x in 121..188
        input [7:0] x;
        nck = (x > 8'd168) ? 4'd8 : (x > 8'd144) ? 4'd7 : (x > 8'd120) ? 4'd6 : 4'd5;
    endfunction

    function [3:0] div24;   // x / 24 for x <= 191
        input [7:0] x;
        div24 = (x >= 8'd168) ? 4'd7 : (x >= 8'd144) ? 4'd6 : (x >= 8'd120) ? 4'd5 : (x >= 8'd96) ? 4'd4 :
                (x >= 8'd72)  ? 4'd3 : (x >= 8'd48)  ? 4'd2 : (x >= 8'd24)  ? 4'd1 : 4'd0;
    endfunction

    // ------------------------------------------------------------------ state
    reg  [3:0]  st;
    reg  [7:0]  nseam;
    reg  [6:0]  ir;
    reg  [2:0]  ic, il;
    reg  [5:0]  p;              // seams found so far
    reg  [7:0]  w_img;          // width stored in SRAM (still holding the pending seam if rm)
    reg  [2:0]  pend;           // seams found but not yet written back (T holds their thresholds)
    reg  [2:0]  pins;           // pending seams that existed before the seam being backtraced
    reg         wrp;            // this DP pass writes the compacted rows back
    reg  [7:0]  wdp;            // width after removal
    reg  [7:0]  lastj;          // wdp - 1
    reg  [3:0]  nR, nC;         // chunks to read / to compute
    reg  [2:0]  lastk;
    reg  [4:0]  lastl;
    reg  [23:0] lm_eq, lm_gt;     // lane == lastl / lane > lastl, registered (lastl is stable well before first use)
    integer     lm;
    always @(posedge i_clk) for (lm = 0; lm < 24; lm = lm + 1) begin lm_eq[lm] <= (lm == lastl); lm_gt[lm] <= (lm > lastl); end
    reg  [7:0]  si;             // slot (row being read), 0..128
    reg  [4:0]  t;              // cycle inside the slot
    reg  [7:0]  orow;
    reg         rbusy, nb_full, cur_vld;
    reg  [3:0]  rt;
    reg  [7:0]  rem;
    reg  [2:0]  ak;
    reg  [2:0]  dn;             // drain counter for the argmin pipeline
    reg  [15:0] bval;
    reg  [2:0]  bc;
    reg  [23:0] bl;            // one-hot lane inside chunk bc
    reg  [7:0]  bcol;
    reg         iss;            // backtrace: still issuing pointer reads
    reg  [6:0]  ra;             // next row to issue (always in chunk bc until a decode crosses a chunk boundary)
    reg         tv0, tv1, tv2;  // tags of the three pointer-read stages (address reg / SRAM Q / pqr)
    reg  [6:0]  tr0, tr1, tr2;
    reg         rdv_p1, rdv_p2, rdv_d;          // read issued 3 cycles ago (pin flop, SRAM, iqr)
    reg  [2:0]  rdk_p1, rdk_p2, rdk_d;
    reg         q0v, qav, s1v;
    reg  [2:0]  q0k, qak, s1k;
    reg  [6:0]  q0row, qarow, s1row;
    reg         s3v;
    reg         s2v;
    reg  [2:0]  s2k;
    reg  [6:0]  s2row;
    reg  [9:0]  pa_r [0:1];     // pointer SRAM pins, all registered, one copy per group of 3 macros
    reg         pcen_r [0:1], pwen_r [0:1];
    reg  [47:0] pqr;
    reg  [47:0] pd;
    reg  [31:0] od;
    reg  [31:0] in_d;           // input registered once: the testbench drives on the clock edge
    reg         in_v;
    reg         ov;
    reg         isw;            // a full input row sits in nb: start its DP

    reg  [7:0]  nb  [0:191];
    reg  [7:0]  hd  [0:3];      // bytes 0..3 of the row being computed (nb chunk 0 is overwritten first)
    reg  [7:0]  pl_n, pl_c;     // last pixel of the row being filled / computed
    reg  [7:0]  prv [0:191];
    reg  [15:0] M   [0:191];
    reg  [15:0] msave;
    reg  [8*NL-1:0] T [0:127];  // per row: sorted thresholds t_i, out[O] = stored[O + #{t_i <= O}]
    reg  [7:0]  s1cu [0:23];
    reg  [8:0]  s1cl [0:23];
    reg  [8:0]  s1cr [0:23];

    reg         rdy;            // o_in_ready straight from a flop (== st == S_IN, from the shadow's next state)
    assign o_in_ready  = rdy;
    assign o_out_data  = od;
    assign o_out_valid = ov;

    // ------------------------------------------------------------------ slot control
    // Control flags registered one cycle ahead from the next-state shadow (cycle-identical, SCE_DBG checks them):
    // so = one-hot st, se_r = slot_end. Wide selects below are replicated per group of <= 64 flops.
    reg  [9:0]  so;
    reg         se_r;
    wire        dp        = so[S_DP];
    wire        last_slot = si[7];
    // Slot schedule (nR = chunks per row): reads of row si chunks 2..nR-1 at t = 0..Rm-1 (chunks 0..1 were issued at the end of
    // the previous slot), then the write-back (starts at wst: chunk k0p comes from prv, or from nb in the cycle it is consumed), then the next row's chunks 0..1 at
    // the end (one idle cycle if there is no write, then 2 chunks). A chunk issued at x is in nb from x+4, so row si chunk c is visible at slot time c+2:
    // after the DP consumed chunk c (time c) and its left neighbour c-1 (time c). A no-write slot is nR+1 cycles, a write slot nR+Wd+Wn.
    // The per-slot constants are registers: knx (first chunk changed by the seam, from T[0] before it rotates) is taken in t = 0..1,
    // then three small stages (A, B, C) derive the next slot's schedule, and slot_end copies it into the active set (a_*).
    // slot_end is at t >= 5 and the last C stage is visible at t = 4. Slot 0 gets its constants in S_PRE (no write-back).
    reg  [3:0]  knx;
    reg  [4:0]  A_Wn, A_Wd, A_Rm;   reg A_ls, A_pre;
    reg  [4:0]  B_Wn, B_Rm, B_wst, B_wend;   reg B_ls, B_pre;
    reg  [4:0]  n_Rm, n_rot, n_wst, n_wend, n_wpre, n_se, n_dko, n_wko;   reg n_wsel, n_pre;
    reg  [4:0]  a_Rm, a_rot, a_wst, a_wend, a_wpre, a_se, a_dko, a_wko;   reg a_wsel, a_pre;
    wire [4:0]  Rm = a_Rm, wst = a_wst, wend = a_wend, wpre = a_wpre;
    wire        slot_end  = se_r;
    wire        pre_ph    = so[S_PRE];
    wire        pre_rd    = a_pre && (t >= a_wpre);
    reg         frd, fwr;                    // img_rd / dp_wr, registered ahead
    reg  [9:0]  rdA, wra;                    // image read address / write-back address {si - 1, wk}, registered ahead
    wire        dp_wr     = fwr;
    wire        in_ph     = so[S_IN] | so[S_TAIL];
    wire        c1        = (dp || in_ph) && (si >= 8'd2) && (t < {1'b0, nC});
    wire        out_rd    = (st == S_OUT) && rbusy && (rt < nR);
    wire        img_rd    = frd;
    wire [2:0]  rd_k      = rdA[2:0];
    wire [9:0]  rd_addr   = rdA;
    reg  [7:0]  th [0:NL-1];                // thresholds of the row being read, 255 = unused
    reg  [7:0]  ti [0:NL-1];                // thresholds of the row being backtraced (before the new seam)
    integer     ti0;
    always @* for (ti0 = 0; ti0 < NL; ti0 = ti0 + 1) begin
        th[ti0] = (ti0 < pend) ? T[0][8*ti0 +: 8]   : 8'd255;
        ti[ti0] = (ti0 < pins) ? T[127][8*ti0 +: 8] : 8'd255;
    end
    wire        out_rowend = (st == S_OUT) && rbusy && (rt == nR);

    reg  [23:0] olR, shR, mxR, cpR;          // prv selects per 8 bytes (j / 8): out_load, out_sh4, out_mix, cp_en && chunk t
    reg  [1:0]  rmR [0:23];                  // rem[1:0] for out_mix, per 8 bytes
    reg  [63:0] tupR, rotR;                  // T push (tup) / rotate (not tup), per 2 rows

    // S_PREP constants, precomputed during S_BT from the values w_img / pend take at bt_done (stable for >= 127 cycles before it)
    reg  [7:0]  pp_wn0, pp_wn, pp_wl0, pp_wl, pp_ll;   reg [3:0] pp_nR0, pp_nR, pp_nC, pp_lk;
    wire [7:0]  pp_w   = wrp ? wdp : w_img;
    wire [2:0]  pp_pe  = (wrp ? 3'd0 : pend) + 3'd1;
    always @(posedge i_clk) begin
        pp_wn0 <= pp_w - {5'd0, pp_pe};   pp_nR0 <= nck(pp_w);
        pp_wn  <= pp_wn0;   pp_wl0 <= pp_wn0 - 8'd1;   pp_nC <= nck(pp_wn0);   pp_nR <= pp_nR0;
        pp_wl  <= pp_wl0;   pp_lk  <= div24(pp_wl0);
        pp_ll  <= pp_wl - {pp_lk, 4'd0} - {1'b0, pp_lk, 3'd0};
    end
    wire [7:0]  wn_prep   = pp_wn;

    // ------------------------------------------------------------------ image SRAM
    wire [191:0] iq;
    reg  [191:0] idat_c, wdat;              // the SRAM pins are flops (idat/icen/iwen/ia), Q is registered into iqr: 2 cycles more read latency
    reg  [23:0]  icen_c;
    reg          iwen_c;
    reg  [9:0]   ia_c;
    reg  [191:0] idat, iqr;
    reg  [23:0]  icen;
    reg          iwen [0:3];             // shared pins replicated per group of 6 macros (post-APR wire load)
    reg  [9:0]   ia   [0:3];
    integer a0, a1, b0, ig;

    reg  [23:0]  wsR, wpR;                  // write-back chunk k from nb / prv, per 8 lanes: [3k + lane / 8]
    reg  [3:0]   finR;                      // st == S_IN: [0..2] idat lanes / 8, [3] icen / iwen / ia
    always @* begin                         // write-back data: chunk wk of row si-1 (still in nb in the last slot)
        wdat = 192'd0;
        for (a0 = 0; a0 < 8; a0 = a0 + 1)
            for (a1 = 0; a1 < 24; a1 = a1 + 1)
                wdat[8*a1 +: 8] = wdat[8*a1 +: 8] | ({8{wsR[3*a0 + a1/8]}} & nb[24*a0 + a1]) | ({8{wpR[3*a0 + a1/8]}} & prv[24*a0 + a1]);
    end

    always @* begin
        icen_c = {24{1'b1}};
        iwen_c = 1'b1;
        ia_c   = rd_addr;
        for (b0 = 0; b0 < 24; b0 = b0 + 1)
            idat_c[8*b0 +: 8] = finR[b0 / 8] ? in_d[31 - 8*(b0 % 4) -: 8] : wdat[8*b0 +: 8];
        if (finR[3]) begin
            iwen_c = 1'b0;
            ia_c   = {ir, ic};
            for (b0 = 0; b0 < 24; b0 = b0 + 1) icen_c[b0] = !(in_v && (b0 / 4 == il));
        end else if (img_rd) begin
            icen_c = 24'd0;
        end else if (dp_wr) begin
            icen_c = 24'd0;
            iwen_c = 1'b0;
            ia_c   = wra;
        end
    end

    always @(posedge i_clk) begin
        icen <= icen_c;
        for (ig = 0; ig < 4; ig = ig + 1) begin iwen[ig] <= iwen_c; ia[ig] <= ia_c; end
        idat <= idat_c;
        iqr  <= iq;
    end

    genvar g;
    generate
        for (g = 0; g < 24; g = g + 1) begin : G_IMG
            sram_1024x8_t13 u_img (.Q(iq[8*g +: 8]), .CLK(i_clk), .CEN(icen[g]), .WEN(iwen[g / 6]), .A(ia[g / 6]), .D(idat[8*g +: 8]));
        end
    endgenerate

    // ------------------------------------------------------------------ back-pointer SRAM
    // Pins are flops (pa_r/pcen_r/pwen_r/pd) and Q goes straight into pqr. The backtrace issues one row per cycle with the
    // chunk assumed unchanged (bc); a decode that crosses a chunk boundary (lane 0 going L / lane 23 going R) flushes the
    // two reads in flight and re-issues the next row at the right chunk.
    wire [47:0] pq;
    reg  [23:0] isL, isR, bl_n;
    reg         lft, rgt;
    wire [7:0]  bcm = bcol - 8'd1, bcp = bcol + 8'd1;
    integer r0, pg;

    wire        bt     = so[S_BT];
    wire        dec    = bt && tv2;
    wire        xl     = bl[0]  && isL[0];
    wire        xr     = bl[23] && isR[23];
    wire        flush  = dec && (tr2 != 7'd1) && (xl || xr);    // rows 127..1 are read, row 1 decodes the column of row 0
    wire        bt_done = dec && (tr2 == 7'd1);
    wire [2:0]  nc     = bc - {2'd0, xl} + {2'd0, xr};
    wire        issue  = bt && (flush || iss);
    wire [6:0]  row_i  = flush ? tr2 - 7'd1 : ra;
    wire [2:0]  chk_i  = flush ? nc : bc;

    always @* begin                         // decode lane bl of the registered pointer chunk
        for (r0 = 0; r0 < 24; r0 = r0 + 1) begin
            isL[r0] = (pqr[2*r0 +: 2] == 2'd1);
            isR[r0] = (pqr[2*r0 +: 2] == 2'd2);
        end
        lft  = (bl & isL) != 24'd0;
        rgt  = (bl & isR) != 24'd0;
        bl_n = lft ? {bl[0], bl[23:1]} : rgt ? {bl[22:0], bl[23]} : bl;
    end
    wire [7:0] ncol = lft ? bcm : rgt ? bcp : bcol;

    always @(posedge i_clk) begin
        pqr    <= pq;
        for (pg = 0; pg < 2; pg = pg + 1) begin
            pa_r[pg]   <= bt ? {row_i, chk_i} : {s2row, s2k};
            pcen_r[pg] <= bt ? !issue : !s2v;
            pwen_r[pg] <= bt ? 1'b1   : !s2v;
        end
    end

    generate
        for (g = 0; g < 6; g = g + 1) begin : G_PTR
            sram_1024x8_t13 u_ptr (.Q(pq[8*g +: 8]), .CLK(i_clk), .CEN(pcen_r[g / 3]), .WEN(pwen_r[g / 3]), .A(pa_r[g / 3]), .D(pd[8*g +: 8]));
        end
    endgenerate

    // ------------------------------------------------------------------ DP stage 0: mux + absolute differences (stage 1, the cost sums, is in the register block)
    reg  [7:0] cw [0:25];                   // row[24k-1 .. 24k+24]
    reg  [7:0] pw [0:23];
    reg  [7:0] Ln [0:23], Un [0:23], Rn [0:23];    // stage 0: the three neighbours, registered raw (the abs diffs + sums are stage 1)
    reg  [7:0] Lr [0:23], Ur [0:23], Rr [0:23];
    reg  [7:0] Lp, Rp, Up;
    reg  [55:0] tsR;                        // t[2:0] == e, per 4 lanes: [7e + lane / 4], [7e + 6] = cw[24..25]
    reg  [23:0] rpz;                        // t[2:0] == lastk && lane == lastl (R neighbour wraps to hd[0])
    reg  [7:0]  cs;
    function [7:0] absd; input [7:0] a, b; absd = (a > b) ? a - b : b - a; endfunction
    integer e0, e1;

    always @* begin
        for (e1 = 0; e1 < 26; e1 = e1 + 1) cw[e1] = 8'd0;
        for (e1 = 0; e1 < 24; e1 = e1 + 1) pw[e1] = 8'd0;
        for (e0 = 0; e0 < 8; e0 = e0 + 1)
            for (e1 = 0; e1 < 26; e1 = e1 + 1) begin
                if (e0 == 0) cs = (e1 == 0) ? pl_c : (e1 < 5) ? hd[(e1 + 3) % 4] : nb[(e1 + 191) % 192];
                else         cs = (e1 == 25 && e0 == 7) ? hd[0] : nb[(24*e0 + e1 - 1) % 192];
                cw[e1] = cw[e1] | ({8{tsR[7*e0 + (e1 < 24 ? e1 / 4 : 6)]}} & cs);
                if (e1 < 24) pw[e1] = pw[e1] | ({8{tsR[7*e0 + e1 / 4]}} & prv[24*e0 + e1]);
            end
        for (e1 = 0; e1 < 24; e1 = e1 + 1) begin
            Lp = cw[e1];
            Up = pw[e1];
            Rp = rpz[e1] ? hd[0] : cw[e1 + 2];
            Ln[e1] = Lp; Un[e1] = Up; Rn[e1] = Rp;
        end
    end

    // ------------------------------------------------------------------ DP stage 2a: M neighbours (mux, registered) + cost sums
    // pipeline: t cw mux -> q0 (Lr/Ur/Rr) -> qa (abs diffs; M mux of chunk k) -> s1 (cost sums s1c*, mwr) -> s2 (M sums) -> s3 (best, M write)
    reg  [15:0] mwr [0:24];                 // M[24k .. 24k+24] (zero for row 1), k = s1k, registered
    reg  [15:0] mwa [0:23];                 // M[24k .. 24k+23], k = ak (argmin read, own mux)
    reg  [15:0] sU_n [0:23], sL_n [0:23], sR_n [0:23];
    reg  [15:0] sU_r [0:23], sL_r [0:23], sR_r [0:23];
    reg  [15:0] mwn [0:24];
    reg  [7:0]  qaoh, s1oh, s2oh, s3oh;      // one-hot chunk index at qa / s1 / s2 / s3
    reg         qaz;                         // qa chunk belongs to row 1 (row 0 has M = 0)
    reg  [55:0] mwR;                         // qaoh[k] && !qaz, per 4 lanes of mwn: [7k + lane / 4] (lane 24 in group 6)
    reg  [47:0] maR;                         // ak == k, per 4 lanes of mwa: [6k + lane / 4]
    reg  [23:0] armR;                        // argmin lane mask: ak < lastk || (ak == lastk && lane <= lastl)
    reg         aL0;                         // s2k != 0
    reg  [23:0] aRm, padm;                   // s2k == lastk && lane == lastl / lane > lastl
    integer     mq;
    reg  [7:0]  dRL [0:23], dUL [0:23], dUR [0:23];
    integer f0, f1, h;

    always @* begin
        for (f1 = 0; f1 < 25; f1 = f1 + 1) mwn[f1] = 16'd0;
        for (f1 = 0; f1 < 24; f1 = f1 + 1) mwa[f1] = 16'd0;
        for (f0 = 0; f0 < 8; f0 = f0 + 1) begin
            for (f1 = 0; f1 < 24; f1 = f1 + 1) begin
                mwn[f1] = mwn[f1] | ({16{mwR[7*f0 + f1 / 4]}} & M[24*f0 + f1]);
                mwa[f1] = mwa[f1] | ({16{maR[6*f0 + f1 / 4]}} & M[24*f0 + f1]);
            end
            if (f0 != 7) mwn[24] = mwn[24] | ({16{mwR[7*f0 + 6]}} & M[(24*f0 + 24) % 192]);
        end
        for (h = 0; h < 24; h = h + 1) begin
            sU_n[h] = mwr[h] + s1cu[h];
            sL_n[h] = ((h == 0) ? msave : mwr[h - 1]) + s1cl[h];
            sR_n[h] = mwr[h + 1] + s1cr[h];
        end
    end

    // ------------------------------------------------------------------ DP stage 2b: min / direction, M write
    reg  [15:0] best_n [0:23], bestr [0:23];
    reg  [1:0]  dir_n  [0:23];
    integer g2;

    reg ltl, ltr, aL, aR;
    always @* begin                         // min(U, L, R), ties U, L, R: the three compares run in parallel
        for (g2 = 0; g2 < 24; g2 = g2 + 1) begin
            aL  = (g2 != 0) || aL0;
            aR  = !aRm[g2];
            ltl = aL && (sL_r[g2] < sU_r[g2]);
            ltr = aR && (ltl ? (sR_r[g2] < sL_r[g2]) : (sR_r[g2] < sU_r[g2]));
            best_n[g2] = ltr ? sR_r[g2] : ltl ? sL_r[g2] : sU_r[g2];
            dir_n[g2]  = ltr ? 2'd2 : ltl ? 2'd1 : 2'd0;
            if (padm[g2]) dir_n[g2] = 2'd0;       // padding lanes (X from the unwritten SRAM cells) (kept: written as defined 0)
        end
    end

    // argmin over one chunk of the bottom row (leftmost minimum), one compare level per register stage:
    //   ar = masked chunk, then 24 -> 12 -> 6 -> 3 -> 2 -> 1 (t1..t5), then compare with the running best.
    reg  [15:0] ar [0:23];                   // M < 0xFFFF always (<= 127 * 510), so 0xFFFF marks masked lanes
    reg  [15:0] t1v [0:11];  reg [4:0] t1i [0:11];
    reg  [15:0] t2v [0:5];   reg [4:0] t2i [0:5];
    reg  [15:0] t3v [0:2];   reg [4:0] t3i [0:2];
    reg  [15:0] t4v [0:1];   reg [4:0] t4i [0:1];
    reg  [15:0] t5v;         reg [4:0] t5i;
    reg  [15:0] n1v [0:11];  reg [4:0] n1i [0:11];
    reg  [15:0] n2v [0:5];   reg [4:0] n2i [0:5];
    reg  [15:0] n3v [0:2];   reg [4:0] n3i [0:2];
    reg  [15:0] n4v [0:1];   reg [4:0] n4i [0:1];
    reg  [15:0] n5v;         reg [4:0] n5i;
    reg  v0, v1, v2, v3, v4, v5;
    reg  [2:0] tk0, tk1, tk2, tk3, tk4, tk5;
    integer q0;

    always @* begin
        for (q0 = 0; q0 < 12; q0 = q0 + 1)
            if (ar[2*q0 + 1] < ar[2*q0]) begin n1v[q0] = ar[2*q0 + 1]; n1i[q0] = 2*q0 + 1; end
            else                         begin n1v[q0] = ar[2*q0];     n1i[q0] = 2*q0;     end
        for (q0 = 0; q0 < 6; q0 = q0 + 1)
            if (t1v[2*q0 + 1] < t1v[2*q0]) begin n2v[q0] = t1v[2*q0 + 1]; n2i[q0] = t1i[2*q0 + 1]; end
            else                           begin n2v[q0] = t1v[2*q0];     n2i[q0] = t1i[2*q0];     end
        for (q0 = 0; q0 < 3; q0 = q0 + 1)
            if (t2v[2*q0 + 1] < t2v[2*q0]) begin n3v[q0] = t2v[2*q0 + 1]; n3i[q0] = t2i[2*q0 + 1]; end
            else                           begin n3v[q0] = t2v[2*q0];     n3i[q0] = t2i[2*q0];     end
        if (t3v[1] < t3v[0]) begin n4v[0] = t3v[1]; n4i[0] = t3i[1]; end
        else                 begin n4v[0] = t3v[0]; n4i[0] = t3i[0]; end
        n4v[1] = t3v[2]; n4i[1] = t3i[2];
        if (t4v[1] < t4v[0]) begin n5v = t4v[1]; n5i = t4i[1]; end
        else                 begin n5v = t4v[0]; n5i = t4i[0]; end
    end

    // ------------------------------------------------------------------ nb fill with on-the-fly seam removal
    // out[O] = stored[O + cnt(O)], cnt(O) = #{i: th[i] <= O}; lane c of chunk rdk_d is output O = 24 rdk_d + c.
    // Sources past lane 23 belong to the next chunk and are patched into lanes 24-NL..23 when that chunk is read.
    reg  [7:0]  cq [0:23];
    reg  [7:0]  fixq [0:NL-1];
    reg         fixv [0:NL-1];
    wire [7:0]  qbase = {rdk_p1, 4'd0} + {1'b0, rdk_p1, 3'd0};   // chunk issued one cycle ago
    reg  [8:0]  dl9;
    reg  [3:0]  cn;
    reg  [1:0]  cn_n [0:23];  reg [1:0] cn_r [0:23];
    reg  [1:0]  fcn_n [0:NL-1]; reg [1:0] fcn_r [0:NL-1];
    reg  [7:0]  thq [0:NL-1];                // issue + 1: thresholds in force when the read was issued
    reg  [8:0]  dlq [0:NL-1], dlf [0:NL-1];  // issue + 2: threshold - chunk base (and + 24)
    integer     c0, ci, cm;

    always @* begin
        for (c0 = 0; c0 < 24; c0 = c0 + 1) begin
            cn = 4'd0;
            for (ci = 0; ci < NL; ci = ci + 1)
                if (dlq[ci][8] || dlq[ci][7:0] <= c0) cn = cn + 4'd1;
            cn_n[c0] = cn[1:0];
        end
        for (cm = 0; cm < NL; cm = cm + 1) begin
            cn = 4'd0;
            for (ci = 0; ci < NL; ci = ci + 1)
                if (dlf[ci][8] || dlf[ci][7:0] <= 24 - NL + cm) cn = cn + 4'd1;
            fcn_n[cm] = cn[1:0];
        end
    end
    always @(posedge i_clk) begin
        for (ci = 0; ci < NL; ci = ci + 1) begin
            thq[ci] <= th[ci];
            dlq[ci] <= {1'b0, thq[ci]} - {1'b0, qbase};
            dlf[ci] <= {1'b0, thq[ci]} - {1'b0, qbase} + 9'd24;
        end
        for (c0 = 0; c0 < 24; c0 = c0 + 1) cn_r[c0] <= cn_n[c0];
        for (cm = 0; cm < NL; cm = cm + 1) fcn_r[cm] <= fcn_n[cm];
    end
    always @* begin
        for (c0 = 0; c0 < 24; c0 = c0 + 1) begin
            cq[c0] = iqr[8*23 +: 8];
            for (ci = 0; ci <= NL; ci = ci + 1)
                if (cn_r[c0] == ci && c0 + ci <= 23) cq[c0] = iqr[8*(c0 + ci) +: 8];
        end
        for (cm = 0; cm < NL; cm = cm + 1) begin
            fixq[cm] = 8'd0;
            fixv[cm] = (rdk_d != 3'd0) && (24 - NL + cm + fcn_r[cm] >= 24);
            for (ci = 0; ci <= NL; ci = ci + 1)
                if (fcn_r[cm] == ci && 24 - NL + cm + ci >= 24) fixq[cm] = iqr[8*(24 - NL + cm + ci - 24) +: 8];
        end
    end

    reg  [7:0]  nb_n [0:191];               // nb after this edge: the last chunk read is forwarded into cur
    reg  [47:0] inw;                        // in_v && st == S_IN && ic == j / 24 && il == (j % 24) / 4, per 4 bytes: [j / 4]
    reg  [23:0] ldR;                        // rdv_d && rdk_d == j / 24, per 8 bytes: [j / 8]
    reg  [6:0]  fxs;                        // rdv_d && rdk_d == k + 1 (fix lanes 21..23 of chunk k)
    integer c1i;
    always @* begin
        for (c1i = 0; c1i < 192; c1i = c1i + 1) begin
            nb_n[c1i] = nb[c1i];
            if (inw[c1i / 4]) nb_n[c1i] = in_d[31 - 8*(c1i % 4) -: 8];
            else if (ldR[c1i / 8]) nb_n[c1i] = cq[c1i % 24];
            else if (c1i % 24 >= 24 - NL && c1i / 24 < 7 && fxs[(c1i / 24) % 7] && fixv[c1i % 24 - (24 - NL)]) nb_n[c1i] = fixq[c1i % 24 - (24 - NL)];
        end
    end

    // last pixel of the row being filled (lane lastl of chunk lastk, or the patched lane when it comes from the next chunk)
    wire        cp_en = (dp || in_ph) && (si >= 8'd1) && (t < {1'b0, nC});
    reg  [7:0]  pl_nn, pl_cq, pl_fq;
    reg         plk, plf;                // rdv_d && rdk_d == lastk / lastk + 1, registered from the p2 stage
    reg         plfv;
    integer     pq0;
    always @* begin
        pl_cq = 8'd0; pl_fq = 8'd0; plfv = 1'b0;
        for (pq0 = 0; pq0 < 24; pq0 = pq0 + 1) pl_cq = pl_cq | ({8{lm_eq[pq0]}} & cq[pq0]);
        for (pq0 = 0; pq0 < NL; pq0 = pq0 + 1) begin
            pl_fq = pl_fq | ({8{lm_eq[24 - NL + pq0]}} & fixq[pq0]);
            plfv  = plfv | (lm_eq[24 - NL + pq0] && fixv[pq0]);
        end
        pl_nn = pl_n;
        if (so[S_IN]) begin
            if (in_v && ic == 3'd7 && il == 3'd4) pl_nn = in_d[7:0];
        end else if (plk) pl_nn = pl_cq;
        else if (plf && plfv) pl_nn = pl_fq;
    end

    // ------------------------------------------------------------------ output word
    reg  [31:0] mixw;
    reg  [7:0]  mb;
    integer x0, x1;

    always @* begin
        for (x0 = 0; x0 < 4; x0 = x0 + 1) begin
            mb = prv[x0];
            for (x1 = 0; x1 < 4; x1 = x1 + 1)
                if (x0 >= rem[1:0] && x0 - rem[1:0] == x1) mb = nb[x1];
            mixw[31 - 8*x0 -: 8] = mb;
        end
    end

    // p / dn: async reset so the gate netlist clears every bit (a sync reset gets merged into
    // the incrementer as x^x, which 3-valued gate sim leaves X and spreads into st)
    always @(posedge i_clk or posedge i_rst) begin
        if (i_rst) begin p <= 6'd0; dn <= 3'd0; end
        else begin
            if (st == S_ARG && ak == lastk) dn <= 3'd0;
            else if (st == S_DRN) dn <= dn + 3'd1;
            if (bt_done) p <= p + 6'd1;
        end
    end

    // registered reset copies (i_rst arrives late: input delay 1.0); the async p/dn block keeps i_rst
    reg rq_c, rq_s, rq_k;
    reg [7:0] seam_q;           // i_seam_num registered at the port
    always @(posedge i_clk) begin rq_c <= i_rst; rq_s <= i_rst; rq_k <= i_rst; end

    // ------------------------------------------------------------------ control
    always @(posedge i_clk) begin
        if (rq_c) begin
            st <= S_IN; nseam <= 8'd0;
            ir <= 7'd0; ic <= 3'd0; il <= 3'd0;
            w_img <= 8'd188; pend <= 3'd0; pins <= 3'd0; wrp <= 1'b0; iss <= 1'b0; ra <= 7'd0;
            tv0 <= 1'b0; tv1 <= 1'b0; tv2 <= 1'b0;
            si <= 8'd0; t <= 5'd8; isw <= 1'b0;
            wdp <= 8'd188; lastj <= 8'd187; nR <= 4'd8; nC <= 4'd8; lastk <= 3'd7; lastl <= 5'd19;
            orow <= 8'd0; rbusy <= 1'b0; rt <= 4'd0; nb_full <= 1'b0; cur_vld <= 1'b0; rem <= 8'd0;
            ak <= 3'd0; bval <= 16'hFFFF;
            rdv_p1 <= 1'b0; rdv_p2 <= 1'b0; rdv_d <= 1'b0; v0 <= 1'b0; v1 <= 1'b0; v2 <= 1'b0; v3 <= 1'b0; v4 <= 1'b0; v5 <= 1'b0; q0v <= 1'b0; qav <= 1'b0; s1v <= 1'b0; s2v <= 1'b0; s3v <= 1'b0; ov <= 1'b0; in_v <= 1'b0;
        end else begin
            rdv_p1 <= img_rd; rdv_p2 <= rdv_p1; rdv_d <= rdv_p2;
            q0v   <= c1;
            qav   <= q0v;
            s1v   <= qav;
            s2v   <= s1v;
            s3v   <= s2v;
            tv0   <= issue;
            tv1   <= tv0 && !flush;
            tv2   <= tv1 && !flush;
            if (issue) begin ra <= row_i - 7'd1; iss <= (row_i != 7'd1); end
            v0 <= (st == S_ARG); v1 <= v0; v2 <= v1; v3 <= v2;
            v4 <= v3; v5 <= v4;
            if (v5 && t5v < bval) begin
                bval <= t5v;
            end
            ov    <= 1'b0;
            in_v  <= i_in_valid && (st == S_IN);
            isw   <= (st == S_IN) && in_v && ic == 3'd7 && il == 3'd4;
            case (st)
                S_IN: begin
                    nseam <= seam_q;
                    if (in_v) begin
                        if (ic == 3'd7 && il == 3'd4) begin
                            ic <= 3'd0; il <= 3'd0; ir <= ir + 7'd1;
                            if (ir == 7'd127) st <= S_TAIL;
                        end else if (il == 3'd5) begin
                            il <= 3'd0; ic <= ic + 3'd1;
                        end else il <= il + 3'd1;
                    end
                end
                S_TAIL: if (t == {1'b0, nC} && s1v) begin st <= S_ARG; ak <= 3'd0; bval <= 16'hFFFF; end
                S_PREP: begin
                    wdp   <= pp_wn;
                    lastj <= pp_wl;
                    nR    <= pp_nR;
                    nC    <= pp_nC;
                    lastk <= pp_lk[2:0];
                    lastl <= pp_ll[4:0];
                    si <= 8'd0; t <= 5'd0;
                    orow <= 8'd0; rbusy <= 1'b0; rt <= 4'd0; nb_full <= 1'b0; cur_vld <= 1'b0; rem <= 8'd0;
                    wrp   <= (pend == NL) && ({2'd0, p} != nseam);
                    st <= ({2'd0, p} == nseam) ? S_OUT : S_PRE;
                end
                S_PRE: begin           // row 0 chunks 0..1 (the first slot's lead)
                    t <= (t == 5'd1) ? 5'd0 : t + 5'd1;
                    if (t == 5'd1) st <= S_DP;
                end
                S_DP: begin
                    t <= slot_end ? 5'd0 : t + 5'd1;
                    if (slot_end) begin
                        si  <= si + 8'd1;
                        if (last_slot) begin st <= S_ARG; ak <= 3'd0; bval <= 16'hFFFF; end
                    end
                end
                S_ARG: begin
                    pins <= wrp ? 3'd0 : pend;
                    ak <= ak + 3'd1;
                    if (ak == lastk) st <= S_DRN;
                end
                S_DRN: begin
                    if (dn == 3'd5) begin st <= S_BT; iss <= 1'b1; ra <= 7'd127; end
                end
                S_BT: begin
`ifdef SCE_DBG
                    if (dec) $display("SEAM p=%0d row=%0d col=%0d", p, tr2, ncol);
`endif
                    if (bt_done) begin if (wrp) w_img <= wdp; pend <= (wrp ? 3'd0 : pend) + 3'd1; st <= S_PREP; end
                end
                S_OUT: begin
                    if (!rbusy && !nb_full && orow != 8'd128) begin
                        rbusy <= 1'b1; rt <= 4'd0;
                    end else if (rbusy) begin
                        rt <= rt + 4'd1;
                        if (rt == nR + 4'd2) begin rbusy <= 1'b0; nb_full <= 1'b1; orow <= orow + 8'd1; end
                    end
                    if (!cur_vld) begin
                        if (nb_full) begin rem <= wdp; cur_vld <= 1'b1; nb_full <= 1'b0; end
                    end else if (rem >= 8'd4) begin
                        ov <= 1'b1; rem <= rem - 8'd4;
                    end else if (nb_full) begin
                        ov <= 1'b1; rem <= wdp - (8'd4 - rem); nb_full <= 1'b0;
                    end else if (rem == 8'd0 && orow == 8'd128 && !rbusy) st <= S_END;
                end
                default: ;
            endcase
            if (in_ph) begin
                if (isw) begin t <= 5'd0; si <= si + 8'd1; end
                else if (t != {1'b0, nC}) t <= t + 5'd1;
            end
        end
    end

    // ------------------------------------------------------------------ registers with no reset value
    // (kept out of the reset block so i_rst does not gate every one of them)
    always @(posedge i_clk) begin
        rdk_p1 <= rd_k;   rdk_p2 <= rdk_p1;   rdk_d <= rdk_p2;
        q0k   <= t[2:0];
        q0row <= si[6:0] - 7'd1;
        qak   <= q0k;
        qarow <= q0row;
        qaz   <= (q0row == 7'd1);
        qaoh  <= 8'd1 << q0k;
        for (mq = 0; mq < 56; mq = mq + 1) mwR[mq] <= (q0k == mq / 7) && (q0row != 7'd1);
        s1k   <= qak;
        s1row <= qarow;
        s1oh  <= qaoh;
        s2k   <= s1k;
        s2oh  <= s1oh;
        s2row <= s1row;
        s3oh  <= s2oh;
        tr0   <= row_i;
        tr1   <= tr0;
        tr2   <= tr1;
        tk0 <= ak; tk1 <= tk0; tk2 <= tk1; tk3 <= tk2; tk4 <= tk3; tk5 <= tk4;
        if (v5 && t5v < bval) begin
            bc <= tk5; bl <= 24'd1 << t5i;
            bcol <= {tk5, 4'd0} + {1'b0, tk5, 3'd0} + {3'd0, t5i};
        end
        if (st == S_BT && dec) begin bc <= nc; bl <= bl_n; bcol <= ncol; end
        in_d  <= i_in_data;
        if (st == S_OUT && cur_vld) begin
            if (rem >= 8'd4) od <= {prv[0], prv[1], prv[2], prv[3]};
            else if (nb_full) od <= mixw;
        end
    end

    // ------------------------------------------------------------------ next-state shadow
    // The control block above stays as the reference. This block recomputes its next st / t / si / nb_full / cur_vld / rem / rbusy / rt
    // (SCE_DBG checks the two agree) so the wide-fanout selects (prv, idat, T) can be flops instead of decodes of st / t.
    reg  [3:0]  st_n;   reg [4:0] t_n;   reg [7:0] si_n;   reg nbf_n, cv_n, rb_n;   reg [7:0] rem_n;   reg [3:0] rt_n, nC_n;
    reg  [4:0]  a_rot_n, a_wko_n;   reg a_wsel_n;
    reg  [4:0]  a_Rm_n, a_dko_n, a_wpre_n, a_wst_n, a_wend_n, a_se_n;   reg a_pre_n;
    reg  [2:0]  ic_n, il_n, ak_n;   reg [7:0] orow_n;
    always @* begin
        st_n = st; t_n = t; si_n = si; nbf_n = nb_full; cv_n = cur_vld; rem_n = rem; rb_n = rbusy; rt_n = rt; nC_n = nC;
        ic_n = ic; il_n = il; orow_n = orow;
        case (st)
            S_IN:   begin
                if (in_v && ic == 3'd7 && il == 3'd4 && ir == 7'd127) st_n = S_TAIL;
                if (in_v) begin
                    if (ic == 3'd7 && il == 3'd4) begin ic_n = 3'd0; il_n = 3'd0; end
                    else if (il == 3'd5) begin il_n = 3'd0; ic_n = ic + 3'd1; end
                    else il_n = il + 3'd1;
                end
            end
            S_TAIL: if (t == {1'b0, nC} && s1v) st_n = S_ARG;
            S_PREP: begin
                si_n = 8'd0; t_n = 5'd0; rb_n = 1'b0; rt_n = 4'd0; nbf_n = 1'b0; cv_n = 1'b0; rem_n = 8'd0; nC_n = pp_nC; orow_n = 8'd0;
                st_n = ({2'd0, p} == nseam) ? S_OUT : S_PRE;
            end
            S_PRE:  begin t_n = (t == 5'd1) ? 5'd0 : t + 5'd1; if (t == 5'd1) st_n = S_DP; end
            S_DP:   begin t_n = slot_end ? 5'd0 : t + 5'd1; if (slot_end) begin si_n = si + 8'd1; if (last_slot) st_n = S_ARG; end end
            S_ARG:  if (ak == lastk) st_n = S_DRN;
            S_DRN:  if (dn == 3'd5) st_n = S_BT;
            S_BT:   if (bt_done) st_n = S_PREP;
            S_OUT: begin
                if (!rbusy && !nb_full && orow != 8'd128) begin rb_n = 1'b1; rt_n = 4'd0; end
                else if (rbusy) begin
                    rt_n = rt + 4'd1;
                    if (rt == nR + 4'd2) begin rb_n = 1'b0; nbf_n = 1'b1; orow_n = orow + 8'd1; end
                end
                if (!cur_vld) begin
                    if (nb_full) begin rem_n = wdp; cv_n = 1'b1; nbf_n = 1'b0; end
                end else if (rem >= 8'd4) rem_n = rem - 8'd4;
                else if (nb_full) begin rem_n = wdp - (8'd4 - rem); nbf_n = 1'b0; end
                else if (rem == 8'd0 && orow == 8'd128 && !rbusy) st_n = S_END;
            end
            default: ;
        endcase
        if (in_ph) begin
            if (isw) begin t_n = 5'd0; si_n = si + 8'd1; end
            else if (t != {1'b0, nC}) t_n = t + 5'd1;
        end
        a_rot_n  = pre_ph ? {1'b0, nR} - 5'd3 : slot_end ? n_rot  : a_rot;
        a_wko_n  = pre_ph ? 5'd0              : slot_end ? n_wko  : a_wko;
        a_wsel_n = pre_ph ? 1'b0              : slot_end ? n_wsel : a_wsel;
        a_Rm_n   = pre_ph ? {1'b0, nR} - 5'd2 : slot_end ? n_Rm   : a_Rm;
        a_wst_n  = pre_ph ? {1'b0, nR} - 5'd2 : slot_end ? n_wst  : a_wst;
        a_wend_n = pre_ph ? {1'b0, nR} - 5'd2 : slot_end ? n_wend : a_wend;
        a_wpre_n = pre_ph ? {1'b0, nR} - 5'd1 : slot_end ? n_wpre : a_wpre;
        a_se_n   = pre_ph ? {1'b0, nR}        : slot_end ? n_se   : a_se;
        a_dko_n  = pre_ph ? 5'd1 - {1'b0, nR} : slot_end ? n_dko  : a_dko;
        a_pre_n  = pre_ph ? 1'b1              : slot_end ? n_pre  : a_pre;
        ak_n     = so[S_ARG] ? ak + 3'd1 : (st_n == S_ARG) ? 3'd0 : ak;
    end
    wire [4:0] wk_n  = t_n + a_wko_n;
    wire       cp_n  = ((st_n == S_DP) || (st_n == S_IN) || (st_n == S_TAIL)) && (si_n >= 8'd1) && (t_n < {1'b0, nC_n});
    wire       wnb_n = si_n[7] || a_wsel_n;
    wire       dp_n  = (st_n == S_DP), pre_n = (st_n == S_PRE), out_n = (st_n == S_OUT);
    wire       tlr_n = (t_n < a_Rm_n);
    wire [4:0] dk5_n = tlr_n ? t_n + 5'd2 : t_n + a_dko_n;
    wire [2:0] rdk_n = pre_n ? t_n[2:0] : dp_n ? dk5_n[2:0] : rt_n[2:0];
    wire [6:0] rdr_n = pre_n ? 7'd0 : dp_n ? (tlr_n ? si_n[6:0] : si_n[6:0] + 7'd1) : orow_n[6:0];
    reg  [7:0] rqx;                        // reset copies for the flag groups below
    reg        se_d;                       // slot_end copy for hd / pl_c
    reg  [47:0] m3R;                       // s3v && s3oh[k], per 4 lanes of M: [j / 4]
    integer    k0;
    always @(posedge i_clk) rqx <= {8{i_rst}};
    always @(posedge i_clk) begin
        if (rqx[0]) begin
            so <= 10'd1 << S_IN; se_r <= 1'b0; se_d <= 1'b0; finR <= 4'hF; frd <= 1'b0; fwr <= 1'b0; rdA <= 10'd0;
        end else begin
            so    <= 10'd1 << st_n;
            se_r  <= dp_n && (t_n >= a_se_n);
            se_d  <= dp_n && (t_n >= a_se_n);
            finR  <= {4{st_n == S_IN}};
            frd   <= (dp_n && (tlr_n || (a_pre_n && t_n >= a_wpre_n))) || (out_n && rb_n && (rt_n < nR)) || pre_n;
            fwr   <= dp_n && (t_n >= a_wst_n) && (t_n < a_wend_n);
            rdA   <= {rdr_n, rdk_n};
        end
        wra <= {si_n[6:0] - 7'd1, wk_n[2:0]};
        for (k0 = 0; k0 < 24; k0 = k0 + 1) begin
            wsR[k0] <= (wk_n[2:0] == k0 / 3) && wnb_n;
            wpR[k0] <= (wk_n[2:0] == k0 / 3) && !wnb_n;
        end
        if (rqx[1]) tupR <= 64'd0; else tupR <= {64{(so[S_DRN] && dn == 3'd5) || dec}};
        if (rqx[2]) rotR <= 64'd0; else rotR <= {64{(dp_n && !si_n[7] && (t_n == a_rot_n)) || (out_n && rb_n && (rt_n == nR))}};
        if (rqx[3]) begin
            olR <= 24'd0; shR <= 24'd0; mxR <= 24'd0; cpR <= 24'd0;
        end else begin
            olR <= {24{out_n && !cv_n && nbf_n}};
            shR <= {24{out_n && cv_n && (rem_n >= 8'd4)}};
            mxR <= {24{out_n && cv_n && (rem_n < 8'd4) && nbf_n}};
            for (k0 = 0; k0 < 24; k0 = k0 + 1) cpR[k0] <= cp_n && (t_n[2:0] == k0 / 3);
        end
        for (k0 = 0; k0 < 24; k0 = k0 + 1) rmR[k0] <= rem_n[1:0];
        if (rqx[4]) begin
            inw <= 48'd0; ldR <= 24'd0; fxs <= 7'd0; plk <= 1'b0; plf <= 1'b0;
        end else begin
            for (k0 = 0; k0 < 48; k0 = k0 + 1) inw[k0] <= i_in_valid && so[S_IN] && (st_n == S_IN) && (ic_n == k0 / 6) && (il_n == k0 % 6);
            for (k0 = 0; k0 < 24; k0 = k0 + 1) ldR[k0] <= rdv_p2 && (rdk_p2 == k0 / 3);
            for (k0 = 0; k0 < 7; k0 = k0 + 1)  fxs[k0] <= rdv_p2 && (rdk_p2 == k0 + 1);
            plk <= rdv_p2 && (rdk_p2 == lastk);
            plf <= rdv_p2 && (rdk_p2 == lastk + 3'd1);
        end
        if (rqx[5]) m3R <= 48'd0;
        else for (k0 = 0; k0 < 48; k0 = k0 + 1) m3R[k0] <= s2v && s2oh[k0 / 6];
        for (k0 = 0; k0 < 48; k0 = k0 + 1) maR[k0] <= (ak_n == k0 / 6);
        for (k0 = 0; k0 < 24; k0 = k0 + 1) armR[k0] <= (ak_n < lastk) || (ak_n == lastk && k0 <= lastl);
        for (k0 = 0; k0 < 56; k0 = k0 + 1) tsR[k0] <= (t_n[2:0] == k0 / 7);
        for (k0 = 0; k0 < 24; k0 = k0 + 1) begin
            rpz[k0]  <= (t_n[2:0] == lastk) && lm_eq[k0];
            aRm[k0]  <= (s1k == lastk) && lm_eq[k0];
            padm[k0] <= (s1k == lastk) && lm_gt[k0];
        end
        aL0 <= (s1k != 3'd0);
    end
    always @(posedge i_clk) begin
        seam_q <= i_seam_num;
        rdy    <= rq_c ? 1'b1 : (st_n == S_IN);
    end
`ifdef SCE_DBG
    reg [3:0] st_c; reg [4:0] t_c; reg [7:0] si_c; reg nbf_c, cv_c, rb_c; reg [7:0] rem_c; reg [3:0] rt_c; reg chk_on;
    always @(posedge i_clk) begin
        st_c <= st_n; t_c <= t_n; si_c <= si_n; nbf_c <= nbf_n; cv_c <= cv_n; rb_c <= rb_n; rem_c <= rem_n; rt_c <= rt_n; chk_on <= !rq_c;
        if (chk_on && !rq_c && (rdy != (st == S_IN) || st != st_c || t != t_c || si != si_c || nb_full != nbf_c || cur_vld != cv_c || rbusy != rb_c || rem != rem_c || rt != rt_c))
            $display("SHADOW MISMATCH st %0d/%0d t %0d/%0d si %0d/%0d nbf %b/%b cv %b/%b rb %b/%b rem %0d/%0d rt %0d/%0d @%0t", st, st_c, t, t_c, si, si_c, nb_full, nbf_c, cur_vld, cv_c, rbusy, rb_c, rem, rem_c, rt, rt_c, $time);
    end
`endif
`ifdef SCE_DBG
    // reference (pre-ctl) decodes of the flags above, checked every cycle
    wire       r_dp  = (st == S_DP);
    wire       r_rd  = (r_dp && ((t < a_Rm) || (a_pre && t >= a_wpre))) || ((st == S_OUT) && rbusy && (rt < nR)) || (st == S_PRE);
    wire       r_wr  = r_dp && (t >= a_wst) && (t < a_wend);
    wire [4:0] r_dk5 = (t < a_Rm) ? t + 5'd2 : t + a_dko;
    wire [9:0] r_ra  = {((st == S_PRE) ? 7'd0 : r_dp ? ((t < a_Rm) ? si[6:0] : si[6:0] + 7'd1) : orow[6:0]),
                        ((st == S_PRE) ? t[2:0] : r_dp ? r_dk5[2:0] : rt[2:0])};
    wire [4:0] r_wk  = t + a_wko;
    wire       r_wnb = si[7] || a_wsel;
    wire       r_cp  = (r_dp || st == S_IN || st == S_TAIL) && (si >= 8'd1) && (t < {1'b0, nC});
    reg        cbad;
    integer    kd;
    always @(posedge i_clk) if (chk_on && !rq_c) begin
        cbad = 1'b0;
        if (so != (10'd1 << st) || se_r != (r_dp && t >= a_se) || se_d != se_r || frd != r_rd || fwr != r_wr || finR != {4{st == S_IN}}) cbad = 1'b1;
        if (r_rd && rdA != r_ra) cbad = 1'b1;
        if (r_wr && (wra != {si[6:0] - 7'd1, r_wk[2:0]})) cbad = 1'b1;
        if (olR != {24{(st == S_OUT) && !cur_vld && nb_full}} || shR != {24{(st == S_OUT) && cur_vld && (rem >= 8'd4)}} ||
            mxR != {24{(st == S_OUT) && cur_vld && (rem < 8'd4) && nb_full}}) cbad = 1'b1;
        if ((in_v && st == S_IN) && rdv_d) cbad = 1'b1;
        if (olR[0] && rdv_d) cbad = 1'b1;
        if (plk != (rdv_d && rdk_d == lastk) || plf != (rdv_d && rdk_d == lastk + 3'd1)) cbad = 1'b1;
        if (st == S_PREP && (pp_wn != w_img - {5'd0, pend} || pp_wl != pp_wn - 8'd1 || pp_nR != nck(w_img) || pp_nC != nck(pp_wn) ||
            {1'b0, pp_lk, 4'd0} + {2'd0, pp_lk, 3'd0} + {4'd0, pp_ll} != {1'b0, pp_wl} || pp_ll >= 8'd24)) cbad = 1'b1;
        for (kd = 0; kd < 24; kd = kd + 1) begin
            if (cpR[kd] != (r_cp && t[2:0] == kd / 3)) cbad = 1'b1;
            if (mxR[kd] && rmR[kd] != rem[1:0]) cbad = 1'b1;
            if (ldR[kd] != (rdv_d && rdk_d == kd / 3)) cbad = 1'b1;
            if (r_wr && (wsR[kd] != (r_wk[2:0] == kd / 3 && r_wnb) || wpR[kd] != (r_wk[2:0] == kd / 3 && !r_wnb))) cbad = 1'b1;
            if (st == S_ARG && armR[kd] != ((ak < lastk) || (ak == lastk && kd <= lastl))) cbad = 1'b1;
            if (q0v && rpz[kd] != ((t[2:0] == lastk) && lm_eq[kd])) cbad = 1'b1;
            if (s2v && (aRm[kd] != (s2k == lastk && lm_eq[kd]) || padm[kd] != (s2k == lastk && lm_gt[kd]))) cbad = 1'b1;
        end
        for (kd = 0; kd < 7; kd = kd + 1) if (fxs[kd] != (rdv_d && rdk_d == kd + 1)) cbad = 1'b1;
        for (kd = 0; kd < 48; kd = kd + 1) begin
            if (inw[kd] != (in_v && st == S_IN && ic * 6 + il == kd)) cbad = 1'b1;
            if (m3R[kd] != (s3v && s3oh[kd / 6])) cbad = 1'b1;
            if (st == S_ARG && maR[kd] != (ak == kd / 6)) cbad = 1'b1;
        end
        for (kd = 0; kd < 56; kd = kd + 1) begin
            if (tsR[kd] != (t[2:0] == kd / 7)) cbad = 1'b1;
            if (mwR[kd] != (qaoh[kd / 7] && !qaz)) cbad = 1'b1;
        end
        if (s2v && aL0 != (s2k != 3'd0)) cbad = 1'b1;
        if (cbad) $display("CTL MISMATCH st %0d t %0d si %0d @%0t", st, t, si, $time);
    end
`endif

    // ------------------------------------------------------------------ slot constants (see slot control)
    always @(posedge i_clk) begin
        if (rq_k) begin
            knx <= 4'd0;
            A_Wn <= 5'd0; A_Wd <= 5'd0; A_Rm <= 5'd0; A_ls <= 1'b0; A_pre <= 1'b0;
            B_Wn <= 5'd0; B_Rm <= 5'd0; B_wst <= 5'd0; B_wend <= 5'd0; B_ls <= 1'b0; B_pre <= 1'b0;
            n_Rm <= 5'd0; n_rot <= 5'd0; n_wst <= 5'd0; n_wend <= 5'd0; n_wpre <= 5'd0; n_se <= 5'd0; n_dko <= 5'd0; n_wko <= 5'd0; n_wsel <= 1'b0; n_pre <= 1'b0;
            a_Rm <= 5'd0; a_rot <= 5'd0; a_wst <= 5'd0; a_wend <= 5'd0; a_wpre <= 5'd0; a_se <= 5'd0; a_dko <= 5'd0; a_wko <= 5'd0; a_wsel <= 1'b0; a_pre <= 1'b0;
        end else begin
            if (dp && t < 5'd2) knx <= div24((pend != 3'd0) ? T[0][7:0] : 8'd255);
            // A: from knx / nR / nC / wrp / si
            A_Wn  <= (wrp && {1'b0, knx} < {1'b0, nC}) ? {1'b0, nC} - {1'b0, knx} : 5'd0;
            A_Wd  <= ({1'b0, knx} + 5'd2 > {1'b0, nR}) ? {1'b0, knx} + 5'd2 - {1'b0, nR} : 5'd0;
            A_Rm  <= (si == 8'd127) ? 5'd0 : {1'b0, nR} - 5'd2;
            A_ls  <= (si == 8'd127);
            A_pre <= (si < 8'd126);
            // B
            B_Wn   <= A_Wn; B_Rm <= A_Rm; B_ls <= A_ls; B_pre <= A_pre;
            B_wst  <= A_Rm + ((!A_ls && A_Wn != 5'd0) ? A_Wd : 5'd0);
            B_wend <= A_Rm + ((!A_ls && A_Wn != 5'd0) ? A_Wd : 5'd0) + A_Wn;
            // C: the schedule of the next slot
            n_Rm   <= B_Rm;
            n_rot  <= B_Rm - 5'd1;
            n_wst  <= B_wst;
            n_wend <= B_wend;
            n_wpre <= (B_Wn == 5'd0) ? B_wend + 5'd1 : B_wend;
            n_se   <= B_ls ? {1'b0, nC} : ((B_Wn == 5'd0) ? B_wend + 5'd1 : B_wend) + 5'd1;
            n_dko  <= 5'd0 - ((B_Wn == 5'd0) ? B_wend + 5'd1 : B_wend);
            n_wko  <= {1'b0, knx} - B_wst;
            n_wsel <= ({1'b0, knx} == B_wst);
            n_pre  <= B_pre;
            if (st == S_PRE) begin          // slot 0: no write-back
                a_Rm <= {1'b0, nR} - 5'd2; a_rot <= {1'b0, nR} - 5'd3; a_wst <= {1'b0, nR} - 5'd2; a_wend <= {1'b0, nR} - 5'd2;
                a_wpre <= {1'b0, nR} - 5'd1; a_se <= {1'b0, nR}; a_dko <= 5'd1 - {1'b0, nR}; a_wko <= 5'd0; a_wsel <= 1'b0; a_pre <= 1'b1;
            end else if (slot_end) begin
                a_Rm <= n_Rm; a_rot <= n_rot; a_wst <= n_wst; a_wend <= n_wend; a_wpre <= n_wpre; a_se <= n_se;
                a_dko <= n_dko; a_wko <= n_wko; a_wsel <= n_wsel; a_pre <= n_pre;
            end
        end
    end

    // ------------------------------------------------------------------ datapath registers
    integer j0;
    reg [8*NL-1:0] tnew;
    reg [NL-1:0]   tle;
    integer        n0;

    always @(posedge i_clk) begin
        for (j0 = 0; j0 < 24; j0 = j0 + 1) begin
            Lr[j0] <= Ln[j0];
            Ur[j0] <= Un[j0];
            Rr[j0] <= Rn[j0];
            dRL[j0] <= absd(Rr[j0], Lr[j0]);
            dUL[j0] <= absd(Ur[j0], Lr[j0]);
            dUR[j0] <= absd(Ur[j0], Rr[j0]);
            s1cu[j0] <= dRL[j0];
            s1cl[j0] <= {1'b0, dRL[j0]} + {1'b0, dUL[j0]};
            s1cr[j0] <= {1'b0, dRL[j0]} + {1'b0, dUR[j0]};
        end
        for (j0 = 0; j0 < 24; j0 = j0 + 1)          // 2 bits per cell, 6 banks
            pd[2*j0 +: 2] <= dir_n[j0];
        for (j0 = 0; j0 < 24; j0 = j0 + 1)
            ar[j0] <= armR[j0] ? mwa[j0] : 16'hFFFF;    // ak is the chunk S_ARG reads this cycle
        for (j0 = 0; j0 < 12; j0 = j0 + 1) begin t1v[j0] <= n1v[j0]; t1i[j0] <= n1i[j0]; end
        for (j0 = 0; j0 < 6; j0 = j0 + 1) begin t2v[j0] <= n2v[j0]; t2i[j0] <= n2i[j0]; end
        for (j0 = 0; j0 < 3; j0 = j0 + 1) begin t3v[j0] <= n3v[j0]; t3i[j0] <= n3i[j0]; end
        for (j0 = 0; j0 < 2; j0 = j0 + 1) begin t4v[j0] <= n4v[j0]; t4i[j0] <= n4i[j0]; end
        t5v <= n5v; t5i <= n5i;
        for (j0 = 0; j0 < 24; j0 = j0 + 1) begin sU_r[j0] <= sU_n[j0]; sL_r[j0] <= sL_n[j0]; sR_r[j0] <= sR_n[j0]; end
        for (j0 = 0; j0 < 25; j0 = j0 + 1) mwr[j0] <= mwn[j0];
        for (j0 = 0; j0 < 24; j0 = j0 + 1) bestr[j0] <= best_n[j0];
        if (s1v) msave <= mwr[23];
        for (j0 = 0; j0 < 192; j0 = j0 + 1) if (m3R[j0 / 4]) M[j0] <= bestr[j0 % 24];
        for (j0 = 0; j0 < 192; j0 = j0 + 1) begin
            nb[j0] <= nb_n[j0];
            if (cpR[j0 / 8]) prv[j0] <= (j0 < 4) ? hd[j0] : nb[j0];   // old row chunk moves to prv as it is consumed
            else if (olR[j0 / 8]) prv[j0] <= nb[j0];                        // no read lands in the load cycle (rbusy restarts after it)
            else if (shR[j0 / 8]) prv[j0] <= prv[(j0 + 4) % 192];
            else if (mxR[j0 / 8])
                case (rmR[j0 / 8])
                    2'd0: prv[j0] <= nb[(j0 + 4) % 192];
                    2'd1: prv[j0] <= nb[(j0 + 3) % 192];
                    2'd2: prv[j0] <= nb[(j0 + 2) % 192];
                    2'd3: prv[j0] <= nb[(j0 + 1) % 192];
                endcase
        end
        if (se_d || isw) begin
            for (j0 = 0; j0 < 4; j0 = j0 + 1) hd[j0] <= nb[j0];
            pl_c <= pl_nn;
        end
        pl_n <= pl_nn;
        for (j0 = 0; j0 < 128; j0 = j0 + 1)
            if (tupR[j0 / 2])      T[j0] <= (j0 == 0) ? tnew : T[(j0 + 127) % 128];
            else if (rotR[j0 / 2]) T[j0] <= T[(j0 + 1) % 128];
    end

    // insert the new seam (column bcol of the row leaving T[127]) into the sorted thresholds
    always @* begin
        for (n0 = 0; n0 < NL; n0 = n0 + 1) tle[n0] = (ti[n0] <= bcol);
        for (n0 = 0; n0 < NL; n0 = n0 + 1)
            if (tle[n0])                         tnew[8*n0 +: 8] = ti[n0];
            else if (n0 == 0 || tle[n0 - 1])     tnew[8*n0 +: 8] = bcol;
            else                                 tnew[8*n0 +: 8] = ti[n0 - 1] - 8'd1;
    end

`ifdef SCE_DBG
    integer dq;
    always @(posedge i_clk) begin
        if (st == S_ARG && ak == 3'd0 && p == 6'd0) begin
            $write("MROW"); for (dq = 0; dq < 188; dq = dq + 1) $write(" %0d", M[dq]); $write("\n");
        end
        if (slot_end && si == 8'd2 && p == 6'd0) begin
            $write("CUR1"); for (dq = 0; dq < 188; dq = dq + 1) $write(" %0d", nb[dq]); $write("\n");
            $write("PRV0"); for (dq = 0; dq < 188; dq = dq + 1) $write(" %0d", prv[dq]); $write("\n");
        end
        if (s2v && s2row == 7'd1 && p == 6'd0) begin
            $write("M1K%0d", s2k); for (dq = 0; dq < 24; dq = dq + 1) $write(" %0d/%0d", best_n[dq], dir_n[dq]); $write("\n");
        end
    end
`endif
endmodule
