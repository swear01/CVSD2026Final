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
    reg         tup;            // rotate T this cycle with the column in bcol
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
    reg  [3:0]  dn;             // drain counter for the argmin pipeline
    localparam  DN = 4'd9;      // last S_DRN cycle: the merged argmin (bc/bl/bcol) is registered at its end
    reg  [2:0]  bc;
    reg  [23:0] bl;            // one-hot lane inside chunk bc
    reg  [7:0]  bcol;
    reg         iss;            // backtrace: still issuing pointer reads
    reg  [6:0]  ra;             // next row to issue (always in chunk bc until a decode crosses a chunk boundary)
    reg         tv0, tv1, tv2;  // tags of the three pointer-read stages (address reg / SRAM Q / pqr)
    reg  [6:0]  tr0, tr1, tr2;
    reg         rdv_p1, rdv_p2, rdv_d;          // read issued 3 cycles ago (pin flop, SRAM, iqr)
    reg  [2:0]  rdk_p1, rdk_p2, rdk_d;
    reg         q0v, qbv, qav, s1v, s2v, s3v;
    reg  [2:0]  q0k, qbk, qak, s1k, s2k;
    reg  [6:0]  q0row, qbrow, qarow, s1row, s2row, s3row;
    reg  [9:0]  pa_r;           // pointer SRAM pins, all registered
    reg         pcen_r, pwen_r;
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

    assign o_in_ready  = (st == S_IN);
    assign o_out_data  = od;
    assign o_out_valid = ov;

    // ------------------------------------------------------------------ slot control
    wire        dp        = (st == S_DP);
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
    wire        slot_end  = dp && (t >= a_se);
    wire        pre_ph    = (st == S_PRE);
    wire        pre_rd    = a_pre && (t >= a_wpre);
    wire        dp_rd     = dp && ((t < a_Rm) || pre_rd);
    wire        dp_wr     = dp && (t >= a_wst) && (t < a_wend);
    reg  [2:0]  wk;                          // write chunk (t + a_wko) mod 8, registered from the next-state shadow
    reg  [7:0]  wkoh;                        // its one-hot
    reg         wnb;                         // write data from nb (last slot or a_wsel)
    wire        in_ph     = (st == S_IN) || (st == S_TAIL);
    wire        c1        = (dp || in_ph) && (si >= 8'd2) && (t < {1'b0, nC});
    wire        out_rd    = (st == S_OUT) && rbusy && (rt < nR);
    wire        img_rd    = dp_rd | out_rd | pre_ph;
    wire [4:0]  dk5       = (t < a_Rm) ? t + 5'd2 : t + a_dko;
    wire [2:0]  rd_k      = pre_ph ? t[2:0] : dp ? dk5[2:0] : rt[2:0];
    wire [6:0]  rd_row    = pre_ph ? 7'd0 : dp ? ((t < a_Rm) ? si[6:0] : si[6:0] + 7'd1) : orow[6:0];
    wire [9:0]  rd_addr   = {rd_row, rd_k};
    reg  [7:0]  th [0:NL-1];                // thresholds of the row being read, 255 = unused
    reg  [7:0]  ti [0:NL-1];                // thresholds of the row being backtraced (before the new seam)
    integer     ti0;
    always @* for (ti0 = 0; ti0 < NL; ti0 = ti0 + 1) begin
        th[ti0] = (ti0 < pend) ? T[0][8*ti0 +: 8]   : 8'd255;
        ti[ti0] = (ti0 < pins) ? T[127][8*ti0 +: 8] : 8'd255;
    end
    wire        out_rowend = (st == S_OUT) && rbusy && (rt == nR);

    reg         out_load, out_sh4, out_mix;  // registered from the next-state shadow: (st == S_OUT) && !cur_vld && nb_full, ...
    reg  [7:0]  cpsel;                       // cp_en && chunk t
    reg         rot_r;                       // T rotates down this cycle (not tup)

    wire [7:0]  wn_prep   = w_img - {5'd0, pend};
    wire [7:0]  wl_prep   = wn_prep - 8'd1;
    wire [3:0]  lk_prep   = div24(wl_prep);
    wire [7:0]  ll_prep   = wl_prep - {lk_prep, 4'd0} - {1'b0, lk_prep, 3'd0};

    // ------------------------------------------------------------------ image SRAM
    wire [191:0] iq;
    reg  [191:0] idat_c, wdat;              // the SRAM pins are flops (idat/icen/iwen/ia), Q is registered into iqr: 2 cycles more read latency
    reg  [23:0]  icen_c;
    reg          iwen_c;
    reg  [9:0]   ia_c;
    reg  [191:0] idat, iqr;
    reg  [23:0]  icen;
    reg          iwen;
    reg  [9:0]   ia;
    integer a0, a1, b0;

    always @* begin                         // write-back data: chunk wk of row si-1 (still in nb in the last slot)
        wdat = 192'd0;
        for (a0 = 0; a0 < 8; a0 = a0 + 1)
            if (wkoh[a0])
                for (a1 = 0; a1 < 24; a1 = a1 + 1) wdat[8*a1 +: 8] = wnb ? nb[24*a0 + a1] : prv[24*a0 + a1];
    end

    always @* begin
        icen_c = {24{1'b1}};
        iwen_c = 1'b1;
        ia_c   = rd_addr;
        idat_c = wdat;
        if (st == S_IN) begin
            iwen_c = 1'b0;
            ia_c   = {ir, ic};
            for (b0 = 0; b0 < 24; b0 = b0 + 1) begin
                icen_c[b0] = !(in_v && (b0 / 4 == il));
                idat_c[8*b0 +: 8] = in_d[31 - 8*(b0 % 4) -: 8];
            end
        end else if (img_rd) begin
            icen_c = 24'd0;
        end else if (dp_wr) begin
            icen_c = 24'd0;
            iwen_c = 1'b0;
            ia_c   = {si[6:0] - 7'd1, wk};
        end
    end

    always @(posedge i_clk) begin
        icen <= icen_c;
        iwen <= iwen_c;
        ia   <= ia_c;
        idat <= idat_c;
        iqr  <= iq;
    end

    genvar g;
    generate
        for (g = 0; g < 24; g = g + 1) begin : G_IMG
            sram_1024x8_t13 u_img (.Q(iq[8*g +: 8]), .CLK(i_clk), .CEN(icen[g]), .WEN(iwen), .A(ia), .D(idat[8*g +: 8]));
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
    integer r0;

    wire        bt     = (st == S_BT);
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
        pa_r   <= bt ? {row_i, chk_i} : {s2row, s2k};
        pcen_r <= bt ? !issue : !s2v;
        pwen_r <= bt ? 1'b1   : !s2v;
    end

    generate
        for (g = 0; g < 6; g = g + 1) begin : G_PTR
            sram_1024x8_t13 u_ptr (.Q(pq[8*g +: 8]), .CLK(i_clk), .CEN(pcen_r), .WEN(pwen_r), .A(pa_r), .D(pd[8*g +: 8]));
        end
    endgenerate

    // ------------------------------------------------------------------ DP stage 0: mux + absolute differences (stage 1, the cost sums, is in the register block)
    reg  [7:0] cw [0:25];                   // row[24k-1 .. 24k+24]
    reg  [7:0] pw [0:23];
    reg  [7:0] Ln [0:23], Un [0:23], Rn [0:23];    // stage 0: the three neighbours, registered raw (the abs diffs + sums are stage 1)
    reg  [7:0] Lr [0:23], Ur [0:23], Rr [0:23];
    reg  [7:0] Lp, Rp, Up;
    function [7:0] absn; input [8:0] d; absn = (d[7:0] ^ {8{d[8]}}) + {7'd0, d[8]}; endfunction   // |d| of a 9-bit two's complement diff
    integer e0, e1;

    always @* begin
        for (e1 = 0; e1 < 26; e1 = e1 + 1) cw[e1] = 8'd0;
        for (e1 = 0; e1 < 24; e1 = e1 + 1) pw[e1] = 8'd0;
        for (e0 = 0; e0 < 8; e0 = e0 + 1)
            if (t[2:0] == e0) begin
                if (e0 == 0) begin
                    cw[0] = pl_c;
                    for (e1 = 1; e1 < 5; e1 = e1 + 1) cw[e1] = hd[e1 - 1];
                    for (e1 = 5; e1 < 25; e1 = e1 + 1) cw[e1] = nb[e1 - 1];
                end else begin
                    for (e1 = 0; e1 < 25; e1 = e1 + 1) cw[e1] = nb[24*e0 + e1 - 1];
                end
                cw[25] = (e0 == 7) ? hd[0] : nb[24*e0 + 24];
                for (e1 = 0; e1 < 24; e1 = e1 + 1) pw[e1] = prv[24*e0 + e1];
            end
        for (e1 = 0; e1 < 24; e1 = e1 + 1) begin
            Lp = cw[e1];
            Up = pw[e1];
            Rp = (t[2:0] == lastk && lm_eq[e1]) ? hd[0] : cw[e1 + 2];
            Ln[e1] = Lp; Un[e1] = Up; Rn[e1] = Rp;
        end
    end

    // ------------------------------------------------------------------ DP stage 2a: M neighbours (mux, registered) + cost sums
    // pipeline: t cw mux -> q0 (Lr/Ur/Rr) -> qb (signed diffs) -> qa (abs diffs; M mux of chunk k) -> s1 (cost sums s1c*, mwr)
    //   -> s2 (M sums + compare flags) -> s3 (best; M write)
    // M loop: chunk k of row i is read at qa and written at s3 (3 cycles later); row i+1 reads it at qa one slot later, so a slot must be
    // >= 3 + 2 cycles (chunk k+1 lane 0 is read by chunk k). Slots are >= nR + 1 >= 8 cycles (width >= 188 - 32 = 156 -> nR >= 7).
    // The compares do not wait for the sums: sL < sU  <=>  mL + dUL - mU < 0,  sR < sU  <=>  mR + dUR - mU < 0,
    // sR < sL  <=>  mR - mL + (dUR - dUL) < 0 (cl = cu + dUL, cr = cu + dUR), each a sign-only 3-operand sum next to the adders.
    reg  [15:0] mwr [0:24];                 // M[24k .. 24k+24] (zero for row 1), k = s1k, registered; in S_ARG: chunk akd, padding 0xFFFF
    reg  [15:0] sU_n [0:23], sL_n [0:23], sR_n [0:23];
    reg  [15:0] sU_r [0:23], sL_r [0:23], sR_r [0:23];  // s2
    reg  [23:0] cLU, cRL, cRU;                           // s2: sL < sU, sR < sL, sR < sU
    reg         s2first, s2last;                         // s2 chunk is 0 / lastk
    reg  [7:0]  s1ul [0:23], s1ur [0:23];                // s1: dUL, dUR
    reg  [8:0]  s1e  [0:23];                             // s1: dUR - dUL
    reg  [17:0] tLU, tRU, tRL;
    reg  [15:0] mwn [0:24];
    reg  [7:0]  qaoh, s1oh, s2oh, s3oh;      // one-hot chunk index at qa (0 for row 1: row 0 has M = 0) / s1 / s2 / s3 (0 if not valid)
    reg  [23:0] amask;                       // argmin read: padding lanes of chunk lastk read as 0xFFFF
    reg  [8:0]  dRL9 [0:23], dUL9 [0:23], dUR9 [0:23];  // qb: R-L, U-L, U-R (two's complement)
    reg  [7:0]  dRL [0:23], dUL [0:23], dUR [0:23];
    integer f0, f1, h;

    always @* begin
        for (f1 = 0; f1 < 25; f1 = f1 + 1) mwn[f1] = 16'd0;
        for (f0 = 0; f0 < 8; f0 = f0 + 1)
            for (f1 = 0; f1 < 25; f1 = f1 + 1)
                if (qaoh[f0] && (f0 < 7 || f1 < 24)) mwn[f1] = mwn[f1] | M[(24*f0 + f1) % 192];
        for (f1 = 0; f1 < 24; f1 = f1 + 1) if (amask[f1]) mwn[f1] = 16'hFFFF;
        for (h = 0; h < 24; h = h + 1) begin
            sU_n[h] = mwr[h] + s1cu[h];
            sL_n[h] = ((h == 0) ? msave : mwr[h - 1]) + s1cl[h];
            sR_n[h] = mwr[h + 1] + s1cr[h];
        end
    end

    // ------------------------------------------------------------------ DP stage 2b: min / direction (s2), M write (s3)
    reg  [15:0] best_n [0:23], bestr [0:23];
    reg  [1:0]  dir_n  [0:23];
    integer g2;

    reg ltl, ltr, aL, aR;
    always @* begin                         // min(U, L, R), ties U, L, R, from the registered compares
        for (g2 = 0; g2 < 24; g2 = g2 + 1) begin
            aL  = !(s2first && g2 == 0);
            aR  = !(s2last && lm_eq[g2]);
            ltl = aL && cLU[g2];
            ltr = aR && (ltl ? cRL[g2] : cRU[g2]);
            best_n[g2] = ltr ? sR_r[g2] : ltl ? sL_r[g2] : sU_r[g2];
            dir_n[g2]  = ltr ? 2'd2 : ltl ? 2'd1 : 2'd0;
            if (s2last && lm_gt[g2]) dir_n[g2] = 2'd0;       // padding lanes (X from the unwritten SRAM cells) (kept: written as defined 0)
        end
    end

    // argmin over the bottom row (leftmost minimum). S_ARG reads chunk ak through the DP M mux one cycle later (the DP's last read is
    // in the cycle after S_ARG starts); per chunk: mwr -> f4 (pairwise compares in 6 groups of 4) -> w (group winners) -> f6 (pairwise
    // compares of the 6) -> y (chunk winner). Chunk winners alternate between two running minima (even / odd chunks: compare one
    // cycle, update the next), merged in S_DRN (equal values: lower chunk wins).
    reg  [6:0]  avp;                         // S_ARG read tag: avp[i] = chunk akp[i] is i+1 cycles after its S_ARG cycle
    reg  [2:0]  akp [0:6];
    reg  [5:0]  f4 [0:5];                    // 01 02 03 12 13 23: later lane strictly less
    reg  [15:0] v1 [0:23];
    reg  [15:0] w4 [0:5];    reg [4:0] w4i [0:5];
    reg  [14:0] f6;                          // pairs (i < j) of w4, row-major
    reg  [15:0] w6 [0:5];    reg [4:0] w6i [0:5];
    reg  [15:0] yv;          reg [4:0] yi;
    reg  [15:0] ycv;         reg [4:0] yci;  reg [2:0] yck;  reg [7:0] ycc;
    reg         fE, fO, gE, gO;
    reg  [15:0] bE, bO;      reg [4:0] iE, iO;  reg [2:0] kE, kO;  reg [7:0] cE, cO;
    reg         mlt, meq, mkl;
    reg  [3:0]  wsel [0:5];
    reg  [5:0]  ysel;
    reg  [15:0] w4n [0:5];   reg [4:0] w4in [0:5];
    reg  [15:0] yvn;         reg [4:0] yin;
    integer q0, q1, q2;

    function integer fidx; input integer i, j; fidx = 5*i - (i*(i-1))/2 + j - i - 1; endfunction   // index of pair (i<j) of 6

    always @* begin
        for (q0 = 0; q0 < 6; q0 = q0 + 1) begin   // lane i of the group wins: less than every earlier lane, <= every later one
            wsel[q0][0] = !f4[q0][0] && !f4[q0][1] && !f4[q0][2];
            wsel[q0][1] =  f4[q0][0] && !f4[q0][3] && !f4[q0][4];
            wsel[q0][2] =  f4[q0][1] &&  f4[q0][3] && !f4[q0][5];
            wsel[q0][3] =  f4[q0][2] &&  f4[q0][4] &&  f4[q0][5];
            w4n[q0] = 16'd0; w4in[q0] = 5'd0;
            for (q1 = 0; q1 < 4; q1 = q1 + 1)
                if (wsel[q0][q1]) begin w4n[q0] = w4n[q0] | v1[4*q0 + q1]; w4in[q0] = w4in[q0] | (4*q0 + q1); end
        end
        for (q0 = 0; q0 < 6; q0 = q0 + 1) begin
            ysel[q0] = 1'b1;
            for (q1 = 0; q1 < 6; q1 = q1 + 1)
                if (q1 < q0)      ysel[q0] = ysel[q0] &&  f6[fidx(q1, q0)];
                else if (q1 > q0) ysel[q0] = ysel[q0] && !f6[fidx(q0, q1)];
        end
        yvn = 16'd0; yin = 5'd0;
        for (q0 = 0; q0 < 6; q0 = q0 + 1) if (ysel[q0]) begin yvn = yvn | w6[q0]; yin = yin | w6i[q0]; end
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
    integer c1i;
    always @* begin
        for (c1i = 0; c1i < 192; c1i = c1i + 1) begin
            nb_n[c1i] = nb[c1i];
            if (in_v && st == S_IN) begin
                if (c1i / 24 == ic && (c1i % 24) / 4 == il) nb_n[c1i] = in_d[31 - 8*(c1i % 4) -: 8];
            end else if (rdv_d) begin
                if (c1i / 24 == rdk_d) nb_n[c1i] = cq[c1i % 24];
                else if (c1i % 24 >= 24 - NL && c1i / 24 + 1 == rdk_d && fixv[c1i % 24 - (24 - NL)]) nb_n[c1i] = fixq[c1i % 24 - (24 - NL)];
            end
        end
    end

    // last pixel of the row being filled (lane lastl of chunk lastk, or the patched lane when it comes from the next chunk)
    // Same result as cq[lastl] / fixq[lastl - (24 - NL)], selected ahead of iqr: that lane is stored lane lastl + c with
    // c = #{thq <= lastj} (chunk lastk; clipped to lane 23 like cq), or lane lastl + c - 24 of chunk lastk + 1 when that is >= 0.
    wire        cp_en = (dp || in_ph) && (si >= 8'd1) && (t < {1'b0, nC});
    reg  [1:0]  plc;                         // issue + 2: #{thq <= lastj}
    reg  [23:0] plA [0:NL], plB [0:NL];      // lane one-hots for lastl + k (clipped to 23) / lastl + k - 24 (0 if negative)
    reg  [23:0] plsel;                       // issue + 3 (iqr valid): one-hot lane of iqr that holds the last pixel, 0 = keep
    reg         plen;
    integer     pk0, pk1;
    always @(posedge i_clk) begin
        for (pk0 = 0; pk0 <= NL; pk0 = pk0 + 1)
            for (pk1 = 0; pk1 < 24; pk1 = pk1 + 1) begin
                plA[pk0][pk1] <= (pk1 == 23) ? (lastl + pk0 >= 23) : (lastl + pk0 == pk1);
                plB[pk0][pk1] <= (lastl + pk0 == pk1 + 24);
            end
        plc <= (thq[0] <= lastj) + (thq[1] <= lastj) + (thq[2] <= lastj);
        plsel <= (rdv_p2 && rdk_p2 == lastk) ? plA[plc] :
                 (rdv_p2 && rdk_p2 == lastk + 3'd1 && rdk_p2 != 3'd0) ? plB[plc] : 24'd0;
        plen  <= rdv_p2 && (rdk_p2 == lastk || (rdk_p2 == lastk + 3'd1 && rdk_p2 != 3'd0 && lastl + plc >= 24));
    end
    reg  [7:0]  pl_sel, pl_nn;
    integer     pk2;
    always @* begin
        pl_sel = 8'd0;
        for (pk2 = 0; pk2 < 24; pk2 = pk2 + 1) if (plsel[pk2]) pl_sel = pl_sel | iqr[8*pk2 +: 8];
        pl_nn = (st == S_IN && in_v && ic == 3'd7 && il == 3'd4) ? in_d[7:0] : plen ? pl_sel : pl_n;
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
        if (i_rst) begin p <= 6'd0; dn <= 4'd0; end
        else begin
            if (st == S_ARG && ak == lastk) dn <= 4'd0;
            else if (st == S_DRN) dn <= dn + 4'd1;
            if (bt_done) p <= p + 6'd1;
        end
    end

    // registered reset copies (i_rst arrives late: input delay 1.0); the async p/dn block keeps i_rst
    reg rq_c, rq_s, rq_k;
    integer jc;
    always @(posedge i_clk) begin rq_c <= i_rst; rq_s <= i_rst; rq_k <= i_rst; end

    // ------------------------------------------------------------------ control
    always @(posedge i_clk) begin
        if (rq_c) begin
            st <= S_IN; nseam <= 8'd0;
            ir <= 7'd0; ic <= 3'd0; il <= 3'd0;
            w_img <= 8'd188; pend <= 3'd0; pins <= 3'd0; wrp <= 1'b0; tup <= 1'b0; iss <= 1'b0; ra <= 7'd0;
            tv0 <= 1'b0; tv1 <= 1'b0; tv2 <= 1'b0;
            si <= 8'd0; t <= 5'd8; isw <= 1'b0;
            wdp <= 8'd188; lastj <= 8'd187; nR <= 4'd8; nC <= 4'd8; lastk <= 3'd7; lastl <= 5'd19;
            orow <= 8'd0; rbusy <= 1'b0; rt <= 4'd0; nb_full <= 1'b0; cur_vld <= 1'b0; rem <= 8'd0;
            ak <= 3'd0; bE <= 16'hFFFF; bO <= 16'hFFFF; avp <= 7'd0;
            rdv_p1 <= 1'b0; rdv_p2 <= 1'b0; rdv_d <= 1'b0; q0v <= 1'b0; qbv <= 1'b0; qav <= 1'b0; s1v <= 1'b0; s2v <= 1'b0; s3v <= 1'b0; ov <= 1'b0; in_v <= 1'b0;
        end else begin
            rdv_p1 <= img_rd; rdv_p2 <= rdv_p1; rdv_d <= rdv_p2;
            rdk_p1 <= rd_k;   rdk_p2 <= rdk_p1;   rdk_d <= rdk_p2;
            q0v   <= c1;
            q0k   <= t[2:0];
            q0row <= si[6:0] - 7'd1;
            qbv   <= q0v;
            qbk   <= q0k;
            qbrow <= q0row;
            qav   <= qbv;
            qak   <= qbk;
            qarow <= qbrow;
            qaoh  <= avp[0] ? (8'd1 << akp[0]) : (qbrow == 7'd1) ? 8'd0 : (8'd1 << qbk);
            for (jc = 0; jc < 24; jc = jc + 1) amask[jc] <= avp[0] && akp[0] == lastk && lm_gt[jc];
            s1v   <= qav;
            s1k   <= qak;
            s1row <= qarow;
            s1oh  <= 8'd1 << qak;
            s2v   <= s1v;
            s2k   <= s1k;
            s2oh  <= s1oh;
            s2row <= s1row;
            s2first <= (s1k == 3'd0);
            s2last  <= (s1k == lastk);
            s3v   <= s2v;
            s3row <= s2row;
            s3oh  <= s2v ? s2oh : 8'd0;
            tv0   <= issue;
            tr0   <= row_i;
            tv1   <= tv0 && !flush;
            tr1   <= tr0;
            tv2   <= tv1 && !flush;
            tr2   <= tr1;
            if (issue) begin ra <= row_i - 7'd1; iss <= (row_i != 7'd1); end
            tup   <= (st == S_DRN && dn == DN) || dec;
            avp   <= {avp[5:0], st == S_ARG};
            akp[0] <= ak; for (jc = 1; jc < 7; jc = jc + 1) akp[jc] <= akp[jc - 1];
            // running minima of the chunk winners (even / odd chunks), see argmin
            if (gE && fE) begin bE <= ycv; iE <= yci; kE <= yck; cE <= ycc; end
            if (gO && fO) begin bO <= ycv; iO <= yci; kO <= yck; cO <= ycc; end
            if (st == S_DRN) begin
                bc   <= (mlt || (meq && mkl)) ? kO : kE;
                bl   <= 24'd1 << ((mlt || (meq && mkl)) ? iO : iE);
                bcol <= (mlt || (meq && mkl)) ? cO : cE;
            end
            ov    <= 1'b0;
            in_v  <= i_in_valid && (st == S_IN);
            in_d  <= i_in_data;
            isw   <= (st == S_IN) && in_v && ic == 3'd7 && il == 3'd4;
            case (st)
                S_IN: begin
                    nseam <= i_seam_num;
                    if (in_v) begin
                        if (ic == 3'd7 && il == 3'd4) begin
                            ic <= 3'd0; il <= 3'd0; ir <= ir + 7'd1;
                            if (ir == 7'd127) st <= S_TAIL;
                        end else if (il == 3'd5) begin
                            il <= 3'd0; ic <= ic + 3'd1;
                        end else il <= il + 3'd1;
                    end
                end
                S_TAIL: if (t == {1'b0, nC} && s1v) begin st <= S_ARG; ak <= 3'd0; bE <= 16'hFFFF; bO <= 16'hFFFF; end
                S_PREP: begin
                    wdp   <= wn_prep;
                    lastj <= wl_prep;
                    nR    <= nck(w_img);
                    nC    <= nck(wn_prep);
                    lastk <= lk_prep[2:0];
                    lastl <= ll_prep[4:0];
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
                        if (last_slot) begin st <= S_ARG; ak <= 3'd0; bE <= 16'hFFFF; bO <= 16'hFFFF; end
                    end
                end
                S_ARG: begin
                    pins <= wrp ? 3'd0 : pend;
                    ak <= ak + 3'd1;
                    if (ak == lastk) st <= S_DRN;
                end
                S_DRN: begin
                    if (dn == DN) begin st <= S_BT; iss <= 1'b1; ra <= 7'd127; end
                end
                S_BT: begin
                    if (dec) begin bc <= nc; bl <= bl_n; bcol <= ncol; end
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
                        ov <= 1'b1; od <= {prv[0], prv[1], prv[2], prv[3]}; rem <= rem - 8'd4;
                    end else if (nb_full) begin
                        ov <= 1'b1; od <= mixw; rem <= wdp - (8'd4 - rem); nb_full <= 1'b0;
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

    // ------------------------------------------------------------------ next-state shadow
    // The control block above stays as the reference. This block recomputes its next st / t / si / nb_full / cur_vld / rem / rbusy / rt
    // (SCE_DBG checks the two agree) so the wide-fanout selects (prv, idat, T) can be flops instead of decodes of st / t.
    reg  [3:0]  st_n;   reg [4:0] t_n;   reg [7:0] si_n;   reg nbf_n, cv_n, rb_n;   reg [7:0] rem_n;   reg [3:0] rt_n, nC_n;
    reg  [4:0]  a_rot_n, a_wko_n;   reg a_wsel_n;
    always @* begin
        st_n = st; t_n = t; si_n = si; nbf_n = nb_full; cv_n = cur_vld; rem_n = rem; rb_n = rbusy; rt_n = rt; nC_n = nC;
        case (st)
            S_IN:   if (in_v && ic == 3'd7 && il == 3'd4 && ir == 7'd127) st_n = S_TAIL;
            S_TAIL: if (t == {1'b0, nC} && s1v) st_n = S_ARG;
            S_PREP: begin
                si_n = 8'd0; t_n = 5'd0; rb_n = 1'b0; rt_n = 4'd0; nbf_n = 1'b0; cv_n = 1'b0; rem_n = 8'd0; nC_n = nck(wn_prep);
                st_n = ({2'd0, p} == nseam) ? S_OUT : S_PRE;
            end
            S_PRE:  begin t_n = (t == 5'd1) ? 5'd0 : t + 5'd1; if (t == 5'd1) st_n = S_DP; end
            S_DP:   begin t_n = slot_end ? 5'd0 : t + 5'd1; if (slot_end) begin si_n = si + 8'd1; if (last_slot) st_n = S_ARG; end end
            S_ARG:  if (ak == lastk) st_n = S_DRN;
            S_DRN:  if (dn == DN) st_n = S_BT;
            S_BT:   if (bt_done) st_n = S_PREP;
            S_OUT: begin
                if (!rbusy && !nb_full && orow != 8'd128) begin rb_n = 1'b1; rt_n = 4'd0; end
                else if (rbusy) begin
                    rt_n = rt + 4'd1;
                    if (rt == nR + 4'd2) begin rb_n = 1'b0; nbf_n = 1'b1; end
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
        a_rot_n  = (st == S_PRE) ? {1'b0, nR} - 5'd3 : slot_end ? n_rot : a_rot;
        a_wko_n  = (st == S_PRE) ? 5'd0 : slot_end ? n_wko : a_wko;
        a_wsel_n = (st == S_PRE) ? 1'b0 : slot_end ? n_wsel : a_wsel;
    end
    wire [4:0] wk_n = t_n + a_wko_n;
    wire       cp_n = ((st_n == S_DP) || (st_n == S_IN) || (st_n == S_TAIL)) && (si_n >= 8'd1) && (t_n < {1'b0, nC_n});
    always @(posedge i_clk) begin
        if (rq_s) begin
            wk <= 3'd0; wkoh <= 8'd1; wnb <= 1'b0; out_load <= 1'b0; out_sh4 <= 1'b0; out_mix <= 1'b0; cpsel <= 8'd0; rot_r <= 1'b0;
        end else begin
            wk      <= wk_n[2:0];
            wkoh    <= 8'd1 << wk_n[2:0];
            wnb     <= si_n[7] || a_wsel_n;
            out_load <= (st_n == S_OUT) && !cv_n && nbf_n;
            out_sh4  <= (st_n == S_OUT) && cv_n && (rem_n >= 8'd4);
            out_mix  <= (st_n == S_OUT) && cv_n && (rem_n < 8'd4) && nbf_n;
            cpsel   <= cp_n ? (8'd1 << t_n[2:0]) : 8'd0;
            rot_r   <= ((st_n == S_DP) && !si_n[7] && (t_n == a_rot_n)) || ((st_n == S_OUT) && rb_n && (rt_n == nR));
        end
    end
`ifdef SCE_DBG
    reg [3:0] st_c; reg [4:0] t_c; reg [7:0] si_c; reg nbf_c, cv_c, rb_c; reg [7:0] rem_c; reg [3:0] rt_c; reg chk_on;
    always @(posedge i_clk) begin
        st_c <= st_n; t_c <= t_n; si_c <= si_n; nbf_c <= nbf_n; cv_c <= cv_n; rb_c <= rb_n; rem_c <= rem_n; rt_c <= rt_n; chk_on <= !rq_c;
        if (chk_on && !rq_c && (st != st_c || t != t_c || si != si_c || nb_full != nbf_c || cur_vld != cv_c || rbusy != rb_c || rem != rem_c || rt != rt_c))
            $display("SHADOW MISMATCH st %0d/%0d t %0d/%0d si %0d/%0d nbf %b/%b cv %b/%b rb %b/%b rem %0d/%0d rt %0d/%0d @%0t", st, st_c, t, t_c, si, si_c, nb_full, nbf_c, cur_vld, cv_c, rbusy, rb_c, rem, rem_c, rt, rt_c, $time);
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
    integer j0, j1;
    reg [8*NL-1:0] tnew;
    reg [NL-1:0]   tle;
    integer        n0;

    always @(posedge i_clk) begin
        for (j0 = 0; j0 < 24; j0 = j0 + 1) begin
            Lr[j0] <= Ln[j0];
            Ur[j0] <= Un[j0];
            Rr[j0] <= Rn[j0];
            dRL9[j0] <= {1'b0, Rr[j0]} - {1'b0, Lr[j0]};
            dUL9[j0] <= {1'b0, Ur[j0]} - {1'b0, Lr[j0]};
            dUR9[j0] <= {1'b0, Ur[j0]} - {1'b0, Rr[j0]};
            dRL[j0] <= absn(dRL9[j0]);
            dUL[j0] <= absn(dUL9[j0]);
            dUR[j0] <= absn(dUR9[j0]);
            s1cu[j0] <= dRL[j0];
            s1cl[j0] <= {1'b0, dRL[j0]} + {1'b0, dUL[j0]};
            s1cr[j0] <= {1'b0, dRL[j0]} + {1'b0, dUR[j0]};
            s1ul[j0] <= dUL[j0];
            s1ur[j0] <= dUR[j0];
            s1e[j0]  <= {1'b0, dUR[j0]} - {1'b0, dUL[j0]};
        end
        for (j0 = 0; j0 < 24; j0 = j0 + 1)          // 2 bits per cell, 6 banks
            pd[2*j0 +: 2] <= dir_n[j0];
        // argmin stages (see argmin)
        for (j0 = 0; j0 < 6; j0 = j0 + 1) begin
            f4[j0] <= {mwr[4*j0 + 3] < mwr[4*j0 + 2], mwr[4*j0 + 3] < mwr[4*j0 + 1], mwr[4*j0 + 2] < mwr[4*j0 + 1],
                       mwr[4*j0 + 3] < mwr[4*j0],     mwr[4*j0 + 2] < mwr[4*j0],     mwr[4*j0 + 1] < mwr[4*j0]};
            w4[j0] <= w4n[j0]; w4i[j0] <= w4in[j0];
            w6[j0] <= w4[j0];  w6i[j0] <= w4i[j0];
        end
        for (j0 = 0; j0 < 24; j0 = j0 + 1) v1[j0] <= mwr[j0];
        for (j0 = 0; j0 < 6; j0 = j0 + 1)
            for (j1 = j0 + 1; j1 < 6; j1 = j1 + 1) f6[fidx(j0, j1)] <= w4[j1] < w4[j0];
        yv <= yvn; yi <= yin;
        ycv <= yv; yci <= yi; yck <= akp[6]; ycc <= {akp[6], 4'd0} + {1'b0, akp[6], 3'd0} + {3'd0, yi};
        fE <= yv < bE; fO <= yv < bO;
        gE <= avp[6] && !akp[6][0]; gO <= avp[6] && akp[6][0];
        mlt <= bO < bE; meq <= bO == bE; mkl <= kO < kE;
        for (j0 = 0; j0 < 24; j0 = j0 + 1) begin sU_r[j0] <= sU_n[j0]; sL_r[j0] <= sL_n[j0]; sR_r[j0] <= sR_n[j0]; end
        for (j0 = 0; j0 < 24; j0 = j0 + 1) begin
            tLU = {2'd0, (j0 == 0) ? msave : mwr[j0 - 1]} + {10'd0, s1ul[j0]} - {2'd0, mwr[j0]};
            tRU = {2'd0, mwr[j0 + 1]} + {10'd0, s1ur[j0]} - {2'd0, mwr[j0]};
            tRL = {2'd0, mwr[j0 + 1]} - {2'd0, (j0 == 0) ? msave : mwr[j0 - 1]} + {{9{s1e[j0][8]}}, s1e[j0]};
            cLU[j0] <= tLU[17]; cRU[j0] <= tRU[17]; cRL[j0] <= tRL[17];
        end
        for (j0 = 0; j0 < 25; j0 = j0 + 1) mwr[j0] <= mwn[j0];
        for (j0 = 0; j0 < 24; j0 = j0 + 1) bestr[j0] <= best_n[j0];
        if (s1v) msave <= mwr[23];
        for (j0 = 0; j0 < 192; j0 = j0 + 1) if (s3oh[j0 / 24]) M[j0] <= bestr[j0 % 24];
        for (j0 = 0; j0 < 192; j0 = j0 + 1) begin
            nb[j0] <= nb_n[j0];
            if (cpsel[j0 / 24]) prv[j0] <= (j0 < 4) ? hd[j0] : nb[j0];   // old row chunk moves to prv as it is consumed
            else if (out_load) prv[j0] <= nb_n[j0];
            else if (out_sh4) prv[j0] <= prv[(j0 + 4) % 192];
            else if (out_mix)
                case (rem[1:0])
                    2'd0: prv[j0] <= nb[(j0 + 4) % 192];
                    2'd1: prv[j0] <= nb[(j0 + 3) % 192];
                    2'd2: prv[j0] <= nb[(j0 + 2) % 192];
                    2'd3: prv[j0] <= nb[(j0 + 1) % 192];
                endcase
        end
        if (slot_end || isw) begin
            for (j0 = 0; j0 < 4; j0 = j0 + 1) hd[j0] <= nb[j0];
            pl_c <= pl_nn;
        end
        pl_n <= pl_nn;
        if (tup) begin
            T[0] <= tnew;
            for (j0 = 1; j0 < 128; j0 = j0 + 1) T[j0] <= T[j0 - 1];
        end else if (rot_r) begin
            for (j0 = 0; j0 < 127; j0 = j0 + 1) T[j0] <= T[j0 + 1];
            T[127] <= T[0];
        end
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
    // M loop budget check: every M read must see the previous row in the chunk it reads (and in the next one)
    reg [6:0] mrow [0:7]; integer mk;
    always @(posedge i_clk) begin
        for (mk = 0; mk < 8; mk = mk + 1) if (s3oh[mk]) mrow[mk] <= s3row;
        if (qav && qarow >= 7'd2 && (mrow[qak] != qarow - 7'd1 || (qak < lastk && mrow[qak + 1] != qarow - 7'd1)))
            $display("M HAZARD row %0d chunk %0d @%0t", qarow, qak, $time);
        if (avp[1] && mrow[akp[1]] != 7'd127) $display("M HAZARD argmin chunk %0d @%0t", akp[1], $time);
    end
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
