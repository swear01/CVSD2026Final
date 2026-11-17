// Seam Carving Engine, architecture v1 (see final/NOTES.md).
// Image: 24 banks of 1024x8, column j -> bank j%24, address row*8 + j/24.
// Back pointers: 5 banks of 1024x8, base-3 packed: 3 cells (0 = up, 1 = left, 2 = right) per 5 bits, same address map.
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
    localparam S_IN = 3'd0, S_PREP = 3'd1, S_DP = 3'd2, S_ARG = 3'd3, S_BT = 3'd4, S_OUT = 3'd5, S_END = 3'd6, S_TAIL = 3'd7, S_DRN = 4'd8;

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
    reg         btd;
    reg  [7:0]  wdp;            // width after removal
    reg  [7:0]  lastj;          // wdp - 1
    reg  [3:0]  nR, nC;         // chunks to read / to compute
    reg  [2:0]  lastk;
    reg  [4:0]  lastl;
    reg  [7:0]  si;             // slot (row being read), 0..128
    reg  [4:0]  t;              // cycle inside the slot
    reg  [3:0]  k0p;            // first chunk to write back for row si-1
    reg  [7:0]  orow;
    reg         rbusy, nb_full, cur_vld;
    reg  [3:0]  rt;
    reg  [7:0]  rem;
    reg  [2:0]  ak;
    reg  [1:0]  dn;             // drain counter for the argmin pipeline
    reg  [16:0] bval;
    reg  [2:0]  bc;
    reg  [2:0]  bg;            // lane = 3*bg + bp
    reg  [1:0]  bp;
    reg  [7:0]  bcol;
    reg  [6:0]  bi;
    reg         bfirst;
    reg         rdv_d;
    reg  [2:0]  rdk_d;
    reg         s1v;
    reg  [2:0]  s1k;
    reg  [6:0]  s1row;
    reg         pv;
    reg  [9:0]  pa_w;
    reg  [39:0] pd;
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
    wire [4:0]  Rs        = last_slot ? 5'd0 : {1'b0, nR};
    wire [4:0]  Wn        = (wrp && si != 8'd0 && k0p < nC) ? {1'b0, nC - k0p} : 5'd0;
    wire        slot_end  = dp && (t >= Rs) && (t + 5'd1 >= Rs + Wn) && (t >= {1'b0, nC});
    wire        dp_rd     = dp && (t < Rs);
    wire        dp_wr     = dp && (t >= Rs) && (t < Rs + Wn);
    wire [4:0]  wk5       = {1'b0, k0p} + t - Rs;
    wire [2:0]  wk        = wk5[2:0];
    wire        in_ph     = (st == S_IN) || (st == S_TAIL);
    wire        c1        = (dp || in_ph) && (si >= 8'd2) && (t < {1'b0, nC});
    wire        out_rd    = (st == S_OUT) && rbusy && (rt < nR);
    wire        img_rd    = dp_rd | out_rd;
    wire [9:0]  rd_addr   = dp ? {si[6:0], t[2:0]} : {orow[6:0], rt[2:0]};
    wire [2:0]  rd_k      = dp ? t[2:0] : rt[2:0];
    reg  [7:0]  th [0:NL-1];                // thresholds of the row being read, 255 = unused
    reg  [7:0]  ti [0:NL-1];                // thresholds of the row being backtraced (before the new seam)
    integer     ti0;
    always @* for (ti0 = 0; ti0 < NL; ti0 = ti0 + 1) begin
        th[ti0] = (ti0 < pend) ? T[0][8*ti0 +: 8]   : 8'd255;
        ti[ti0] = (ti0 < pins) ? T[127][8*ti0 +: 8] : 8'd255;
    end
    wire        out_rowend = (st == S_OUT) && rbusy && (rt == nR);

    wire        out_load  = (st == S_OUT) && !cur_vld && nb_full;
    wire        out_sh4   = (st == S_OUT) && cur_vld && (rem >= 8'd4);
    wire        out_mix   = (st == S_OUT) && cur_vld && (rem < 8'd4) && nb_full;

    wire [7:0]  wn_prep   = w_img - {5'd0, pend};
    wire [7:0]  wl_prep   = wn_prep - 8'd1;
    wire [3:0]  lk_prep   = div24(wl_prep);
    wire [7:0]  ll_prep   = wl_prep - {lk_prep, 4'd0} - {1'b0, lk_prep, 3'd0};

    // ------------------------------------------------------------------ image SRAM
    wire [191:0] iq;
    reg  [191:0] idat;
    reg  [191:0] wdat;
    reg  [23:0]  icen;
    reg          iwen;
    reg  [9:0]   ia;
    integer a0, a1, b0;

    always @* begin                         // write-back data: chunk wk of row si-1 (still in nb in the last slot)
        wdat = 192'd0;
        for (a0 = 0; a0 < 8; a0 = a0 + 1)
            if (wk == a0)
                for (a1 = 0; a1 < 24; a1 = a1 + 1) wdat[8*a1 +: 8] = last_slot ? nb[24*a0 + a1] : prv[24*a0 + a1];
    end

    always @* begin
        icen = {24{1'b1}};
        iwen = 1'b1;
        ia   = rd_addr;
        idat = wdat;
        if (st == S_IN) begin
            iwen = 1'b0;
            ia   = {ir, ic};
            for (b0 = 0; b0 < 24; b0 = b0 + 1) begin
                icen[b0] = !(in_v && (b0 / 4 == il));
                idat[8*b0 +: 8] = in_d[31 - 8*(b0 % 4) -: 8];
            end
        end else if (img_rd) begin
            icen = 24'd0;
        end else if (dp_wr) begin
            icen = 24'd0;
            iwen = 1'b0;
            ia   = {si[6:0] - 7'd1, wk};
        end
    end

    genvar g;
    generate
        for (g = 0; g < 24; g = g + 1) begin : G_IMG
            sram_1024x8_t13 u_img (.Q(iq[8*g +: 8]), .CLK(i_clk), .CEN(icen[g]), .WEN(iwen), .A(ia), .D(idat[8*g +: 8]));
        end
    endgenerate

    // ------------------------------------------------------------------ back-pointer SRAM
    wire [39:0] pq;
    reg  [1:0]  dl;
    reg  [4:0]  gv;
    reg  [2:0]  nc, nca;
    reg  [2:0]  ng;
    reg  [1:0]  np;
    reg  [7:0]  ncol;
    integer r0;

    function [1:0] trit;                    // pos 0..2 of a base-3 group value 0..26
        input [4:0] v;
        input [1:0] ps;
        case (ps)
            2'd0:    trit = v % 3;
            2'd1:    trit = (v / 3) % 3;
            default: trit = v / 9;
        endcase
    endfunction

    always @* begin                         // backtrace step for row bi
        gv = pq[5*bg +: 5];
        dl = trit(gv, bp);
        if (bfirst) dl = 2'd0;
        nc = bc; ng = bg; np = bp; ncol = bcol;
        if (dl == 2'd1) begin
            ncol = bcol - 8'd1;
            if (bp != 2'd0) np = bp - 2'd1;
            else if (bg == 3'd0) begin nc = bc - 3'd1; ng = 3'd7; np = 2'd2; end
            else begin ng = bg - 3'd1; np = 2'd2; end
        end else if (dl == 2'd2) begin
            ncol = bcol + 8'd1;
            if (bp != 2'd2) np = bp + 2'd1;
            else if (bg == 3'd7) begin nc = bc + 3'd1; ng = 3'd0; np = 2'd0; end
            else begin ng = bg + 3'd1; np = 2'd0; end
        end
        nca = bc;                           // address path: only lanes 0 / 23 move the chunk
        if (!bfirst && bg == 3'd0 && bp == 2'd0 && pq[4:0] % 3 == 1) nca = bc - 3'd1;
        if (!bfirst && bg == 3'd7 && bp == 2'd2 && pq[39:35] >= 5'd18) nca = bc + 3'd1;
    end

    wire       bt   = (st == S_BT);
    wire       pcen = !(pv || (bt && bi != 7'd0));
    wire       pwen = !pv;
    wire [9:0] pa   = pv ? pa_w : {bi, nca};

    generate
        for (g = 0; g < 5; g = g + 1) begin : G_PTR
            sram_1024x8_t13 u_ptr (.Q(pq[8*g +: 8]), .CLK(i_clk), .CEN(pcen), .WEN(pwen), .A(pa), .D(pd[8*g +: 8]));
        end
    endgenerate

    // ------------------------------------------------------------------ DP stage 1: costs
    reg  [7:0] cw [0:25];                   // row[24k-1 .. 24k+24]
    reg  [7:0] pw [0:23];
    reg  [7:0] cu_n [0:23];
    reg  [8:0] cl_n [0:23];
    reg  [8:0] cr_n [0:23];
    reg  [7:0] Lp, Rp, Up, dLR, dUL, dUR;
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
            Rp = (t[2:0] == lastk && e1 == lastl) ? hd[0] : cw[e1 + 2];
            dLR = (Rp > Lp) ? Rp - Lp : Lp - Rp;
            dUL = (Up > Lp) ? Up - Lp : Lp - Up;
            dUR = (Up > Rp) ? Up - Rp : Rp - Up;
            cu_n[e1] = dLR;
            cl_n[e1] = {1'b0, dLR} + {1'b0, dUL};
            cr_n[e1] = {1'b0, dLR} + {1'b0, dUR};
        end
    end

    // ------------------------------------------------------------------ DP stage 2a: M neighbours + cost sums
    reg  [15:0] mw [0:24];                  // M[24k .. 24k+24], k = s1k
    reg  [15:0] mwa [0:23];                 // M[24k .. 24k+23], k = ak (argmin read, own mux)
    reg  [15:0] sU_n [0:23], sL_n [0:23], sR_n [0:23];
    reg  [15:0] sU_r [0:23], sL_r [0:23], sR_r [0:23];
    reg         s2v;
    reg  [2:0]  s2k;
    reg  [6:0]  s2row;
    reg  [15:0] mc, ml, mr;
    wire        zm = (s1row == 7'd1);       // row 0 has M = 0
    integer f0, f1, h;

    always @* begin
        for (f1 = 0; f1 < 25; f1 = f1 + 1) mw[f1] = 16'd0;
        for (f1 = 0; f1 < 24; f1 = f1 + 1) mwa[f1] = 16'd0;
        for (f0 = 0; f0 < 8; f0 = f0 + 1) begin
            if (s1k == f0) begin
                for (f1 = 0; f1 < 24; f1 = f1 + 1) mw[f1] = M[24*f0 + f1];
                mw[24] = (f0 == 7) ? 16'd0 : M[(24*f0 + 24) % 192];
            end
            if (ak == f0)
                for (f1 = 0; f1 < 24; f1 = f1 + 1) mwa[f1] = M[24*f0 + f1];
        end
        for (h = 0; h < 24; h = h + 1) begin
            mc = zm ? 16'd0 : mw[h];
            ml = zm ? 16'd0 : (h == 0) ? msave : mw[(h + 24) % 25];
            mr = zm ? 16'd0 : mw[h + 1];
            sU_n[h] = mc + s1cu[h];
            sL_n[h] = ml + s1cl[h];
            sR_n[h] = mr + s1cr[h];
        end
    end

    // ------------------------------------------------------------------ DP stage 2b: min / direction, M write
    reg  [15:0] best_n [0:23];
    reg  [1:0]  dir_n  [0:23];
    integer g2;

    always @* begin
        for (g2 = 0; g2 < 24; g2 = g2 + 1) begin
            best_n[g2] = sU_r[g2];
            dir_n[g2]  = 2'd0;
            if (!(s2k == 3'd0 && g2 == 0) && sL_r[g2] < best_n[g2]) begin best_n[g2] = sL_r[g2]; dir_n[g2] = 2'd1; end
            if (!(s2k == lastk && g2 == lastl) && sR_r[g2] < best_n[g2]) begin best_n[g2] = sR_r[g2]; dir_n[g2] = 2'd2; end
            if (s2k == lastk && g2 > lastl) dir_n[g2] = 2'd0;       // padding lanes (X from the unwritten SRAM cells) must not poison a shared base-3 pointer group
        end
    end

    // argmin over one chunk of the bottom row (leftmost minimum), 3 register stages:
    //   A: mask + 1 compare level -> t1, B: 2 levels -> t2, C: 2 levels -> t3, D: compare with the running best.
    reg  [16:0] av [0:31];
    reg  [4:0]  ai [0:31];
    reg  [16:0] t1v [0:15];  reg [4:0] t1i [0:15];
    reg  [16:0] t2v [0:3];   reg [4:0] t2i [0:3];
    reg  [16:0] t3v;         reg [4:0] t3i;
    reg  [16:0] bv_n [0:15]; reg [4:0] bi_n [0:15];
    reg  [16:0] cv_n [0:3];  reg [4:0] ci_n [0:3];
    reg  [16:0] dv_n;        reg [4:0] di_n;
    reg  v1, v2, v3;
    reg  [2:0] tk1, tk2, tk3;
    reg  [16:0] xv [0:7];    reg [4:0] xi [0:7];
    reg  [16:0] yv [0:1];    reg [4:0] yi [0:1];
    integer q0;

    always @* begin
        for (q0 = 0; q0 < 32; q0 = q0 + 1) begin
            ai[q0] = q0;
            if (q0 < 24 && (ak < lastk || (ak == lastk && q0 <= lastl))) av[q0] = {1'b0, mwa[q0]};
            else av[q0] = 17'h1FFFF;
        end
        for (q0 = 0; q0 < 16; q0 = q0 + 1)                       // stage A -> t1
            if (av[2*q0 + 1] < av[2*q0]) begin bv_n[q0] = av[2*q0 + 1]; bi_n[q0] = ai[2*q0 + 1]; end
            else                         begin bv_n[q0] = av[2*q0];     bi_n[q0] = ai[2*q0];     end
        for (q0 = 0; q0 < 8; q0 = q0 + 1)                        // stage B: 16 -> 8 -> 4
            if (t1v[2*q0 + 1] < t1v[2*q0]) begin xv[q0] = t1v[2*q0 + 1]; xi[q0] = t1i[2*q0 + 1]; end
            else                           begin xv[q0] = t1v[2*q0];     xi[q0] = t1i[2*q0];     end
        for (q0 = 0; q0 < 4; q0 = q0 + 1)
            if (xv[2*q0 + 1] < xv[2*q0]) begin cv_n[q0] = xv[2*q0 + 1]; ci_n[q0] = xi[2*q0 + 1]; end
            else                         begin cv_n[q0] = xv[2*q0];     ci_n[q0] = xi[2*q0];     end
        for (q0 = 0; q0 < 2; q0 = q0 + 1)                        // stage C: 4 -> 2 -> 1
            if (t2v[2*q0 + 1] < t2v[2*q0]) begin yv[q0] = t2v[2*q0 + 1]; yi[q0] = t2i[2*q0 + 1]; end
            else                           begin yv[q0] = t2v[2*q0];     yi[q0] = t2i[2*q0];     end
        if (yv[1] < yv[0]) begin dv_n = yv[1]; di_n = yi[1]; end
        else               begin dv_n = yv[0]; di_n = yi[0]; end
    end

    // ------------------------------------------------------------------ nb fill with on-the-fly seam removal
    // out[O] = stored[O + cnt(O)], cnt(O) = #{i: th[i] <= O}; lane c of chunk rdk_d is output O = 24 rdk_d + c.
    // Sources past lane 23 belong to the next chunk and are patched into lanes 24-NL..23 when that chunk is read.
    reg  [7:0]  cq [0:23];
    reg  [7:0]  fixq [0:NL-1];
    reg         fixv [0:NL-1];
    wire [7:0]  qbase = {rdk_d, 4'd0} + {1'b0, rdk_d, 3'd0};
    reg  [8:0]  dl9;
    reg  [3:0]  cn;
    integer     c0, ci, cm;

    always @* begin
        for (c0 = 0; c0 < 24; c0 = c0 + 1) begin
            cn = 4'd0;
            for (ci = 0; ci < NL; ci = ci + 1) begin
                dl9 = {1'b0, th[ci]} - {1'b0, qbase};
                if (dl9[8] || dl9[7:0] <= c0) cn = cn + 4'd1;
            end
            cq[c0] = iq[8*23 +: 8];
            for (ci = 0; ci <= NL; ci = ci + 1)
                if (cn == ci && c0 + ci <= 23) cq[c0] = iq[8*(c0 + ci) +: 8];
        end
        for (cm = 0; cm < NL; cm = cm + 1) begin
            cn = 4'd0;
            for (ci = 0; ci < NL; ci = ci + 1) begin
                dl9 = {1'b0, th[ci]} - {1'b0, qbase} + 9'd24;
                if (dl9[8] || dl9[7:0] <= 24 - NL + cm) cn = cn + 4'd1;
            end
            fixq[cm] = 8'd0;
            fixv[cm] = (rdk_d != 3'd0) && (24 - NL + cm + cn >= 24);
            for (ci = 0; ci <= NL; ci = ci + 1)
                if (cn == ci && 24 - NL + cm + ci >= 24) fixq[cm] = iq[8*(24 - NL + cm + ci - 24) +: 8];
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
    wire        cp_en = (dp || in_ph) && (si >= 8'd1) && (t < {1'b0, nC});
    reg  [7:0]  pl_nn;
    always @* begin
        pl_nn = pl_n;
        if (st == S_IN) begin
            if (in_v && ic == 3'd7 && il == 3'd4) pl_nn = in_d[7:0];
        end else if (rdv_d) begin
            if (rdk_d == lastk) pl_nn = cq[lastl];
            else if (rdk_d == lastk + 3'd1 && lastl >= 24 - NL && fixv[lastl - (24 - NL)]) pl_nn = fixq[lastl - (24 - NL)];
        end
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

    // ------------------------------------------------------------------ control
    always @(posedge i_clk) begin
        if (i_rst) begin
            st <= S_IN; nseam <= 8'd0;
            ir <= 7'd0; ic <= 3'd0; il <= 3'd0;
            p <= 6'd0; w_img <= 8'd188; pend <= 3'd0; pins <= 3'd0; wrp <= 1'b0; btd <= 1'b0;
            si <= 8'd0; t <= 5'd8; k0p <= 4'd0; isw <= 1'b0;
            wdp <= 8'd188; lastj <= 8'd187; nR <= 4'd8; nC <= 4'd8; lastk <= 3'd7; lastl <= 5'd19;
            orow <= 8'd0; rbusy <= 1'b0; rt <= 4'd0; nb_full <= 1'b0; cur_vld <= 1'b0; rem <= 8'd0;
            ak <= 3'd0; bval <= 17'h1FFFF; bi <= 7'd0; bfirst <= 1'b0;
            rdv_d <= 1'b0; v1 <= 1'b0; v2 <= 1'b0; v3 <= 1'b0; s1v <= 1'b0; s2v <= 1'b0; pv <= 1'b0; ov <= 1'b0; in_v <= 1'b0;
        end else begin
            rdv_d <= img_rd;
            rdk_d <= rd_k;
            s1v   <= c1;
            s1k   <= t[2:0];
            s1row <= si[6:0] - 7'd1;
            s2v   <= s1v;
            s2k   <= s1k;
            s2row <= s1row;
            pv    <= s2v;
            pa_w  <= {s2row, s2k};
            v1 <= (st == S_ARG); tk1 <= ak; v2 <= v1; tk2 <= tk1; v3 <= v2; tk3 <= tk2;
            if (v3 && t3v < bval) begin
                bval <= t3v; bc <= tk3; bg <= t3i / 3; bp <= t3i % 3;
                bcol <= {tk3, 4'd0} + {1'b0, tk3, 3'd0} + {3'd0, t3i};
            end
            ov    <= 1'b0;
            in_v  <= i_in_valid && (st == S_IN);
            in_d  <= i_in_data;
            btd   <= bt;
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
                S_TAIL: if (t == {1'b0, nC} && s1v) begin st <= S_ARG; ak <= 3'd0; bval <= 17'h1FFFF; end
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
                    st <= ({2'd0, p} == nseam) ? S_OUT : S_DP;
                end
                S_DP: begin
                    t <= slot_end ? 5'd0 : t + 5'd1;
                    if (slot_end) begin
                        si  <= si + 8'd1;
                        k0p <= div24(th[0]);
                        if (last_slot) begin st <= S_ARG; ak <= 3'd0; bval <= 17'h1FFFF; end
                    end
                end
                S_ARG: begin
                    pins <= wrp ? 3'd0 : pend;
                    ak <= ak + 3'd1;
                    if (ak == lastk) begin st <= S_DRN; dn <= 2'd0; end
                end
                S_DRN: begin
                    dn <= dn + 2'd1;
                    if (dn == 2'd2) begin st <= S_BT; bi <= 7'd127; bfirst <= 1'b1; end
                end
                S_BT: begin
                    bc <= nc; bg <= ng; bp <= np; bcol <= ncol; bfirst <= 1'b0; bi <= bi - 7'd1;
`ifdef SCE_DBG
                    $display("SEAM p=%0d row=%0d col=%0d", p, bi, ncol);
`endif
                    if (bi == 7'd0) begin p <= p + 6'd1; if (wrp) w_img <= wdp; pend <= (wrp ? 3'd0 : pend) + 3'd1; st <= S_PREP; end
                end
                S_OUT: begin
                    if (!rbusy && !nb_full && orow != 8'd128) begin
                        rbusy <= 1'b1; rt <= 4'd0;
                    end else if (rbusy) begin
                        rt <= rt + 4'd1;
                        if (rt == nR) begin rbusy <= 1'b0; nb_full <= 1'b1; orow <= orow + 8'd1; end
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

    // ------------------------------------------------------------------ datapath registers
    integer j0;
    reg [8*NL-1:0] tnew;
    reg [NL-1:0]   tle;
    integer        n0;

    always @(posedge i_clk) begin
        for (j0 = 0; j0 < 24; j0 = j0 + 1) begin
            s1cu[j0] <= cu_n[j0];
            s1cl[j0] <= cl_n[j0];
            s1cr[j0] <= cr_n[j0];
        end
        for (j0 = 0; j0 < 8; j0 = j0 + 1)           // 3 pointers (trits) per 5 bits
            pd[5*j0 +: 5] <= dir_n[3*j0] + 3 * dir_n[3*j0 + 1] + 9 * dir_n[3*j0 + 2];
        for (j0 = 0; j0 < 16; j0 = j0 + 1) begin t1v[j0] <= bv_n[j0]; t1i[j0] <= bi_n[j0]; end
        for (j0 = 0; j0 < 4; j0 = j0 + 1) begin t2v[j0] <= cv_n[j0]; t2i[j0] <= ci_n[j0]; end
        t3v <= dv_n; t3i <= di_n;
        for (j0 = 0; j0 < 24; j0 = j0 + 1) begin sU_r[j0] <= sU_n[j0]; sL_r[j0] <= sL_n[j0]; sR_r[j0] <= sR_n[j0]; end
        if (s1v) msave <= mw[23];
        if (s2v)
            for (j0 = 0; j0 < 192; j0 = j0 + 1) if (j0 / 24 == s2k) M[j0] <= best_n[j0 % 24];
        for (j0 = 0; j0 < 192; j0 = j0 + 1) begin
            nb[j0] <= nb_n[j0];
            if (cp_en && j0 / 24 == t[2:0]) prv[j0] <= (j0 < 4) ? hd[j0] : nb[j0];   // old row chunk moves to prv as it is consumed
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
            for (j0 = 0; j0 < 4; j0 = j0 + 1) hd[j0] <= isw ? nb[j0] : nb_n[j0];
            pl_c <= pl_nn;
        end
        pl_n <= pl_nn;
        if (btd) begin
            T[0] <= tnew;
            for (j0 = 1; j0 < 128; j0 = j0 + 1) T[j0] <= T[j0 - 1];
        end else if ((slot_end && !last_slot) || out_rowend) begin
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
