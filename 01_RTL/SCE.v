// Seam Carving Engine, architecture v1 (see final/NOTES.md).
// Image: 24 banks of 1024x8, column j -> bank j%24, address row*8 + j/24.
// Back pointers: 5 banks of 1024x8, base-3: 3 cells (trits 0 = up, 1 = left, 2 = right) per 5 bits, same address map.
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

`ifdef SCE_NL
    localparam NL = `SCE_NL;
`else
    localparam NL = 4;          // seams that may be pending (not yet written back) per row (3..7: the threshold pipeline needs nR >= NL)
`endif
    localparam PW = (NL >= 8) ? 4 : 3;                      // width of pend / pins (0..NL)
    localparam CW = (NL >= 8) ? 4 : (NL >= 4) ? 3 : 2;      // width of a 0..NL count
    localparam NG = (NL + 2) / 3;                           // T: groups of 3 seams, 5 bits each (base 3); the last group may be short
    localparam LG = NL - 3 * (NG - 1);                      // seams in the last group
    localparam TW = 5 * (NG - 1) + ((LG == 3) ? 5 : (LG == 2) ? 4 : 2);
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
    reg  [PW-1:0] pend;           // seams found but not yet written back (T holds their thresholds)
    reg  [PW-1:0] pins;           // pending seams that existed before the seam being backtraced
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
    reg  [3:0]  dn;             // drain counter for the argmin pipeline
    localparam  DN = 4'd9;      // last S_DRN cycle: the merged argmin (bc/bl/bcol) is registered at its end
    reg  [2:0]  bc;
    reg  [23:0] bl;            // one-hot lane inside chunk bc
    reg  [7:0]  bcol;
    reg         iss;            // backtrace: still issuing pointer reads
    reg  [6:0]  ra;             // next row to issue (always in chunk bc until a decode crosses a chunk boundary)
    reg         tv0, tv1, tv2, tv3;  // tags of the four pointer-read stages (address reg / SRAM Q / pqr / isL+isR)
    reg  [6:0]  tr0, tr1, tr2, tr3;
    reg         rdv_p1, rdv_p2, rdv_d;          // read issued 3 cycles ago (pin flop, SRAM, iqr)
    reg  [2:0]  rdk_p1, rdk_p2, rdk_d;
    reg         k7p2;                           // rdk_p2 == 7
    reg         q0v, qbv, qav, s1v, s2v, s3v;
    reg  [2:0]  q0k, qbk, qak, s1k, s2k, s3k;
    reg  [6:0]  q0row, qbrow, qarow, s1row, s2row, s3row;
    reg  [9:0]  pa_r [0:1];     // pointer SRAM pins, all registered, one copy per group of 3 macros
    reg         pcen_r [0:1], pwen_r [0:1];
    reg  [39:0] pqr;
    reg  [39:0] pd;             // packed write data (from dirr, one stage after dir_n)
    reg  [47:0] dirr;           // dir_n registered (s3), 2 bits per lane
    reg  [31:0] od;
    reg  [31:0] in_d;           // input registered once: the testbench drives on the clock edge
    reg         in_v;
    reg         ov;
    reg         isw;            // a full input row sits in nb: start its DP

    reg  [7:0]  nb  [0:191];
    reg  [7:0]  hd  [0:3];      // bytes 0..3 of the row being computed (nb chunk 0 is overwritten first)
    reg  [7:0]  pl_n, pl_c;     // last pixel of the row being filled / computed
    reg  [7:0]  prv [0:191];
    reg  [14:0] ML  [0:191];    // M line: entry e (lanes 24e..24e+23) = the e-th most recently written chunk. 15 bits: U is always
                                // legal and dRL <= 255, so M <= 255 r and every candidate <= 32,640 < 15'h7fff
    reg  [14:0] msave;
    reg  [TW-1:0] T [0:127];    // per row: base-3 steps of the pending seams (seam k = trit k % 3 of group k / 3: 0 none, 1 col+1, 2 col-1 going down)
    reg  [7:0]  qcu [0:23];     // qa: |R-L| (cost of U), |U-L|, |U-R| (L costs qcu + qdl, R qcu + qdr)
    reg  [7:0]  qdl [0:23];
    reg  [7:0]  qdr [0:23];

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
    // the end (2 chunks). A chunk issued at x is in nb from x+4, so row si chunk c is visible at slot time c+2:
    // after the DP consumed chunk c (time c) and its left neighbour c-1 (time c). A no-write slot is nR cycles, a write slot nR+Wd+Wn.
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
    // Thresholds of the row at T[0] (out[O] = stored[O + #{t_i <= O}], 255 = unused). They are rebuilt from the raw seam
    // columns by inserting the pending seams in the order they were found (each column is in the coordinates it was found in).
    // th is a register loaded at each rotate from the next row's columns tc (one row ahead), sorted one insertion per cycle (hs[j] after
    // seams 0..j, then the last seam); at S_PREP row 0 gets the new seam inserted into the old row-0 thresholds still in th.
    reg  [7:0]  th [0:NL-1];
    reg  [7:0]  tc [0:NL-1];                // column of pending seam k in row ar + 1 (255 = slot unused)
    reg  [7:0]  tanc [0:NL-1];              // column of pending seam k in row 0
    reg  [6:0]  ar;                         // row at T[0]
    reg         a126, a127;                 // registered ar == 126 / 127 (keeps the compare off the tc mux select)
    reg  [8*NL-1:0] hs [1:NL-2];            // hs[j]: seams 0..j of tc sorted, one insertion per cycle
    function [8*NL-1:0] tins;               // insert column c into sorted thresholds l (slots >= m treated as unused)
        input [8*NL-1:0] l; input [7:0] c; input [3:0] m;
        reg [8*NL-1:0] tl; reg [NL-1:0] tle; integer i;
        begin
            for (i = 0; i < NL; i = i + 1) begin tl[8*i +: 8] = (i < m) ? l[8*i +: 8] : 8'd255; tle[i] = (tl[8*i +: 8] <= c); end
            for (i = 0; i < NL; i = i + 1)
                if (i > m)                      tins[8*i +: 8] = 8'd255;   // only m + 1 slots can be valid (constant: pruned)
                else if (tle[i])                tins[8*i +: 8] = tl[8*i +: 8];
                else if (i == 0 || tle[i - 1])  tins[8*i +: 8] = c;
                else                            tins[8*i +: 8] = tl[8*(i - 1) +: 8] - 8'd1;
        end
    endfunction
    function [7:0] tstep;                   // column one row down: trit 1 = +1, 2 = -1
        input [7:0] c; input [1:0] d;
        tstep = (d == 2'd1) ? c + 8'd1 : (d == 2'd2) ? c - 8'd1 : c;
    endfunction
    function [4:0] tfld;                    // group g of a T entry (zero-extended)
        input [TW-1:0] e; input integer g;
        tfld = e >> (5 * g);
    endfunction
    reg  [8*NL-1:0] thv;
    integer thi;
    always @* for (thi = 0; thi < NL; thi = thi + 1) thv[8*thi +: 8] = th[thi];
    wire [8*NL-1:0] h1n = tins(tins({8*NL{1'b1}}, tc[0], 4'd0), tc[1], 4'd1);
    wire [8*NL-1:0] thn = tins(hs[NL-2], tc[NL-1], NL - 1);
    wire [8*NL-1:0] th0 = tins(thv, bcol, pins);
    wire        out_rowend = (st == S_OUT) && rbusy && (rt == nR);

    reg  [23:0] cpR;                         // prv load per 8 bytes (j / 8): cp_en && chunk t, or (S_OUT) the output row load
    reg  [15:0] tupR, rotR;                  // T push (tup) / rotate (not tup), per 8 rows

    // S_PREP constants, precomputed during S_BT from the values w_img / pend take at bt_done (stable for >= 127 cycles before it)
    reg  [7:0]  pp_wn0, pp_wn, pp_wl0, pp_wl, pp_ll;   reg [3:0] pp_nR0, pp_nR, pp_nC, pp_lk;
    wire [7:0]  pp_w   = wrp ? wdp : w_img;
    wire [PW-1:0] pp_pe = (wrp ? {PW{1'b0}} : pend) + 1'b1;
    always @(posedge i_clk) begin
        pp_wn0 <= pp_w - pp_pe;   pp_nR0 <= nck(pp_w);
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

    reg  [47:0]  wsR, wpR;                  // write-back chunk k from nb / prv, per 4 lanes: [6k + lane / 4]
    reg  [6:0]   finR;                      // st == S_IN: [0..5] idat lanes / 4, [6] icen / iwen / ia
    always @* begin                         // write-back data: chunk wk of row si-1 (still in nb in the last slot)
        wdat = 192'd0;
        for (a0 = 0; a0 < 8; a0 = a0 + 1)
            for (a1 = 0; a1 < 24; a1 = a1 + 1)
                wdat[8*a1 +: 8] = wdat[8*a1 +: 8] | ({8{wsR[6*a0 + a1/4]}} & nb[24*a0 + a1]) | ({8{wpR[6*a0 + a1/4]}} & prv[24*a0 + a1]);
    end

    always @* begin
        icen_c = {24{1'b1}};
        iwen_c = 1'b1;
        ia_c   = rd_addr;
        for (b0 = 0; b0 < 24; b0 = b0 + 1)
            idat_c[8*b0 +: 8] = finR[b0 / 4] ? in_d[31 - 8*(b0 % 4) -: 8] : wdat[8*b0 +: 8];
        if (finR[6]) begin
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
        iqr  <= {k7p2 ? 32'd0 : iq[191:160], iq[159:0]};   // chunk 7 lanes 20..23 lie beyond the 188-pixel row and were never written
    end

    genvar g;
    generate
        for (g = 0; g < 24; g = g + 1) begin : G_IMG
            sram_1024x8_t13 u_img (.Q(iq[8*g +: 8]), .CLK(i_clk), .CEN(icen[g]), .WEN(iwen[g / 6]), .A(ia[g / 6]), .D(idat[8*g +: 8]));
        end
    endgenerate

    // ------------------------------------------------------------------ back-pointer SRAM
    // Pins are flops (pa_r/pcen_r/pwen_r/pd) and Q goes straight into pqr; the trits of pqr are decoded into the registered
    // per-lane isL/isR. The backtrace issues one row per cycle with the chunk assumed unchanged (bc); a decode that crosses
    // a chunk boundary (lane 0 going L / lane 23 going R) flushes the three reads in flight and re-issues the next row at
    // the right chunk. Write side: dir_n -> dirr (s3) -> pd packed (pins, s4), so writes are one cycle after s3.
    wire [39:0] pq;
    reg  [23:0] isL, isR, bl_n;
    reg         lft, rgt;
    wire [7:0]  bcm = bcol - 8'd1, bcp = bcol + 8'd1;
    integer r0, pg;

    wire        bt     = so[S_BT];
    wire        dec    = bt && tv3;
    wire        xl     = bl[0]  && isL[0];
    wire        xr     = bl[23] && isR[23];
    wire        flush  = dec && (tr3 != 7'd1) && (xl || xr);    // rows 127..1 are read, row 1 decodes the column of row 0
    wire        bt_done = dec && (tr3 == 7'd1);
    wire [2:0]  nc     = bc - {2'd0, xl} + {2'd0, xr};
    wire        issue  = bt && (flush || iss);
    wire [6:0]  row_i  = flush ? tr3 - 7'd1 : ra;
    wire [2:0]  chk_i  = flush ? nc : bc;

    function [1:0] trit;                    // trit ps (0..2) of a 5-bit base-3 group v = d0 + 3 d1 + 9 d2
        input [4:0] v; input [1:0] ps;
        case (ps)
            2'd0:    trit = v % 5'd3;
            2'd1:    trit = (v / 5'd3) % 5'd3;
            default: trit = v / 5'd9;
        endcase
    endfunction
    always @(posedge i_clk)                 // unpack stage: pqr -> per-lane direction flags
        for (r0 = 0; r0 < 24; r0 = r0 + 1) begin
            isL[r0] <= (trit(pqr[5*(r0 / 3) +: 5], r0 % 3) == 2'd1);
            isR[r0] <= (trit(pqr[5*(r0 / 3) +: 5], r0 % 3) == 2'd2);
        end
    always @* begin                         // decode lane bl of the registered direction flags
        lft  = (bl & isL) != 24'd0;
        rgt  = (bl & isR) != 24'd0;
        bl_n = lft ? {bl[0], bl[23:1]} : rgt ? {bl[22:0], bl[23]} : bl;
    end
    wire [7:0] ncol = lft ? bcm : rgt ? bcp : bcol;

    always @(posedge i_clk) begin
        pqr    <= pq;
        for (pg = 0; pg < 2; pg = pg + 1) begin
            pa_r[pg]   <= bt ? {row_i, chk_i} : {s3row, s3k};
            pcen_r[pg] <= bt ? !issue : !s3v;
            pwen_r[pg] <= bt ? 1'b1   : !s3v;
        end
    end

    generate
        for (g = 0; g < 5; g = g + 1) begin : G_PTR
            sram_1024x8_t13 u_ptr (.Q(pq[8*g +: 8]), .CLK(i_clk), .CEN(pcen_r[g / 3]), .WEN(pwen_r[g / 3]), .A(pa_r[g / 3]), .D(pd[8*g +: 8]));
        end
    endgenerate

    // ------------------------------------------------------------------ DP stage 0: mux + absolute differences (stage 1, the cost sums, is in the register block)
    reg  [7:0] cw [0:25];                   // row[24k-1 .. 24k+24]
    // left wrap of chunk 0: the row's last chunk (issued at t = nR - 3) reaches iqr at t = 0 of the slot that computes it
    // (a no-write slot is nR cycles), after pl_c latched at slot_end, so take it from iqr in that cycle
    wire [7:0] pl_cw;
    reg  [7:0] pw [0:23];
    reg  [7:0] Ln [0:23], Un [0:23], Rn [0:23];    // stage 0: the three neighbours, registered raw (the abs diffs + sums are stage 1)
    reg  [7:0] Lr [0:23], Ur [0:23], Rr [0:23];
    reg  [7:0] Lp, Rp, Up;
    reg  [55:0] tsR;                        // t[2:0] == e, per 4 lanes: [7e + lane / 4], [7e + 6] = cw[24..25]
    reg  [23:0] rpz;                        // t[2:0] == lastk && lane == lastl (R neighbour wraps to hd[0])
    reg  [7:0]  cs;
    integer e0, e1;

    always @* begin
        for (e1 = 0; e1 < 26; e1 = e1 + 1) cw[e1] = 8'd0;
        for (e1 = 0; e1 < 24; e1 = e1 + 1) pw[e1] = 8'd0;
        for (e0 = 0; e0 < 8; e0 = e0 + 1)
            for (e1 = 0; e1 < 26; e1 = e1 + 1) begin
                if (e0 == 0) cs = (e1 == 0) ? pl_cw : (e1 < 5) ? hd[(e1 + 3) % 4] : nb[(e1 + 191) % 192];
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
    // pipeline: t cw mux -> q0 (Lr/Ur/Rr) -> qb (signed diffs; M line tap) -> qa (abs diffs qcu/qdl/qdr, mwr)
    //   -> s1 (sums sU = m + qcu, sL/sR = m + qcu + qdl/qdr) -> s2 (min, 2-operand compares; ltl/ltr; M line push) -> s3 (dirr)
    // M line: every valid chunk is pushed into ML[0] at the end of s2 (the line shifts by one chunk). Chunk k of row i+1, read at qb,
    // needs chunk k of row i: nC - 1 chunks were issued in between, F of them (the valid ones at qa, s1, s2) not yet pushed, so it is
    // entry nC - 1 - F (3..7 as nC >= 7, width >= 156) and chunk k+1 is entry nC - 2 - F. Needs a slot >= 3 + 2 cycles (chunk k+1 pushed).
    reg  [14:0] mwr [0:24];                 // M row i-1, chunks k (24 lanes) and k+1 (lane 0), k = qak, registered (zero for row 1)
    reg  [14:0] sU_r [0:23], sL_r [0:23], sR_r [0:23];  // s1
    reg  [14:0] bs2 [0:23];                              // s2: min(sU, sL, sR) = the new M
    reg  [23:0] ltlr, ltrr;                              // s2: L / R won (masked)
    reg  [14:0] mwn [0:24];
    reg  [34:0] tpR;                         // one-hot read tap per group of 4 lanes of mwn: [5g + e - 3] = entry e (lane 24, g = 6:
                                             // entry e - 1); all 0 for row 1 (row 0 has M = 0)
    wire [2:0]  tap_n = nC[2:0] - 3'd1 - ({2'd0, qbv} + {2'd0, qav} + {2'd0, s1v});   // in-flight count one cycle ahead (q0)
    reg         aL0;                         // s1k != 0
    reg  [23:0] aRm, pad1, padm;             // s1k == lastk && lane == lastl / s1k == lastk && lane > lastl / same at s2
    reg  [47:0] lwR;                         // s1v (push at the end of s2), per entry and group of 4 lanes of ML: [6e + lane / 4]
    integer     mq;
    reg  [8:0]  dRL9 [0:23], dUL9 [0:23], dUR9 [0:23];  // qb: R-L, U-L, U-R (two's complement)
    integer f0, f1;

    function [7:0] absn; input [8:0] d; absn = (d[7:0] ^ {8{d[8]}}) + {7'd0, d[8]}; endfunction   // |d| of a 9-bit two's complement diff

    always @* begin
        for (f1 = 0; f1 < 25; f1 = f1 + 1) mwn[f1] = 15'd0;
        for (f0 = 0; f0 < 5; f0 = f0 + 1) begin
            for (f1 = 0; f1 < 24; f1 = f1 + 1) mwn[f1] = mwn[f1] | ({15{tpR[5*(f1 / 4) + f0]}} & ML[24*(f0 + 3) + f1]);
            mwn[24] = mwn[24] | ({15{tpR[30 + f0]}} & ML[24*(f0 + 2)]);
        end
    end

    // ------------------------------------------------------------------ DP stage 2b: min / direction (s2, M push), dirr (s3)
    reg  [14:0] best_n [0:23];
    reg  [23:0] ltl_n, ltr_n;
    reg  [1:0]  dir_n  [0:23];
    integer g2;

    reg ltl, ltr, aL, aR;
    always @* begin                         // min(U, L, R), ties U, L, R, from 2-operand compares of the registered sums
        for (g2 = 0; g2 < 24; g2 = g2 + 1) begin
            aL  = (g2 != 0) || aL0;
            aR  = !aRm[g2];
            ltl = aL && (sL_r[g2] < sU_r[g2]);
            ltr = aR && (ltl ? (sR_r[g2] < sL_r[g2]) : (sR_r[g2] < sU_r[g2]));
            ltl_n[g2]  = ltl;
            ltr_n[g2]  = ltr;
            best_n[g2] = ltr ? sR_r[g2] : ltl ? sL_r[g2] : sU_r[g2];
            dir_n[g2]  = ltrr[g2] ? 2'd2 : ltlr[g2] ? 2'd1 : 2'd0;
            if (padm[g2]) dir_n[g2] = 2'd0;       // padding lanes (X from the unwritten SRAM cells) (kept: written as defined 0)
        end
    end

    // argmin over the bottom row (leftmost minimum), streamed: each row-127 chunk is reduced as it leaves s2 (the last one in the
    // second cycle of S_DRN); per chunk: bs2 -> f4 (pairwise compares in 6 groups of 4) -> w (group winners) -> f6 (pairwise
    // compares of the 6) -> y (chunk winner). Chunk winners alternate between two running minima (even / odd chunks: compare one
    // cycle, update the next), merged in S_DRN (equal values: lower chunk wins).
    reg  [5:0]  f4 [0:5];                    // 01 02 03 12 13 23: later lane strictly less
    reg  [3:0]  bvp;         reg [2:0] bkp [0:3];   // bottom-row chunk tag: bvp[i] / bkp[i] = chunk at f4 + i
    reg  [14:0] v1 [0:23];
    reg  [14:0] w4 [0:5];    reg [4:0] w4i [0:5];
    reg  [14:0] f6;                          // pairs (i < j) of w4, row-major
    reg  [14:0] w6 [0:5];    reg [4:0] w6i [0:5];
    reg  [14:0] yv;          reg [4:0] yi;
    reg  [14:0] ycv;         reg [4:0] yci;  reg [2:0] yck;  reg [7:0] ycc;
    reg         fE, fO, gE, gO;
    reg  [14:0] bE, bO;      reg [4:0] iE, iO;  reg [2:0] kE, kO;  reg [7:0] cE, cO;
    reg         mlt, meq, mkl;
    reg  [3:0]  wsel [0:5];
    reg  [5:0]  ysel;
    reg  [14:0] w4n [0:5];   reg [4:0] w4in [0:5];
    reg  [14:0] yvn;         reg [4:0] yin;
    integer q0, q1, q2;

    function integer fidx; input integer i, j; fidx = 5*i - (i*(i-1))/2 + j - i - 1; endfunction   // index of pair (i<j) of 6

    always @* begin
        for (q0 = 0; q0 < 6; q0 = q0 + 1) begin   // lane i of the group wins: less than every earlier lane, <= every later one
            wsel[q0][0] = !f4[q0][0] && !f4[q0][1] && !f4[q0][2];
            wsel[q0][1] =  f4[q0][0] && !f4[q0][3] && !f4[q0][4];
            wsel[q0][2] =  f4[q0][1] &&  f4[q0][3] && !f4[q0][5];
            wsel[q0][3] =  f4[q0][2] &&  f4[q0][4] &&  f4[q0][5];
            w4n[q0] = 15'd0; w4in[q0] = 5'd0;
            for (q1 = 0; q1 < 4; q1 = q1 + 1)
                if (wsel[q0][q1]) begin w4n[q0] = w4n[q0] | v1[4*q0 + q1]; w4in[q0] = w4in[q0] | (4*q0 + q1); end
        end
        for (q0 = 0; q0 < 6; q0 = q0 + 1) begin
            ysel[q0] = 1'b1;
            for (q1 = 0; q1 < 6; q1 = q1 + 1)
                if (q1 < q0)      ysel[q0] = ysel[q0] &&  f6[fidx(q1, q0)];
                else if (q1 > q0) ysel[q0] = ysel[q0] && !f6[fidx(q0, q1)];
        end
        yvn = 15'd0; yin = 5'd0;
        for (q0 = 0; q0 < 6; q0 = q0 + 1) if (ysel[q0]) begin yvn = yvn | w6[q0]; yin = yin | w6i[q0]; end
    end

    // ------------------------------------------------------------------ nb fill with on-the-fly seam removal
    // out[O] = stored[O + cnt(O)], cnt(O) = #{i: th[i] <= O}; lane c of chunk rdk_d is output O = 24 rdk_d + c.
    // Sources past lane 23 belong to the next chunk and are patched into lanes 24-NL..23 when that chunk is read.
    reg  [7:0]  cq [0:23];                  // chunk to load into nb: SRAM read (seams removed) or, in S_IN, the input word
    reg  [5:0]  inqR;                       // in_v && st == S_IN, per 4 lanes of cq
    reg  [7:0]  fixq [0:NL-1];
    reg         fixv [0:NL-1];
    wire [7:0]  qbase = {rdk_p1, 4'd0} + {1'b0, rdk_p1, 3'd0};   // chunk issued one cycle ago
    reg  [8:0]  dl9;
    reg  [3:0]  cn;
    reg  [CW-1:0] cn_n [0:23];  reg [CW-1:0] cn_r [0:23];
    reg  [CW-1:0] fcn_n [0:NL-1]; reg [CW-1:0] fcn_r [0:NL-1];
    reg  [7:0]  thq [0:NL-1];                // issue + 1: thresholds in force when the read was issued
    reg  [8:0]  dlq [0:NL-1], dlf [0:NL-1];  // issue + 2: threshold - chunk base (and + 24)
    integer     c0, ci, cm;

    always @* begin
        for (c0 = 0; c0 < 24; c0 = c0 + 1) begin
            cn = 4'd0;
            for (ci = 0; ci < NL; ci = ci + 1)
                if (dlq[ci][8] || dlq[ci][7:0] <= c0) cn = cn + 4'd1;
            cn_n[c0] = cn[CW-1:0];
        end
        for (cm = 0; cm < NL; cm = cm + 1) begin
            cn = 4'd0;
            for (ci = 0; ci < NL; ci = ci + 1)
                if (dlf[ci][8] || dlf[ci][7:0] <= 24 - NL + cm) cn = cn + 4'd1;
            fcn_n[cm] = cn[CW-1:0];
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
            if (inqR[c0 / 4]) cq[c0] = in_d[31 - 8*(c0 % 4) -: 8];   // S_IN: the input word (no SRAM read lands then)
        end
        for (cm = 0; cm < NL; cm = cm + 1) begin
            fixq[cm] = 8'd0;
            fixv[cm] = (rdk_d != 3'd0) && (24 - NL + cm + fcn_r[cm] >= 24);
            for (ci = 0; ci <= NL; ci = ci + 1)
                if (fcn_r[cm] == ci && 24 - NL + cm + ci >= 24) fixq[cm] = iqr[8*(24 - NL + cm + ci - 24) +: 8];
        end
    end

    reg  [7:0]  rqx;                       // reset copies for the flag groups below (and the nb pad lanes)
    reg  [7:0]  nb_n [0:191];               // nb after this edge: the last chunk read is forwarded into cur
    reg  [47:0] ldw;                        // load cq into nb byte j, per 4 bytes [j / 4]: input word (in_v && st == S_IN && ic == j / 24 &&
                                            // il == (j % 24) / 4) or SRAM read (rdv_d && rdk_d == j / 24)
    reg  [6:0]  fxs;                        // rdv_d && rdk_d == k + 1 (fix lanes 21..23 of chunk k)
    integer c1i;
    always @* begin
        for (c1i = 0; c1i < 192; c1i = c1i + 1) begin
            nb_n[c1i] = nb[c1i];
            if (ldw[c1i / 4]) nb_n[c1i] = cq[c1i % 24];
            else if (c1i % 24 >= 24 - NL && c1i / 24 < 7 && fxs[(c1i / 24) % 7] && fixv[c1i % 24 - (24 - NL)]) nb_n[c1i] = fixq[c1i % 24 - (24 - NL)];
            if (c1i >= 188 && rqx[4]) nb_n[c1i] = 8'd0;   // pad lanes (beyond the 188-pixel row): never written by the input, zero from reset
        end
    end

    // last pixel of the row being filled (lane lastl of chunk lastk, or the patched lane when it comes from the next chunk)
    // Same result as cq[lastl] / fixq[lastl - (24 - NL)], selected ahead of iqr: that lane is stored lane lastl + c with
    // c = #{thq <= lastj} (chunk lastk; clipped to lane 23 like cq), or lane lastl + c - 24 of chunk lastk + 1 when that is >= 0.
    wire        cp_en = (dp || in_ph) && (si >= 8'd1) && (t < {1'b0, nC});
    reg  [CW-1:0] plc;                       // issue + 2: #{thq <= lastj}
    reg  [23:0] plA [0:NL], plB [0:NL];      // lane one-hots for lastl + k (clipped to 23) / lastl + k - 24 (0 if negative)
    reg  [23:0] plsel;                       // issue + 3 (iqr valid): one-hot lane of iqr that holds the last pixel, 0 = keep
    reg         plen;
    integer     pk0, pk1;
    reg  [CW-1:0] plc_n;
    always @(posedge i_clk) begin
        for (pk0 = 0; pk0 <= NL; pk0 = pk0 + 1)
            for (pk1 = 0; pk1 < 24; pk1 = pk1 + 1) begin
                plA[pk0][pk1] <= (pk1 == 23) ? (lastl + pk0 >= 23) : (lastl + pk0 == pk1);
                plB[pk0][pk1] <= (lastl + pk0 == pk1 + 24);
            end
        plc_n = 0; for (pk0 = 0; pk0 < NL; pk0 = pk0 + 1) plc_n = plc_n + (thq[pk0] <= lastj);
        plc <= plc_n;
        plsel <= (rdv_p2 && rdk_p2 == lastk) ? plA[plc] :
                 (rdv_p2 && rdk_p2 == lastk + 3'd1 && rdk_p2 != 3'd0) ? plB[plc] : 24'd0;
        plen  <= rdv_p2 && (rdk_p2 == lastk || (rdk_p2 == lastk + 3'd1 && rdk_p2 != 3'd0 && lastl + plc >= 24));
    end
    reg  [7:0]  pl_sel, pl_nn;
    assign      pl_cw = plen ? pl_sel : pl_c;
    integer     pk2;
    always @* begin
        pl_sel = 8'd0;
        for (pk2 = 0; pk2 < 24; pk2 = pk2 + 1) if (plsel[pk2]) pl_sel = pl_sel | iqr[8*pk2 +: 8];
        pl_nn = (so[S_IN] && in_v && ic == 3'd7 && il == 3'd4) ? in_d[7:0] : plen ? pl_sel : pl_n;
    end

    // ------------------------------------------------------------------ output word
    // The row being output stays in prv (loaded from nb like a DP chunk copy) and is read 4 aligned bytes per cycle through
    // pw (tsR = word one-hot in S_OUT). The row's bytes pos.. sit in oC (aligned word pos / 4) and oR (the next one); the
    // output word is {oC, oR} shifted by oh = pos % 4 (fixed per row). The two leading words of a row come straight from nb.
    reg  [31:0] mixw, ow;
    reg  [7:0]  mb;
    reg  [7:0]  oC [0:3], oR [0:3], oP [0:3];
    reg  [1:0]  oh;
    reg  [5:0]  oidx;                       // aligned prv word read this cycle (tsR)
    reg  [5:0]  oidx_n;
    integer x0, x1, x2;

    always @* begin
        for (x0 = 0; x0 < 4; x0 = x0 + 1) begin
            oP[x0] = 8'd0;
            for (x1 = 0; x1 < 6; x1 = x1 + 1) oP[x0] = oP[x0] | pw[4*x1 + x0];
        end
        for (x0 = 0; x0 < 4; x0 = x0 + 1) begin
            mb = (x0 + oh < 4) ? oC[(x0 + oh) % 4] : oR[(x0 + oh) % 4];
            ow[31 - 8*x0 -: 8] = mb;
            for (x1 = 0; x1 < 4; x1 = x1 + 1)
                if (x0 >= rem[1:0] && x0 - rem[1:0] == x1) mb = nb[x1];
            mixw[31 - 8*x0 -: 8] = mb;
        end
        oidx_n = oidx;
        if (st == S_OUT) begin
            if (!cur_vld) begin if (nb_full) oidx_n = 6'd2; end
            else if (rem >= 8'd4) oidx_n = oidx + 6'd1;
            else if (nb_full) oidx_n = (rem[1:0] == 2'd0) ? 6'd3 : 6'd2;
        end
    end

    // p / dn: async reset so the gate netlist clears every bit (a sync reset gets merged into
    // the incrementer as x^x, which 3-valued gate sim leaves X and spreads into st)
    always @(posedge i_clk or posedge i_rst) begin
        if (i_rst) begin p <= 6'd0; dn <= 4'd0; end
        else begin
            if (st == S_ARG) dn <= 4'd0;
            else if (st == S_DRN) dn <= dn + 4'd1;
            if (bt_done) p <= p + 6'd1;
        end
    end

    // registered reset copies (i_rst arrives late: input delay 1.0); the async p/dn block keeps i_rst
    reg rq_c, rq_s, rq_k;
    // synopsys sync_set_reset "rq_c, rq_s, rq_k"
    // (DC keeps these resets in front of D: otherwise a rebuilt hold mux, e.g. rem[2] ? a : b with a == b, keeps the power-up X in gate sim)
    reg [7:0] seam_q;           // i_seam_num registered at the port
    integer jc;
    always @(posedge i_clk) begin rq_c <= i_rst; rq_s <= i_rst; rq_k <= i_rst; end

    // ------------------------------------------------------------------ control
    always @(posedge i_clk) begin
        if (rq_c) begin
            st <= S_IN; nseam <= 8'd0;
            ir <= 7'd0; ic <= 3'd0; il <= 3'd0;
            w_img <= 8'd188; pend <= 0; pins <= 0; wrp <= 1'b0; iss <= 1'b0; ra <= 7'd0;
            tv0 <= 1'b0; tv1 <= 1'b0; tv2 <= 1'b0; tv3 <= 1'b0;
            si <= 8'd0; t <= 5'd8; isw <= 1'b0;
            wdp <= 8'd188; lastj <= 8'd187; nR <= 4'd8; nC <= 4'd8; lastk <= 3'd7; lastl <= 5'd19;
            orow <= 8'd0; rbusy <= 1'b0; rt <= 4'd0; nb_full <= 1'b0; cur_vld <= 1'b0; rem <= 8'd0;
            bE <= 15'h7FFF; bO <= 15'h7FFF;
            rdv_p1 <= 1'b0; rdv_p2 <= 1'b0; rdv_d <= 1'b0; q0v <= 1'b0; qbv <= 1'b0; qav <= 1'b0; s1v <= 1'b0; s2v <= 1'b0; s3v <= 1'b0; ov <= 1'b0; in_v <= 1'b0;
        end else begin
            rdv_p1 <= img_rd; rdv_p2 <= rdv_p1; rdv_d <= rdv_p2;
            q0v   <= c1;
            qbv   <= q0v;
            qav   <= qbv;
            s1v   <= qav;
            s2v   <= s1v;
            s3v   <= s2v;
            tv0   <= issue;
            tv1   <= tv0 && !flush;
            tv2   <= tv1 && !flush;
            tv3   <= tv2 && !flush;
            if (issue) begin ra <= row_i - 7'd1; iss <= (row_i != 7'd1); end
            // running minima of the chunk winners (even / odd chunks), see argmin
            if (gE && fE) begin bE <= ycv; iE <= yci; kE <= yck; cE <= ycc; end
            if (gO && fO) begin bO <= ycv; iO <= yci; kO <= yck; cO <= ycc; end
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
                S_TAIL: if (t == {1'b0, nC} && s1v) st <= S_ARG;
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
                    bE <= 15'h7FFF; bO <= 15'h7FFF;    // argmin minima (row 127 streams in during the last slot)
                    t <= (t == 5'd1) ? 5'd0 : t + 5'd1;
                    if (t == 5'd1) st <= S_DP;
                end
                S_DP: begin
                    t <= slot_end ? 5'd0 : t + 5'd1;
                    if (slot_end) begin
                        si  <= si + 8'd1;
                        if (last_slot) st <= S_ARG;
                    end
                end
                S_ARG: begin
                    pins <= wrp ? {PW{1'b0}} : pend;
                    st <= S_DRN;
                end
                S_DRN: begin
                    if (dn == DN) begin st <= S_BT; iss <= 1'b1; ra <= 7'd127; end
                end
                S_BT: begin
`ifdef SCE_DBG
                    if (dec) $display("SEAM p=%0d row=%0d col=%0d", p, tr3, ncol);
`endif
                    if (bt_done) begin if (wrp) w_img <= wdp; pend <= (wrp ? {PW{1'b0}} : pend) + 1'b1; st <= S_PREP; end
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
        rdk_p1 <= rd_k;   rdk_p2 <= rdk_p1;   rdk_d <= rdk_p2;   k7p2 <= (rdk_p1 == 3'd7);
        q0k   <= t[2:0];
        q0row <= si[6:0] - 7'd1;
        qbk   <= q0k;
        qbrow <= q0row;
        qak   <= qbk;
        qarow <= qbrow;
        for (mq = 0; mq < 35; mq = mq + 1) tpR[mq] <= (q0row != 7'd1) && (tap_n == mq % 5 + 3);
        s1k   <= qak;
        s1row <= qarow;
        s2k   <= s1k;
        s2row <= s1row;
        s3row <= s2row;
        s3k   <= s2k;
        tr0   <= row_i;
        tr1   <= tr0;
        tr2   <= tr1;
        tr3   <= tr2;
        if (st == S_DRN) begin
            bc   <= (mlt || (meq && mkl)) ? kO : kE;
            bl   <= 24'd1 << ((mlt || (meq && mkl)) ? iO : iE);
            bcol <= (mlt || (meq && mkl)) ? cO : cE;
        end
        if (st == S_BT && dec) begin bc <= nc; bl <= bl_n; bcol <= ncol; end
        in_d  <= i_in_data;
        if (st == S_OUT && cur_vld) begin
            if (rem >= 8'd4) od <= ow;
            else if (nb_full) od <= mixw;
        end
        // output gearbox (see output word)
        if (rq_c) begin oidx <= 6'd0; oh <= 2'd0; end
        else begin
            oidx <= oidx_n;
            if (st == S_OUT) begin
                if (!cur_vld) begin
                    if (nb_full) begin oh <= 2'd0; for (x2 = 0; x2 < 4; x2 = x2 + 1) begin oC[x2] <= nb[x2]; oR[x2] <= nb[4 + x2]; end end
                end else if (rem >= 8'd4) begin
                    for (x2 = 0; x2 < 4; x2 = x2 + 1) begin oC[x2] <= oR[x2]; oR[x2] <= oP[x2]; end
                end else if (nb_full) begin
                    oh <= 2'd0 - rem[1:0];
                    for (x2 = 0; x2 < 4; x2 = x2 + 1)
                        if (rem[1:0] == 2'd0) begin oC[x2] <= nb[4 + x2]; oR[x2] <= nb[8 + x2]; end
                        else                  begin oC[x2] <= nb[x2];     oR[x2] <= nb[4 + x2]; end
                end
            end
        end
    end

    // ------------------------------------------------------------------ next-state shadow
    // The control block above stays as the reference. This block recomputes its next st / t / si / nb_full / cur_vld / rem / rbusy / rt
    // (SCE_DBG checks the two agree) so the wide-fanout selects (prv, idat, T) can be flops instead of decodes of st / t.
    reg  [3:0]  st_n;   reg [4:0] t_n;   reg [7:0] si_n;   reg nbf_n, cv_n, rb_n;   reg [7:0] rem_n;   reg [3:0] rt_n, nC_n;
    reg  [4:0]  a_rot_n, a_wko_n;   reg a_wsel_n;
    reg  [4:0]  a_Rm_n, a_dko_n, a_wpre_n, a_wst_n, a_wend_n, a_se_n;   reg a_pre_n;
    reg  [2:0]  ic_n, il_n;   reg [7:0] orow_n;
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
            S_ARG:  st_n = S_DRN;
            S_DRN:  if (dn == DN) st_n = S_BT;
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
        a_wpre_n = pre_ph ? {1'b0, nR} - 5'd2 : slot_end ? n_wpre : a_wpre;
        a_se_n   = pre_ph ? {1'b0, nR} - 5'd1 : slot_end ? n_se   : a_se;
        a_dko_n  = pre_ph ? 5'd2 - {1'b0, nR} : slot_end ? n_dko  : a_dko;
        a_pre_n  = pre_ph ? 1'b1              : slot_end ? n_pre  : a_pre;
    end
    // next-phase flags from the one-hot so and flops (== st_n == S_*, checked under SCE_DBG); pnq = (p == nseam), registered from p's next value
    reg        pnq;
    always @(posedge i_clk) pnq <= ({2'd0, p + {5'd0, bt_done}} == nseam);
    reg  [46:0] inpos;   reg irl;          // one-hot ic * 6 + il (ic 7 il 5 is never reached), ir == 127 (registered, set >= 47 cycles before use)
    wire [46:0] inpos_n = in_v ? {inpos[45:0], inpos[46]} : inpos;
    wire       in_end = in_v && inpos[46] && irl;
    wire       dp_n   = (so[S_PRE] && t[0]) || (so[S_DP] && !(slot_end && last_slot));
    wire       pre_n  = (so[S_PREP] && !pnq) || (so[S_PRE] && !t[0]);
    wire       prep_n = bt_done;
    wire       in_n   = so[S_IN] && !in_end;
    wire       inph_n = so[S_IN] || (so[S_TAIL] && !(t[3] && s1v));    // nC == 8 and t <= 8 in S_IN / S_TAIL
    // == (st_n == S_OUT), written from the flops (the st_n case pulls t's compares into the tsR / cpR selects)
    wire       out_n  = (so[S_PREP] && pnq) || (so[S_OUT] && !(cur_vld && !nb_full && rem == 8'd0 && orow == 8'd128 && !rbusy));
`ifdef SCE_DBG
    always @(posedge i_clk) if (!rq_c && out_n != (st_n == S_OUT)) $display("OUT_N MISMATCH st %0d @%0t", st, $time);
`endif

    // ------------------------------------------------------------------ one-cycle lookahead of the slot counter
    // tN / siN / aN_* / nCL / dpL / wkN are flops holding the values t_n / si_n / a_*_n / nC_n / dp_n / (t_n + a_wko_n)[2:0] (the next
    // cycle's t, si, ...), so the wide selects below are a compare of two flops instead of the t_n / a_*_n chain. Their own next values
    // are the shadow's next-next state: seN (slot_end in the next cycle) replaces se_r, iswN is isw's next value, n_* are stable from
    // t = 4 up to slot_end (a_se >= 6). wkN is only exact from slot 1 on (slot 0 has no write-back). Checked against the shadow under SCE_DBG.
    reg  [4:0] tN, tN_d;   reg [7:0] siN, siN_d;   reg [6:0] siN1, siNm1;   reg [3:0] nCL;   reg dpL;   reg [2:0] wkN;
    reg  [4:0] aN_Rm, aN_rot, aN_wst, aN_wend, aN_wpre, aN_se, aN_dko;   reg [2:0] aN_wko;   reg aN_wsel, aN_pre;
    wire       seN;
    wire       iswN  = so[S_IN] && in_v && inpos[46];
    wire [4:0] nR5_n = {1'b0, so[S_PREP] ? pp_nR : nR};
    always @* begin
        tN_d = tN;
        if (dpL)         tN_d = seN ? 5'd0 : tN + 5'd1;
        else if (pre_n)  tN_d = (tN == 5'd1) ? 5'd0 : tN + 5'd1;
        else if (prep_n) tN_d = 5'd0;
        else if (inph_n) tN_d = iswN ? 5'd0 : (tN != {1'b0, nCL}) ? tN + 5'd1 : tN;
        siN_d = siN;
        if (prep_n)                siN_d = 8'd0;
        else if (dpL && seN)       siN_d = siN + 8'd1;
        else if (inph_n && iswN)   siN_d = siN + 8'd1;
    end
    always @(posedge i_clk) begin
        if (rqx[6]) begin
            tN <= 5'd8; siN <= 8'd0; siN1 <= 7'd1; siNm1 <= 7'h7F; nCL <= 4'd8; dpL <= 1'b0; wkN <= 3'd0;
            aN_Rm <= 5'd0; aN_rot <= 5'd0; aN_wst <= 5'd0; aN_wend <= 5'd0; aN_wpre <= 5'd0; aN_se <= 5'd0; aN_dko <= 5'd0;
            aN_wko <= 3'd0; aN_wsel <= 1'b0; aN_pre <= 1'b0;
        end else begin
            tN  <= tN_d;
            siN <= siN_d;
            if (prep_n) begin siN1 <= 7'd1; siNm1 <= 7'h7F; end
            else if ((dpL && seN) || (inph_n && iswN)) begin siN1 <= siN1 + 7'd1; siNm1 <= siNm1 + 7'd1; end
            nCL <= prep_n ? pp_nC : nCL;
            dpL <= (pre_n && tN == 5'd1) || (dpL && !(seN && siN[7]));
            wkN <= seN ? n_wko[2:0] : wkN + 3'd1;
            if (pre_n) begin
                aN_Rm <= nR5_n - 5'd2; aN_rot <= nR5_n - 5'd3; aN_wst <= nR5_n - 5'd2; aN_wend <= nR5_n - 5'd2;
                aN_wpre <= nR5_n - 5'd2; aN_se <= nR5_n - 5'd1; aN_dko <= 5'd2 - nR5_n; aN_wko <= 3'd0; aN_wsel <= 1'b0; aN_pre <= 1'b1;
            end else if (seN) begin
                aN_Rm <= n_Rm; aN_rot <= n_rot; aN_wst <= n_wst; aN_wend <= n_wend; aN_wpre <= n_wpre; aN_se <= n_se;
                aN_dko <= n_dko; aN_wko <= n_wko[2:0]; aN_wsel <= n_wsel; aN_pre <= n_pre;
            end
        end
    end
    // ------------------------------------------------------------------ slot event vectors (bit j = the event at t == j of a slot, t <= 15)
    // V_* = next slot, decoded from n_* (registered: valid from t = 5, used at t = a_se - 1 >= 5); P_* = slot 0, from nR (registered in S_PREP,
    // used in the first S_PRE cycle). S_* are the active vectors in the lookahead domain: S_x[j] = event at t_n + j; loaded with V at seN
    // (t_n is the last cycle of the slot) or P when t_n is the second S_PRE cycle, shifted right otherwise. S_cp: t < nC, also in S_IN / S_TAIL.
    reg  [15:0] V_se, V_tlr, V_prd, V_wr, V_rot, P_se, P_tlr, P_prd, P_rot, CPM;
    reg  [15:0] S_se, S_tlr, S_prd, S_wr, S_rot, S_cp;
    reg  [3:0]  nRm1, nRm2;
    reg  [7:0]  rot_pre;                     // rotR two cycles ahead, one flop per 2 rotR flops
    integer     jv;
    always @(posedge i_clk) begin
        for (jv = 0; jv < 16; jv = jv + 1) begin
            V_se[jv]  <= (jv >= n_se);
            V_tlr[jv] <= (jv < n_Rm);
            V_prd[jv] <= n_pre && (jv >= n_wpre);
            V_wr[jv]  <= (jv >= n_wst) && (jv < n_wend);
            V_rot[jv] <= (jv == n_rot);
            P_se[jv]  <= (jv + 1 >= nR5_n);
            P_tlr[jv] <= (jv + 2 < nR5_n);
            P_prd[jv] <= (jv + 2 >= nR5_n);
            P_rot[jv] <= (jv + 3 == nR5_n);
            CPM[jv]   <= (jv < nCL);
        end
        nRm1 <= nR - 4'd1;
        nRm2 <= nR - 4'd2;
    end
    wire       ld0 = pre_n && tN[0];
    assign     seN = dpL && S_se[0];
    always @(posedge i_clk) begin
        if (rqx[7]) begin
            S_se <= 16'd0; S_tlr <= 16'd0; S_prd <= 16'd0; S_wr <= 16'd0; S_rot <= 16'd0; S_cp <= 16'd0;
        end else begin
            S_se  <= ld0 ? P_se  : seN ? V_se  : {1'b0, S_se[15:1]};
            S_tlr <= ld0 ? P_tlr : seN ? V_tlr : {1'b0, S_tlr[15:1]};
            S_prd <= ld0 ? P_prd : seN ? V_prd : {1'b0, S_prd[15:1]};
            S_wr  <= ld0 ? 16'd0 : seN ? V_wr  : {1'b0, S_wr[15:1]};
            S_rot <= ld0 ? P_rot : seN ? V_rot : {1'b0, S_rot[15:1]};
            S_cp  <= (ld0 || seN || (inph_n && iswN)) ? CPM : {1'b0, S_cp[15:1]};
        end
    end
    wire       wnb_n = siN[7] || aN_wsel;
    wire       cp_n  = (dpL || inph_n) && (siN != 8'd0) && S_cp[0];
    wire       tlr_n = S_tlr[0];
    wire [2:0] dk3_n = tlr_n ? tN[2:0] + 3'd2 : {2'd0, S_se[0]};      // prefetch: chunk 0 at t = a_wpre, chunk 1 at t = a_se = a_wpre + 1
    wire [2:0] rdk_n = pre_n ? tN[2:0] : dpL ? dk3_n : rt_n[2:0];
    wire [6:0] rdr_n = pre_n ? 7'd0 : dpL ? (tlr_n ? siN[6:0] : siN1) : orow_n[6:0];
    wire       ord_n = so[S_OUT] && ((rbusy && rt < nRm1) || (!rbusy && !nb_full && !orow[7]));   // out_n && rb_n && rt_n < nR
    reg        se_d;                       // slot_end copy for hd / pl_c
    integer    k0;
    always @(posedge i_clk) rqx <= {8{i_rst}};
    always @(posedge i_clk) begin
        if (rqx[0]) begin
            so <= 10'd1 << S_IN; se_r <= 1'b0; se_d <= 1'b0; finR <= 7'h7F; frd <= 1'b0; fwr <= 1'b0; rdA <= 10'd0;
        end else begin
            so    <= 10'd1 << st_n;
            se_r  <= seN;
            se_d  <= seN;
            finR  <= {7{in_n}};
            frd   <= (dpL && (S_tlr[0] || S_prd[0])) || ord_n || pre_n;
            fwr   <= dpL && S_wr[0];
            rdA   <= {rdr_n, rdk_n};
        end
        wra <= {siNm1, wkN};
        for (k0 = 0; k0 < 48; k0 = k0 + 1) begin
            wsR[k0] <= (wkN == k0 / 6) && wnb_n;
            wpR[k0] <= (wkN == k0 / 6) && !wnb_n;
        end
        if (rqx[1]) tupR <= 16'd0; else tupR <= {16{(so[S_DRN] && dn == DN) || dec}};
        // rot_pre = rotR of the next cycle: DP t_n + 1 == a_rot without a slot end (t = 0 never rotates: a_rot >= 2), or S_OUT rt == nR - 2 in a burst
        if (rqx[2]) begin rot_pre <= 8'd0; rotR <= 16'd0; end
        else begin
            rot_pre <= {8{(dpL && !seN && !siN[7] && S_rot[1]) || (so[S_OUT] && rbusy && rt == nRm2)}};
            for (k0 = 0; k0 < 16; k0 = k0 + 1) rotR[k0] <= rot_pre[k0 / 2];
        end
        if (rqx[3]) begin
            cpR <= 24'd0;
        end else begin
            for (k0 = 0; k0 < 24; k0 = k0 + 1) cpR[k0] <= (cp_n && (tN[2:0] == k0 / 3)) || (out_n && nbf_n && (!cv_n || rem_n < 8'd4));
        end
        if (rqx[4]) begin
            ldw <= 48'd0; inqR <= 6'd0; fxs <= 7'd0; inpos <= 47'd1; irl <= 1'b0;
        end else begin
            for (k0 = 0; k0 < 48; k0 = k0 + 1)
                ldw[k0] <= (i_in_valid && in_n && (k0 < 47) && inpos_n[k0 % 47]) || (rdv_p2 && (rdk_p2 == k0 / 6));
            inqR <= {6{i_in_valid && in_n}};
            if (so[S_IN]) inpos <= inpos_n;
            irl <= (ir == 7'd127);
            for (k0 = 0; k0 < 7; k0 = k0 + 1)  fxs[k0] <= rdv_p2 && (rdk_p2 == k0 + 1);
        end
        if (rqx[5]) lwR <= 48'd0;
        else lwR <= {48{s1v}};
        for (k0 = 0; k0 < 56; k0 = k0 + 1) tsR[k0] <= out_n ? (k0 % 7 != 6 && oidx_n == 6 * (k0 / 7) + k0 % 7) : (tN[2:0] == k0 / 7);
        for (k0 = 0; k0 < 24; k0 = k0 + 1) begin
            rpz[k0]  <= (tN[2:0] == lastk) && lm_eq[k0];
            aRm[k0]  <= (qak == lastk) && lm_eq[k0];
            pad1[k0] <= (qak == lastk) && lm_gt[k0];
            padm[k0] <= pad1[k0];
        end
        aL0 <= (qak != 3'd0);
    end
    always @(posedge i_clk) begin
        seam_q <= i_seam_num;
        rdy    <= rq_c ? 1'b1 : in_n;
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
        if (so != (10'd1 << st) || se_r != (r_dp && t >= a_se) || se_d != se_r || frd != r_rd || fwr != r_wr || finR != {7{st == S_IN}}) cbad = 1'b1;
        if (r_rd && rdA != r_ra) cbad = 1'b1;
        if (r_wr && (wra != {si[6:0] - 7'd1, r_wk[2:0]})) cbad = 1'b1;
        if ((in_v && st == S_IN) && rdv_d) cbad = 1'b1;
        if ((st == S_OUT) && nb_full && (!cur_vld || rem < 8'd4) && rdv_d) cbad = 1'b1;
        if (st == S_PREP && (pp_wn != w_img - pend || pp_wl != pp_wn - 8'd1 || pp_nR != nck(w_img) || pp_nC != nck(pp_wn) ||
            {1'b0, pp_lk, 4'd0} + {2'd0, pp_lk, 3'd0} + {4'd0, pp_ll} != {1'b0, pp_wl} || pp_ll >= 8'd24)) cbad = 1'b1;
        for (kd = 0; kd < 24; kd = kd + 1) begin
            if (cpR[kd] != ((r_cp && t[2:0] == kd / 3) || ((st == S_OUT) && nb_full && (!cur_vld || rem < 8'd4)))) cbad = 1'b1;
            if (q0v && rpz[kd] != ((t[2:0] == lastk) && lm_eq[kd])) cbad = 1'b1;
            if (s1v && aRm[kd] != (s1k == lastk && lm_eq[kd])) cbad = 1'b1;
            if (s2v && padm[kd] != (s2k == lastk && lm_gt[kd])) cbad = 1'b1;
        end
        for (kd = 0; kd < 7; kd = kd + 1) if (fxs[kd] != (rdv_d && rdk_d == kd + 1)) cbad = 1'b1;
        for (kd = 0; kd < 48; kd = kd + 1) begin
            if (r_wr && (wsR[kd] != (r_wk[2:0] == kd / 6 && r_wnb) || wpR[kd] != (r_wk[2:0] == kd / 6 && !r_wnb))) cbad = 1'b1;
            if (ldw[kd] != ((in_v && st == S_IN && ic * 6 + il == kd) || (rdv_d && rdk_d == kd / 6))) cbad = 1'b1;
            if (lwR[kd] != s2v) cbad = 1'b1;
        end
        for (kd = 0; kd < 56; kd = kd + 1) begin
            if (tsR[kd] != ((st == S_OUT) ? (kd % 7 != 6 && oidx == 6 * (kd / 7) + kd % 7) : (t[2:0] == kd / 7))) cbad = 1'b1;
        end
        if (s1v && aL0 != (s1k != 3'd0)) cbad = 1'b1;
        if (rotR != {16{(r_dp && !si[7] && t == a_rot) || (st == S_OUT && rbusy && rt == nR)}}) cbad = 1'b1;
        if (st == S_IN && inpos != (47'd1 << (ic * 6 + il))) cbad = 1'b1;
        if (inqR != {6{in_v && st == S_IN}} || (inqR[0] && rdv_d)) cbad = 1'b1;
        if (r_dp && t > 5'd15) cbad = 1'b1;
        if (siN1 != siN[6:0] + 7'd1 || siNm1 != siN[6:0] - 7'd1) cbad = 1'b1;
        if (tN != t_n || siN != si_n || nCL != nC_n || dpL != dp_n || aN_Rm != a_Rm_n || aN_rot != a_rot_n || aN_wst != a_wst_n ||
            aN_wend != a_wend_n || aN_wpre != a_wpre_n || aN_se != a_se_n || aN_dko != a_dko_n || aN_wko != a_wko_n[2:0] ||
            aN_wsel != a_wsel_n || aN_pre != a_pre_n) cbad = 1'b1;
        if (dp_n != (st_n == S_DP) || pre_n != (st_n == S_PRE) || prep_n != (st_n == S_PREP) || in_n != (st_n == S_IN) ||
            inph_n != (st_n == S_IN || st_n == S_TAIL)) cbad = 1'b1;
        if (dp_n && si_n != 8'd0 && wkN != t_n[2:0] + a_wko_n[2:0]) cbad = 1'b1;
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
            if (dp && t < 5'd2) knx <= div24(th[0]);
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
            n_wpre <= B_wend;
            n_se   <= B_ls ? {1'b0, nC} : B_wend + 5'd1;
            n_dko  <= 5'd0 - B_wend;
            n_wko  <= {1'b0, knx} - B_wst;
            n_wsel <= ({1'b0, knx} == B_wst);
            n_pre  <= B_pre;
            if (st == S_PRE) begin          // slot 0: no write-back
                a_Rm <= {1'b0, nR} - 5'd2; a_rot <= {1'b0, nR} - 5'd3; a_wst <= {1'b0, nR} - 5'd2; a_wend <= {1'b0, nR} - 5'd2;
                a_wpre <= {1'b0, nR} - 5'd2; a_se <= {1'b0, nR} - 5'd1; a_dko <= 5'd2 - {1'b0, nR}; a_wko <= 5'd0; a_wsel <= 1'b0; a_pre <= 1'b1;
            end else if (slot_end) begin
                a_Rm <= n_Rm; a_rot <= n_rot; a_wst <= n_wst; a_wend <= n_wend; a_wpre <= n_wpre; a_se <= n_se;
                a_dko <= n_dko; a_wko <= n_wko; a_wsel <= n_wsel; a_pre <= n_pre;
            end
        end
    end

    // ------------------------------------------------------------------ datapath registers
    integer j0, j1;
    reg [TW-1:0]   tnew;                    // row entry leaving T[127] with the new seam's step in slot pins (higher slots cleared)
    reg [1:0]      tdd;                     // step of the row being pushed: 1 = lft, 2 = rgt
    reg            rq_t, prep_d;
    reg  [1:0]     tsd [0:NL-1];
    reg  [1:0]     tm3 [0:NG-1];            // per group of T[127]: % 3 / % 9, registered from the value T[127] takes at this edge
    reg  [3:0]     tm9 [0:NG-1];
    wire [TW-1:0]  tnx127 = tupR[15] ? T[126] : rotR[15] ? T[0] : T[127];
    integer        g1;
    integer        k1;

    always @(posedge i_clk) begin
        for (j0 = 0; j0 < 24; j0 = j0 + 1) begin
            Lr[j0] <= Ln[j0];
            Ur[j0] <= Un[j0];
            Rr[j0] <= Rn[j0];
            dRL9[j0] <= {1'b0, Rr[j0]} - {1'b0, Lr[j0]};
            dUL9[j0] <= {1'b0, Ur[j0]} - {1'b0, Lr[j0]};
            dUR9[j0] <= {1'b0, Ur[j0]} - {1'b0, Rr[j0]};
            qcu[j0] <= absn(dRL9[j0]);
            qdl[j0] <= absn(dUL9[j0]);
            qdr[j0] <= absn(dUR9[j0]);
            sU_r[j0] <= mwr[j0] + {7'd0, qcu[j0]};
            sL_r[j0] <= ((j0 == 0) ? msave : mwr[j0 - 1]) + {7'd0, qcu[j0]} + {7'd0, qdl[j0]};
            sR_r[j0] <= mwr[j0 + 1] + {7'd0, qcu[j0]} + {7'd0, qdr[j0]};
            bs2[j0]  <= best_n[j0] | {15{pad1[j0]}};
        end
        for (j0 = 0; j0 < 24; j0 = j0 + 1) dirr[2*j0 +: 2] <= dir_n[j0];
        for (j0 = 0; j0 < 8; j0 = j0 + 1)           // 3 trits per 5 bits, 5 banks (padding lanes are 0 in dir_n)
            pd[5*j0 +: 5] <= {3'd0, dirr[6*j0 +: 2]} + 5'd3 * {3'd0, dirr[6*j0 + 2 +: 2]} + 5'd9 * {3'd0, dirr[6*j0 + 4 +: 2]};
        // argmin stages (see argmin)
        for (j0 = 0; j0 < 6; j0 = j0 + 1) begin
            f4[j0] <= {bs2[4*j0 + 3] < bs2[4*j0 + 2], bs2[4*j0 + 3] < bs2[4*j0 + 1], bs2[4*j0 + 2] < bs2[4*j0 + 1],
                       bs2[4*j0 + 3] < bs2[4*j0],     bs2[4*j0 + 2] < bs2[4*j0],     bs2[4*j0 + 1] < bs2[4*j0]};
            w4[j0] <= w4n[j0]; w4i[j0] <= w4in[j0];
            w6[j0] <= w4[j0];  w6i[j0] <= w4i[j0];
        end
        for (j0 = 0; j0 < 24; j0 = j0 + 1) v1[j0] <= bs2[j0];
        for (j0 = 0; j0 < 6; j0 = j0 + 1)
            for (j1 = j0 + 1; j1 < 6; j1 = j1 + 1) f6[fidx(j0, j1)] <= w4[j1] < w4[j0];
        yv <= yvn; yi <= yin;
        // bvp / gE / gO reset: gE must be 0 when rq_c releases bE / bO (the first argmin follows S_TAIL, not S_PRE)
        bvp <= rqx[5] ? 4'd0 : {bvp[2:0], s2v && s2row == 7'd127}; bkp[0] <= s2k; for (j0 = 1; j0 < 4; j0 = j0 + 1) bkp[j0] <= bkp[j0 - 1];
        ycv <= yv; yci <= yi; yck <= bkp[3]; ycc <= {bkp[3], 4'd0} + {1'b0, bkp[3], 3'd0} + {3'd0, yi};
        fE <= yv < bE; fO <= yv < bO;
        gE <= !rqx[5] && bvp[3] && !bkp[3][0]; gO <= !rqx[5] && bvp[3] && bkp[3][0];
        mlt <= bO < bE; meq <= bO == bE; mkl <= kO < kE;
        ltlr <= ltl_n; ltrr <= ltr_n;
        for (j0 = 0; j0 < 25; j0 = j0 + 1) mwr[j0] <= mwn[j0];
        if (qav) msave <= mwr[23];
        for (j0 = 0; j0 < 192; j0 = j0 + 1) if (lwR[6*(j0 / 24) + (j0 % 24) / 4]) ML[j0] <= (j0 < 24) ? bs2[j0] : ML[j0 - 24];
        for (j0 = 0; j0 < 192; j0 = j0 + 1) begin
            nb[j0] <= nb_n[j0];
            // old row chunk moves to prv as it is consumed; S_OUT: the output row load (bytes 0..7 are never read from prv there,
            // no read lands in the load cycle: rbusy restarts after it)
            if (cpR[j0 / 8]) prv[j0] <= (j0 < 4) ? hd[j0] : nb[j0];
        end
        if (se_d || isw) begin
            for (j0 = 0; j0 < 4; j0 = j0 + 1) hd[j0] <= nb[j0];
            pl_c <= pl_nn;
        end
        pl_n <= pl_nn;
        for (j0 = 0; j0 < 128; j0 = j0 + 1)
            if (tupR[j0 / 8])      T[j0] <= (j0 == 0) ? tnew : T[(j0 + 127) % 128];
            else if (rotR[j0 / 8]) T[j0] <= T[(j0 + 1) % 128];
        // seam trajectories: the push of row r (cycle after its dec) stores col(r) - col(r + 1) as a trit; row 127 stores 0
        tdd <= dec ? {rgt, lft && !rgt} : 2'd0;
        if (so[S_PREP]) for (k1 = 0; k1 < NL; k1 = k1 + 1) if (pins == k1) tanc[k1] <= bcol;   // bcol = row 0 of the new seam
        rq_t <= i_rst;
        prep_d <= !rq_t && so[S_PREP];
        // decoded steps for the next tc update: in S_PREP those of row 0's entry being pushed (tnew), else those of T[1]
        // (stable for >= 7 cycles before a rotate, and row 1's entry from the first S_PRE cycle on)
        for (k1 = 0; k1 < NL; k1 = k1 + 1)
            if (!so[S_PREP])             tsd[k1] <= trit(tfld(T[1], k1 / 3), k1 % 3);
            else if (pins == k1)         tsd[k1] <= tdd;
            else if (pins < k1)          tsd[k1] <= 2'd0;
            else if (pins / 3 > k1 / 3)  tsd[k1] <= trit(tfld(T[127], k1 / 3), k1 % 3);
            else if (k1 % 3 == 0)        tsd[k1] <= tm3[k1 / 3];
            else                         tsd[k1] <= trit({1'b0, tm9[k1 / 3]}, 2'd1);
        hs[1] <= h1n;
        for (k1 = 2; k1 <= NL - 2; k1 = k1 + 1) hs[k1] <= tins(hs[k1 - 1], tc[k1], k1);
        // tc: next row's columns. S_PREP: row 0, then + step(T[0]) = row 1 (first S_PRE cycle, before any rotate); rotate: + step(T[1]); rows 128 / 129 wrap to rows 0 / 1
        if (rq_t) begin
            ar <= 7'd0; a126 <= 1'b0; a127 <= 1'b0;
            for (k1 = 0; k1 < NL; k1 = k1 + 1) begin tc[k1] <= 8'd255; th[k1] <= 8'd255; end
        end else if (so[S_PREP]) begin
            ar <= 7'd0; a126 <= 1'b0; a127 <= 1'b0;
            for (k1 = 0; k1 < NL; k1 = k1 + 1) begin
                th[k1] <= (k1 < pend) ? th0[8*k1 +: 8] : 8'd255;
                tc[k1] <= (k1 >= pend) ? 8'd255 : (pins == k1) ? bcol : tanc[k1];   // row 0; stepped to row 1 next cycle (row 0's entry is pushed at this edge)
            end
        end else if (prep_d) begin
            for (k1 = 0; k1 < NL; k1 = k1 + 1) if (k1 < pend) tc[k1] <= tstep(tc[k1], tsd[k1]);
        end else if (rotR[0]) begin
            ar <= ar + 7'd1; a126 <= (ar == 7'd125); a127 <= a126;
            for (k1 = 0; k1 < NL; k1 = k1 + 1) begin
                th[k1] <= thn[8*k1 +: 8];
                if (k1 < pend)
                    tc[k1] <= a126 ? tanc[k1] : tstep(a127 ? tanc[k1] : tc[k1], tsd[k1]);
            end
        end
        // remainders of the entry that will sit in T[127] after this edge (for the push re-encode)
        for (g1 = 0; g1 < NG; g1 = g1 + 1) begin tm3[g1] <= tfld(tnx127, g1) % 5'd3; tm9[g1] <= tfld(tnx127, g1) % 5'd9; end
    end
    reg [4:0] tng;
    always @* begin
        tnew = {TW{1'b0}};
        for (g1 = 0; g1 < NG; g1 = g1 + 1) begin
            if (pins / 3 > g1)       tng = tfld(T[127], g1);
            else if (pins / 3 < g1)  tng = 5'd0;
            else case (pins % 3)
                0:       tng = {3'd0, tdd};
                1:       tng = {3'd0, tm3[g1]} + 5'd3 * {3'd0, tdd};
                default: tng = {1'd0, tm9[g1]} + 5'd9 * {3'd0, tdd};
            endcase
            tnew = tnew | ({{TW{1'b0}}, tng} << (5 * g1));
        end
    end
`ifdef SCE_DBG
    // the threshold pipeline must have settled from tc when th loads it at a rotate
    reg [8*NL-1:0] thref; integer tq0;
    always @* begin thref = {8*NL{1'b1}}; for (tq0 = 0; tq0 < NL; tq0 = tq0 + 1) thref = tins(thref, tc[tq0], tq0); end
    always @(posedge i_clk) if (!rq_t && rotR[0] && !so[S_PREP] && !prep_d && thn != thref) $display("TH HAZARD ar %0d @%0t", ar, $time);
`endif

`ifdef SCE_DBG
    // M loop check: every read must see the previous row's chunk k at the tap (and chunk k+1 next to it); the line carries row/chunk tags.
    // Argmin check: every row-127 chunk has been reduced (and none is still in flight) when S_DRN registers the result.
    reg [6:0] lrow [0:7]; reg [2:0] lchk [0:7]; integer mk, tp, ntp;
    always @(posedge i_clk) begin
        if (s2v) begin
            for (mk = 7; mk > 0; mk = mk - 1) begin lrow[mk] <= lrow[mk - 1]; lchk[mk] <= lchk[mk - 1]; end
            lrow[0] <= s2row; lchk[0] <= s2k;
        end
        tp = 0; ntp = 0;
        for (mk = 0; mk < 5; mk = mk + 1) begin if (tpR[mk]) tp = tp | (mk + 3); if (tpR[30 + mk]) ntp = ntp | (mk + 2); end
        for (mk = 5; mk < 30; mk = mk + 1) if (qbv && tpR[mk] != tpR[mk % 5]) $display("M TAP SPLIT @%0t", $time);
        if (qbv && qbrow >= 7'd2 && (tp != {nC} - 1 - qav - s1v - s2v || ntp != tp - 1 || lrow[tp] != qbrow - 7'd1 || lchk[tp] != qbk ||
            (qbk < lastk && (lrow[tp - 1] != qbrow - 7'd1 || lchk[tp - 1] != qbk + 3'd1))))
            $display("M HAZARD row %0d chunk %0d @%0t", qbrow, qbk, $time);
        if (qbv && qbrow == 7'd1 && tpR != 35'd0) $display("M HAZARD row 1 not zero @%0t", $time);
        if (st == S_DRN && dn == DN && (bvp != 4'd0 || gE || gO || qbv || qav || s1v || s2v)) $display("M HAZARD argmin @%0t", $time);
    end
    integer nbot;
    always @(posedge i_clk) begin
        if (st == S_PRE || st == S_IN) nbot = 0;
        if (gE || gO) nbot = nbot + 1;
        if (st == S_DRN && dn == DN && nbot != nC) $display("M HAZARD argmin count %0d @%0t", nbot, $time);
    end
    integer dq;
    always @(posedge i_clk) begin
        if (slot_end && si == 8'd2 && p == 6'd0) begin
            $write("CUR1"); for (dq = 0; dq < 188; dq = dq + 1) $write(" %0d", nb[dq]); $write("\n");
            $write("PRV0"); for (dq = 0; dq < 188; dq = dq + 1) $write(" %0d", prv[dq]); $write("\n");
        end
        if (s2v && s2row == 7'd1 && p == 6'd0) begin
            $write("M1K%0d", s2k); for (dq = 0; dq < 24; dq = dq + 1) $write(" %0d/%0d", bs2[dq], dir_n[dq]); $write("\n");
        end
    end
`endif
endmodule
