`define M_PQO
`define M_CP
`define M_ICEN
`define M_PA
// Seam Carving Engine, architecture v1 (see final/NOTES.md).
// Image: 24 banks of 1024x8, column j -> bank j%24, address row*8 + j/24.
// Back pointers: 5 banks of 1024x8, base-3: 3 cells (trits 0 = up, 1 = left, 2 = right) per 5 bits. Word {m, h} (m = row / 2,
// h = 12-column half) holds the half of row 2m (bits 19..0) and of row 2m + 1 (bits 39..20): the backtrace decodes two rows per cycle.
// One DP pass per seam, one "slot" per row i:
//   - read row i, dropping the pending seams' pixels on the fly into the 24-byte stream chunk sq
//   - write the compacted row i-1 (prv) back from the seam chunk onwards
//   - compute DP row i as it streams in (chunk k once stored chunk k+1 has landed: its first byte is the R neighbour and it
//     patches k's last lanes) against row i-1 (prv); prv chunk k takes row i's chunk k in that cycle.
// prv is the only row buffer. Column 0's L neighbour wraps to the row's last pixel, which lands last: column 0 is computed
// with |R-L| = 0 (U and R both carry |R-L|, so the direction does not depend on it) and the missing |p1 - plast| (cz) is
// added where row i+1 reads M(i, 0) and in the argmin.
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
    reg         pm, pw8, pr1, pr1q, decq;   // GPT30-2.2: prefix mode / pass 8 / passes 9..12 (origin +4)
    reg  [7:0]  bmn, bmx;                // BT column bounds of the pending seams (pm enable)
    reg  [7:0]  w_img;          // width stored in SRAM (still holding the pending seam if rm)
    reg  [PW-1:0] pend;           // seams found but not yet written back (T holds their thresholds)
    reg  [PW-1:0] pins;           // pending seams that existed before the seam being backtraced
    reg         wx;             // write-back pass whose last stored chunk is full (w = 24k): nR = nck(w), no spare read for orec, banks 20..23 free in the chunk lastk write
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
    reg         rbusy, rowin, cur_vld;  // S_OUT: read burst / next row's chunk 0 is in prv / a row is in the gearbox
    // GPT30-2.1 seam store (ovb backtrace): row 2m's column in bank 0, row 2m + 1's in bank 4, chunk 7 of row 2m (free at width <= 168)
    wire        sv_lo, sv_up, sv_dn;
    reg         svw0, svw4;   reg [7:0] svd0, svd4;
    reg         svq0, svq4;   reg [7:0] svqd0, svqd4;   reg [5:0] svqm;   // seam store queued at BT commit, written one cycle later
    reg  signed [8:0] ds, ds_n;   reg [3:0] skm;   integer skx, skc;   // ds = rem - oq; skm[x] = (rem <= oq + x), registered ahead of the gearbox
    reg         sv_rd, sreq, sx1, sx2, sx3, srp1, srp2, srp3;
    reg  [7:0]  osn, oq;                    // osn: skipped column of the next row (side read) / oq: wout - skipped column of this row
    reg  [3:0]  rt;
    reg  [7:0]  rem;
    reg  [7:0]  wout;           // output width (wdp, less the skipped seam when skp)
    reg         skp;            // output pass skips seam nseam - 1 (its columns in IMG chunk 7)
    reg  [3:0]  dn;             // drain counter for the argmin pipeline
    localparam  DN = 4'd8;      // last S_DRN cycle: the argmin (bh/bl/bcol) is registered at its end
    reg  [3:0]  bh;             // backtrace: 12-column half of the current column
    reg  [11:0] bl;             // one-hot lane inside half bh
    reg  [7:0]  bcol;
    reg         iss;            // backtrace: still issuing pointer reads
    reg  [5:0]  ra;             // next row pair to issue (always in half bh until a decode crosses a half boundary)
    reg         tv0, tv1, tv2, tv3;  // tags of the four pointer-read stages (address reg / SRAM Q / pqr / pair composite)
    reg  [5:0]  tp0, tp1, tp2, tp3;  // row pair of each stage
    reg         tl0, tl1, tl2, tl3;  // lower row (2m) only: re-read after the upper row crossed a half boundary
    reg         rdv_p1, rdv_p2, rdv_d;          // read issued 3 cycles ago (pin flop, SRAM, iqr)
    reg  [2:0]  rdk_p1, rdk_p2, rdk_d;
    reg         frl_q;                  // = rdv_d && rdk_d == lastk && nRC (frl_n), compared one cycle early
    reg         frm_r;                  // = frm_n (rdv_p2 && rdk_p2 != 0), registered one cycle early
    integer     kq;
    reg  [6:0]  frm_oh;                 // one-hot: frm_n && rdk_p2 - 1 == e
    reg         k7p2;                           // rdk_p2 == hk
    reg  [2:0]  hk;                             // nR - 1: last chunk read, lanes 20..23 beyond the stored row (nR = nck(w + 4))
    reg         q0v, qav, s1v, s2v, s3v;
    reg  [2:0]  q0k, qak, s1k, s2k, s3k;
    reg  [6:0]  q0row, qarow, s1row, s2row, s3row;
`ifdef M_PA
    reg  [9:0]  pa0; reg pa1b; reg pcen0, pwen0;     // pa_r[1] = {pa0[9:1], pa1b}; pcen_r / pwen_r copies are identical
    wire [9:0]  pa_r [0:1]; wire pcen_r [0:1], pwen_r [0:1];
    assign pa_r[0] = pa0; assign pa_r[1] = {pa0[9:1], pa1b};
    assign pcen_r[0] = pcen0; assign pcen_r[1] = pcen0; assign pwen_r[0] = pwen0; assign pwen_r[1] = pwen0;
`else
    reg  [9:0]  pa_r [0:1];     // pointer SRAM pins, all registered, one copy per group of 3 macros
    reg         pcen_r [0:1], pwen_r [0:1];
`endif
    reg  [31:0] pqr;            // pointer Q
`ifdef M_PQO
    wire [31:0] pqo;            // = iqr[191:160]: same D (iq) and CK, the copy was redundant
`else
    reg  [31:0] pqo;            // image banks 20..23 Q (overflow bits, see oh1)
`endif
    wire [35:0] pqw;
    reg  [31:0] pd;             // pointer write data: {group 1, group 0} 16 bits each (low 16 bits of a row half)
    reg  [31:0] oacc, orec;     // overflow bits (bits 17..16 of each half): [16 grp + 2 k +: 2], of the row being written / of the last finished row
    reg         s3l;            // s3k == lastk, registered off the lastk fanout
    reg  [6:0]  ovrow;          // image row that orec goes to (chunk 7, banks 20..23)
    reg         orv;            // orec waiting for a free cycle of banks 20..23
    reg  [2:0]  nh0, nh1;  reg hp0, hp1, hp2;  // half / 2 and half parity of the reads in flight (overflow select / group swap)
    reg  [15:0] oh1;            // one-hot overflow slot {group, k} of the row 2m + 1 half of the word in pqr / pqo
    reg  [5:0]  tp3p1;          // tp3 + 1
    reg  [3:0]  o_cen;  reg o_wen;  reg [9:0] o_a, o_a2;   // pins of image banks 20..21 / 22..23
    reg         ovf_go;         // orec is written this cycle
    reg  [1:0]  tsv;            // step of row 2m + 2 saved when it crossed a half boundary (pushed with row 2m + 1)
    reg  [47:0] dirr;           // dir_n registered (s3), 2 bits per lane
    reg  [31:0] od;
    reg  [31:0] in_d;           // input registered once: the testbench drives on the clock edge
    reg         in_v;
    wire        ov;
    reg         isw;            // the cycle after a row's last input word (its last chunk is computed)

    wire [7:0]  sq  [0:23];     // stream chunk: the last chunk landed (SRAM read with seams removed, or input words)
    wire [7:0]  prv [0:191];   // latch file (g_prv): written from cwr in the cycle after the fire
    reg  [7:0]  lpv, p0r, p1r;  // last lane of the previous chunk, row pixels 0 and 1 (captured with chunk 0)
    reg  [7:0]  cz;             // |p1 - plast| of the last row computed (the |R-L| term column 0 was computed without)
    localparam MW = 15;        // M width (ML / FL / shadow follow it)
    wire [MW-1:0] ML  [0:23];    // M line: entry e (lanes 24e..24e+23) = the e-th most recently written chunk. 15 bits: U is always
                                // legal and dRL <= 255, so M <= 255 r and every candidate <= 32,640 < 15'h7fff
    reg  [14:0] msave;
    reg  [TW-1:0] T [0:127];    // per row: base-3 steps of the pending seams (seam k = trit k % 3 of group k / 3: 0 none, 1 col+1, 2 col-1 going down)
    reg  [7:0]  qcu [0:23];     // qa: R-L, U-L, U-R in ones' complement magnitude (d ^ sign); |d| = q + sign, the signs are
    reg  [7:0]  qdl [0:23];     // carry-ins of the s1 sums (L costs |R-L| + |U-L|, R |R-L| + |U-R|)
    reg  [7:0]  qdr [0:23];
    reg  [23:0] qcs, qls, qrs;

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
    // Slot schedule of slot si (nR = stored chunks per row): reads of row si chunks 0..J-1, the write-back of row si-1 (chunks
    // knx..nC-1 from prv, Wn cycles), then reads of chunks J..nR-1; slot_end is the last read (the T rotate is at that edge).
    // Row si is computed as it lands: out chunk c fires (DP + prv load) when stored chunk c+1 is in iqr, i.e. 3 cycles after
    // its read (the last chunk one cycle after its own read when there is no stored chunk after it), and prv chunk c holds
    // row si-1 until that fire. A write of chunk k needs its fire in the previous slot done: J = max(0, knx + 5 - nR) <= knx
    // (row si's chunks >= knx fire after the write block). Slot 128 only writes row 127 (t = J.., at least 5 cycles: row 127's
    // last chunk reaches q0 by t = 4). A slot is nR + Wn cycles (slot 128: max(5, J + Wn)).
    // The per-slot constants are registers: knx (first chunk changed by the seam, from th[0] of row si) is taken in t = 0..1,
    // then three small stages (A, B, C) derive the next slot's schedule, and slot_end copies it into the active set (a_*).
    // slot_end is at t >= 6 and the last C stage is visible at t = 4. Slot 0 gets its constants in S_PRE (no write-back).
    wire        slot_end  = se_r;
    wire        pre_ph    = so[S_PRE];
    reg         frd, fwr;                    // img_rd / dp_wr, registered ahead
    reg  [9:0]  rdA, wra;                    // image read address / write-back address {si - 1, wk}, registered ahead
    wire        dp_wr     = fwr;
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
    reg  [NL-1:0] pmk, pmg;                 // slot < pins / slot > pins, registered (pins is set in S_ARG, long before S_PREP uses th0)
    integer pmi;
    always @(posedge i_clk) for (pmi = 0; pmi < NL; pmi = pmi + 1) begin pmk[pmi] <= (pmi < pins); pmg[pmi] <= (pmi > pins); end
    function [8*NL-1:0] tinm;               // tins with the slot masks (slot < m / slot > m) precomputed
        input [8*NL-1:0] l; input [7:0] c; input [NL-1:0] mk; input [NL-1:0] mg;
        reg [8*NL-1:0] tl; reg [NL-1:0] tle; integer i;
        begin
            for (i = 0; i < NL; i = i + 1) begin tl[8*i +: 8] = mk[i] ? l[8*i +: 8] : 8'd255; tle[i] = (tl[8*i +: 8] <= c); end
            for (i = 0; i < NL; i = i + 1)
                if (mg[i])                      tinm[8*i +: 8] = 8'd255;
                else if (tle[i])                tinm[8*i +: 8] = tl[8*i +: 8];
                else if (i == 0 || tle[i - 1])  tinm[8*i +: 8] = c;
                else                            tinm[8*i +: 8] = tl[8*(i - 1) +: 8] - 8'd1;
        end
    endfunction
    // tinm with its masked inputs registered: th and pmk hold through BT, so tlr / tlmr (sampled every cycle) equal pmk ? th : 255 (and - 1) at pa
    reg  [8*NL-1:0] tlr, tlmr;
    integer tli;
    always @(posedge i_clk) for (tli = 0; tli < NL; tli = tli + 1) begin
        tlr[8*tli +: 8]  <= pmk[tli] ? th[tli] : 8'd255;
        tlmr[8*tli +: 8] <= (pmk[tli] ? th[tli] : 8'd255) - 8'd1;
    end
    function [8*NL-1:0] tinr;
        input [8*NL-1:0] tl; input [8*NL-1:0] tm; input [7:0] c; input [NL-1:0] mg;
        reg [NL-1:0] tle; integer i;
        begin
            for (i = 0; i < NL; i = i + 1) tle[i] = (tl[8*i +: 8] <= c);
            for (i = 0; i < NL; i = i + 1)
                if (mg[i])                      tinr[8*i +: 8] = 8'd255;
                else if (tle[i])                tinr[8*i +: 8] = tl[8*i +: 8];
                else if (i == 0 || tle[i - 1])  tinr[8*i +: 8] = c;
                else                            tinr[8*i +: 8] = tm[8*(i - 1) +: 8];
        end
    endfunction
    wire        ovb = (pins == NL);         // this backtrace's seam is the 5th pending one: kept out of th / tc / T (skipped at output)
    wire [8*NL-1:0] th0 = ovb ? tlr : tinr(tlr, tlmr, bcol, pmg);
    reg  [8*NL-1:0] thl;                    // th as pa loads it (row 0 of the next pass); DP t0 reads it before th holds it
    integer thj;
    always @* for (thj = 0; thj < NL; thj = thj + 1) thl[8*thj +: 8] = (thj < pend) ? th0[8*thj +: 8] : 8'd255;
    // div24(thl[7:0]) without the tinm compare: th0[0] = pmg[0] ? 255 : min(pmk[0] ? th[0] : 255, bcol), div24 is monotonic
    wire [3:0] kxt = div24(th[0]), kxb = div24(bcol);
    wire [3:0] knx0 = (pend == 0 || pmg[0]) ? 4'd7 : (pmk[0] && (ovb || kxt < kxb)) ? kxt : kxb;

`ifdef M_CP
    reg  [7:0]  cpAg, cpBg;
    wire [23:0] cpA, cpB;
    genvar m8ci;
    generate for (m8ci = 0; m8ci < 24; m8ci = m8ci + 1) begin : G_CP assign cpA[m8ci] = cpAg[m8ci / 3]; assign cpB[m8ci] = cpBg[m8ci / 3]; end endgenerate
`else
    reg  [23:0] cpA, cpB;
`endif
    //                 // cpR = cpA | cpB & ivR: i_in_valid is registered alone (ivR), off the 1.0 ns input-delay path
    reg         ivR;
    wire [23:0] cpR = cpA | (cpB & {24{ivR}});                         // prv load per 8 bytes (j / 8): a chunk fires (fk == j / 24)
`ifdef M_T
`ifndef NT
`define NT 4
`endif
    reg  [`NT-1:0] tupG, rotG, rpG;   // `NT copies of the identical tupR / rotR / rot_pre bits (16 / 16 / 8 before)
    wire [15:0] tupR, rotR;
    genvar m8ti;
    generate for (m8ti = 0; m8ti < 16; m8ti = m8ti + 1) begin : G_T assign tupR[m8ti] = tupG[m8ti * `NT / 16]; assign rotR[m8ti] = rotG[m8ti * `NT / 16]; end endgenerate
`else
    reg  [15:0] tupR, rotR;
`endif
    //                // T push of two rows / rotate (not tup), per 8 rows

    // S_PREP constants, precomputed during S_BT from the values w_img / pend take at bt_done (stable for >= 127 cycles before it)
    reg  [7:0]  pp_wn0, pp_wn, pp_wl0, pp_wl, pp_ll;   reg [3:0] pp_nR0, pp_nR, pp_nC, pp_lk;   reg pp_x0, pp_x;   reg pp_s0, pp_s;   reg stp;   // stp: stripe pass (GPT29-1)
    wire [7:0]  pp_w   = wrp ? wdp : w_img;
    wire [PW-1:0] pp_pe = (wrp ? {PW{1'b0}} : pend) + 1'b1;
    // GPT30-2.1 (nseam % 4 == 0 and >= 28: output width a multiple of 4, stored width <= 165): the last write-back moves to pass nseam - 5 (3 seams), passes
    // nseam - 5 .. nseam - 1 stay pending (5): the stream drops 4 (NL) of them and the output gearbox skips the last (ovb)
    wire        ovok    = (nseam[1:0] == 2'd0) && (nseam >= 8'd32);   // stored width 193 - nseam <= 161: chunk 7 free, no GPT28-4 tail width; nseam 28 would write back at pass 23, inside a GPT29-1 stripe group
    wire [7:0]  pp_p1   = {2'd0, p} + 8'd1;
    wire        pp_wrn  = (pp_p1 != nseam) && (((pp_pe == NL) && !(ovok && pp_p1 + 8'd1 == nseam)) ||
                                               (ovok && pp_pe == NL - 1 && pp_p1 + 8'd5 == nseam));   // the next pass writes back
    wire        pp_ov   = (pp_pe > NL);
    wire [PW-1:0] pp_pd = pp_ov ? NL : pp_pe;
    reg         pp_ov0, pp_ovq;   reg [7:0] pp_wo;
    always @(posedge i_clk) begin
        pp_wn0 <= pp_w - pp_pd;   pp_ov0 <= pp_ov;   pp_ovq <= pp_ov0;   pp_wo <= pp_wn0 - {7'd0, pp_ov0};   pp_nR0 <= pp_wrn ? nck(pp_w) : nck(pp_w + 8'd4);   pp_x0 <= pp_wrn && (nck(pp_w) != nck(pp_w + 8'd4));   pp_s0 <= !pp_wrn && (pp_w == 8'd168);   // one read more when the last chunk uses lanes 20..23: that read frees banks 20..23 for orec
        pp_wn  <= pp_wn0;   pp_wl0 <= pp_wn0 - 8'd1;   pp_nC <= nck(pp_wn0);   pp_nR <= pp_nR0;   pp_x <= pp_x0;   pp_s <= pp_s0;
        pp_wl  <= pp_wl0;   pp_lk  <= div24(pp_wl0);
        pp_ll  <= pp_wl - {pp_lk, 4'd0} - {1'b0, pp_lk, 3'd0};
    end

    // ------------------------------------------------------------------ image SRAM
    wire [191:0] iq;
    reg  [191:0] idat_c;
    reg  [7:0]   cwr [0:25];                // q0: cw registered (lane lastl + 2 of the last chunk replaced by pixel 0: R wraps); write-back data              // icen/iwen/ia are flops, D is idat_c (its sources in_dd / finD / wpR lag one cycle so it matches
                                            // the registered controls); Q is registered into iqr: 2 cycles more read latency
    reg  [23:0]  icen_c;
    reg          iwen_c;
    reg  [9:0]   ia_c;
    reg  [191:0] iqr;
    reg          k7p2d;                 // k7p2 one cycle on: lanes 20..23 of the last chunk lie beyond the stored row (banks 20..23 may be writing orec), zero in iqm
    reg  [4:0]   osa, osb;   // one-hot Q select of orow_i / orow_i2 (bit 4 = legacy)
`ifdef M_PQO
    integer sq9;   reg [15:0] pqo_l, pqo_h;
    always @* begin
        pqo_l = {16{osa[4]}} & iqr[175:160];   pqo_h = {16{osb[4]}} & iqr[191:176];
        for (sq9 = 0; sq9 < 4; sq9 = sq9 + 1) begin pqo_l = pqo_l | ({16{osa[sq9]}} & iqr[64 + 16*sq9 +: 16]); pqo_h = pqo_h | ({16{osb[sq9]}} & iqr[128 + 16*sq9 +: 16]); end
    end
    assign pqo = {pqo_h, pqo_l};
`endif
    // GPT28-4: from width 180 on, an odd row's chunk-7 tail (w - 168 bytes) sits at banks 20 - tail .. 19 (offset 8 / 12 / 16 at
    // stored width 180 / 176 / 172), an even row's at banks 0 .. tail - 1. ro*d = this read is such an odd tail (with iqr).
    reg          ro8p, ro12p, ro16p, ro8d, ro12d, ro16d, rq12p, rq12d;
    reg          w184r, w180r, w176r, w172r;
    reg  [159:0] iqlo;
    integer      rb;
    always @* begin
        iqlo = iqr[159:0];
        if (pr1q) for (rb = 0; rb < 20; rb = rb + 1) iqlo[8*rb +: 8] = iqr[8*(rb + 4) +: 8];
        if (pr1q && k7p2d) iqlo[159:128] = 32'd0;     // lanes 16..19 = banks 20..23 (orec)
        for (rb = 4; rb < 8; rb = rb + 1) if (rq12d) iqlo[8*rb +: 8] = iqr[8*(rb + 12) +: 8];
        for (rb = 0; rb < 12; rb = rb + 1) if (ro8d)  iqlo[8*rb +: 8] = iqr[8*(rb + 8) +: 8];
        for (rb = 0; rb < 8;  rb = rb + 1) if (ro12d) iqlo[8*rb +: 8] = iqr[8*(rb + 12) +: 8];
        for (rb = 0; rb < 4;  rb = rb + 1) if (ro16d) iqlo[8*rb +: 8] = iqr[8*(rb + 16) +: 8];
    end
    wire [191:0] iqm = {k7p2d ? 32'd0 : pr1q ? iqr[31:0] : iqr[191:160], iqlo};
    reg  [31:0]  in_dd;
    reg  [5:0]   finD;
    reg  [2:0]   wk_d;
`ifdef M_ICEN
    reg  [5:0]   icenG;                  // [0..4]: banks 4g..4g+3; [5]: banks 20..23 (o_cen)
    wire [23:0]  icen;
    genvar m8ni;
    generate for (m8ni = 0; m8ni < 24; m8ni = m8ni + 1) begin : G_ICEN assign icen[m8ni] = icenG[m8ni / 4]; end endgenerate
`else
    reg  [23:0]  icen;
`endif
    reg          ovw_r, ovs_r;  reg [127:0] od_r;   // orec (banks 20..23) / stripe (banks 8..23) written this cycle; data of banks 8..23
    wire [191:0] idw = {ovw_r ? od_r[127:96] : idat_c[191:160], ovs_r ? od_r[95:0] : idat_c[159:64], idat_c[63:0]};
    // GPT29-1 stripe (stp): rows 4g + j (j = 0..3) go to word {g, 00, 7}: bits 15..0 at banks 8 + 2j..9 + 2j, bits 31..16 at banks
    // 16 + 2j..17 + 2j, written on the dummy chunk-7 read of row 4g + 4 (group 31 = rows 124..126: row 127). Slot 3 is orec.
    reg  [31:0]  os0, os1, os2;
    wire         ovs_go = stp && img_rd && rd_k == 3'd7 && ovrow[1:0] == 2'd2;
    wire [9:0]   ovs_a  = {ovrow[6:2], 5'd7};
    wire         sbt, bst, slg;   wire [6:0] oi1, oi21;   reg slj0, slj1;   wire [9:0] sba, sba2;   wire [31:0] os0_d, os1_d, os2_d, os3_d;   wire [1:0] sbl, sbl2;   reg rsh_a, rsh_p1, rsh_p2;   // rsh: short flag of the read in flight; wires assigned after bt/issue/orow_i/orl   // stripe read in BT: banks 8..15 at orow_i's word, banks 16..23 at orow_i2's
    reg  [1:0]   sbj0, sbj1, sbk0, sbk1;   // row-in-group of orow_i / orow_i2, piped to iqr; one-hot select
`ifdef M_IA
    reg          iwen_s; reg [9:0] ia_s;     // one copy for banks 0..19 (was 4)
    wire         iwen [0:4]; wire [9:0] ia [0:5];
    reg          iwen4_r; reg [9:0] ia4_r, ia5_r;
    assign iwen[0] = iwen_s; assign iwen[1] = iwen_s; assign iwen[2] = iwen_s; assign iwen[3] = iwen_s; assign iwen[4] = iwen4_r;
    assign ia[0] = ia_s; assign ia[1] = ia_s; assign ia[2] = ia_s; assign ia[3] = ia_s; assign ia[4] = ia4_r; assign ia[5] = ia5_r;
`else
    reg          iwen [0:5];             // one copy per 4-bank group (icenG's groups); [5] = banks 20..23
    reg  [9:0]   ia   [0:6];             // [5] = banks 20..21, [6] = banks 22..23
    // GPT28-4 merged tail write: row r's chunk-7 write (compactions 12 / 16) is held here and rides row r + 1's chunk-7 read
    reg          wr8, wr12, wr16, mwd, fmw, bufS16;
    reg  [4:0]   bufG;                   // 4-bank groups the held tail writes
    reg  [9:0]   bufA;
    reg  [7:0]   bufD [0:7];
    wire         mw_c = img_rd && fmw;
`endif
    integer a0, a1, b0, ig;

    reg  [6:0]   finR;                      // st == S_IN: [0..5] idat lanes / 4, [6] icen / iwen / ia
    always @* begin
        icen_c = {24{1'b1}};
        iwen_c = 1'b1;
        ia_c   = rd_addr;
        for (b0 = 0; b0 < 24; b0 = b0 + 1)
            idat_c[8*b0 +: 8] = finD[b0 / 4] ? in_dd[31 - 8*(b0 % 4) -: 8] : pw8 ? cwr[(b0 + 20) % 24 + 1] : cwr[b0 + 1];
        if (svw0) idat_c[7:0] = svd0;
        if (svw4) idat_c[39:32] = svd4;
        for (b0 = 8;  b0 < 20; b0 = b0 + 1) if (wr8)  idat_c[8*b0 +: 8] = cwr[b0 - 7];     // odd tail written at offset 8 / 12 / 16
        for (b0 = 12; b0 < 20; b0 = b0 + 1) if (wr12) idat_c[8*b0 +: 8] = cwr[b0 - 11];
        for (b0 = 16; b0 < 20; b0 = b0 + 1) if (wr16) idat_c[8*b0 +: 8] = cwr[b0 - 15];
        if (mwd) begin
            for (b0 = 0;  b0 < 8;  b0 = b0 + 1) if (bufG[b0 / 4]) idat_c[8*b0 +: 8] = bufD[b0];
            for (b0 = 12; b0 < 16; b0 = b0 + 1) if (bufG[3]) idat_c[8*b0 +: 8] = bufD[b0 - 12];
            for (b0 = 16; b0 < 20; b0 = b0 + 1) if (bufG[4]) idat_c[8*b0 +: 8] = bufS16 ? bufD[b0 - 16] : bufD[b0 - 12];
        end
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
`ifdef SCE_DBG
    always @(posedge i_clk) begin
        if ((svq0 || svq4) && (finR[6] || img_rd || dp_wr || mw_c || sv_rd || !icen_c[0] || !icen_c[4])) $display("SV HAZARD Q %0t", $time);
        if (sv_rd && (finR[6] || img_rd || dp_wr || mw_c || svq0 || svq4 || svw0 || svw4)) $display("SV HAZARD R %0t", $time);
        if (st == S_OUT && cur_vld && skp) for (skc = 0; skc < 4; skc = skc + 1)
            if (skm[skc] !== ({1'b0, rem} <= {1'b0, oq} + skc)) $display("SKM MISMATCH %0t", $time);
    end
`else
`ifdef SEAMD
    always @(posedge i_clk) begin
        if ((svq0 || svq4) && (finR[6] || img_rd || dp_wr || mw_c || sv_rd || !icen_c[0] || !icen_c[4])) $display("SV HAZARD Q %0t", $time);
        if (sv_rd && (finR[6] || img_rd || dp_wr || mw_c || svq0 || svq4 || svw0 || svw4)) $display("SV HAZARD R %0t", $time);
        if (st == S_OUT && cur_vld && skp) for (skc = 0; skc < 4; skc = skc + 1)
            if (skm[skc] !== ({1'b0, rem} <= {1'b0, oq} + skc)) $display("SKM MISMATCH %0t", $time);
    end
`endif
`endif

    always @(posedge i_clk) begin
`ifdef M_ICEN
        icenG <= {o_cen[0], icen_c[16] && !sbt, icen_c[12] && !sbt, icen_c[8] && !sbt, icen_c[4] && !svq4 && !sv_rd, icen_c[0] && !svq0 && !sv_rd};
`else
        icen <= {o_cen, icen_c[19:0]};
`endif
`ifdef M_IA
        iwen_s <= iwen_c; ia_s <= ia_c;
        iwen4_r <= o_wen; ia4_r <= o_a; ia5_r <= o_a2;
`else
        for (ig = 0; ig < 5; ig = ig + 1) begin
            iwen[ig] <= ((ig == 0 && svq0) || (ig == 1 && svq4)) ? 1'b0 : (ig < 2 && sv_rd) ? 1'b1 :
                        (iwen_c && !(mw_c && bufG[ig]) && !(ovs_go && ig >= 2)) ||
                        (ig == 0 && pw8 && dp_wr && !img_rd && wra[2:0] == 3'd7);
            ia[ig]   <= ((ig == 0 && svq0) || (ig == 1 && svq4)) ? {svqm, 1'b0, 3'd7} : (ig < 2 && sv_rd) ? {orow[6:1], 1'b0, 3'd7} :
                        (bst && ig >= 2) ? ((ig == 4) ? sba2 : sba) : (ovs_go && ig >= 2) ? ovs_a : (mw_c && bufG[ig]) ? bufA :
                        (ig == 0 && !finR[6] && ((pw8 && dp_wr && !img_rd) || (pr1 && img_rd))) ? {ia_c[9:3], ia_c[2:0] + 3'd1} : ia_c;
        end
        iwen[5] <= o_wen; ia[5] <= o_a; ia[6] <= o_a2;
        wr8  <= dp_wr && !img_rd && wra[2:0] == 3'd7 && wra[3] && w184r && !pm;
        wr12 <= dp_wr && !img_rd && wra[2:0] == 3'd7 && (pm ? (w180r || w176r) : (wra[3] && w180r));
        wr16 <= dp_wr && !img_rd && wra[2:0] == 3'd7 && wra[3] && w176r && !pm;
        mwd  <= mw_c;
        w184r <= w_img == 8'd184; w180r <= w_img == 8'd180; w176r <= w_img == 8'd176; w172r <= w_img == 8'd172;
        ro8d <= ro8p; ro12d <= ro12p; ro16d <= ro16p; rq12d <= rq12p;
`endif
        in_dd <= in_d;   finD <= finR[5:0];
        ovw_r <= ovf_go || ovs_go;   ovs_r <= ovs_go;
        if (ovf_go) od_r[127:96] <= orec;
        if (ovs_go) od_r <= {os3_d[31:16], os2_d[31:16], os1_d[31:16], os0_d[31:16], os3_d[15:0], os2_d[15:0], os1_d[15:0], os0_d[15:0]};      // orec write: D of banks 20..23 in the cycle its registered pins act
        iqr  <= iq;   k7p2d <= k7p2;   // raw capture (the mask sits after the flop, off the SRAM Q path)
    end

    genvar g;
    generate
        for (g = 0; g < 24; g = g + 1) begin : G_IMG
            sram_1024x8_t13 u_img (.Q(iq[8*g +: 8]), .CLK(i_clk), .CEN(icen[g]), .WEN(iwen[(g >= 20) ? 5 : g / 4]), .A(ia[(g >= 22) ? 6 : (g >= 20) ? 5 : g / 4]), .D(idw[8*g +: 8]));
        end
    endgenerate

    // ------------------------------------------------------------------ back-pointer SRAM
    // Checkerboard layout. Pair m = rows 2m + 1 (odd) and 2m + 2 (even), m = 0..62; row 127 is not stored (its step rides with
    // the argmin and is applied in S_DRN, so the backtrace starts at row 126). Half h (12 columns) of row r lives in pointer group
    // (r + h) % 2 (group 0 = macros 0..1, group 1 = macros 2..3) at address {m, h}: both groups are read with the same address and
    // return row 2m + 2 (group h % 2) and row 2m + 1 (the other group) of half h. Each 18-bit half is 16 bits in its group plus
    // 2 bits (17..16) in image banks 20..21 (group 0) / 22..23 (group 1) at {row, 7} (columns 188..191, never pixels; chunk-7 reads
    // zero them in iqr), slot k = h / 2: the row's 16 overflow slots collect in oacc and go out (orec, to row ovrow) in a cycle
    // where banks 20..23 are free: a read of the last chunk (nR = nck(w + 4), so its lanes 20..23 are beyond the stored row), a
    // chunk-7 write-back (which leaves banks 20..23 alone) or any cycle that does not use them. Banks 22..23 have their own
    // address pins (o_a2) because the backtrace reads the overflow bits of two different rows. The pins are flops
    // (pa_r/pcen_r/pwen_r/pd) and Q goes straight into pqr; pqw (swapped by the half parity so that bits 17..0 are row 2m + 1 and
    // 35..18 row 2m + 2) is decoded into the registered pair composite cL1..cXR. The backtrace issues one pair per cycle with
    // the half assumed unchanged (bh) and decodes row 2m + 2, then row 2m + 1, in one cycle. A decode that crosses a half boundary flushes the three reads in
    // flight: an upper-row crossing re-reads the same pair at the new half for row 2m + 1 only (tl), a lower-row crossing
    // reads the next pair at the new half.
    // Packing: adjacent pointers never cross (no lane pair 2j, 2j + 1 with R then L), so each lane pair is one of 8 codes (3 bits):
    // a row half (12 lanes) is 18 bits.
    // Write side (self-timed, one write per s3 chunk): dir_n -> dirr (s3) -> pk (packed, {half 1, half 0} of the chunk). Row r,
    // chunk k: half 0 goes to group r % 2 at {m, k, 0} and half 1 to the other group at {m, k, 1} in the same cycle (m = r[6:1] for
    // odd r, r[6:1] - 1 for even r), so the group data is swapped by r[0].
    wire [31:0] pq;
    // Pair composite, registered per lane p of the half at the unpack stage (the pair's mode tl2/tp2 is known there):
    // cL1/cR1 = row 2m + 2 steps left/right from p; cL0/cR0 = row 2m + 1 steps left/right from the lane row 2m + 2 lands on;
    // cXH = row 2m + 2 leaves the half; cXL/cXR = either row leaves the half to the left/right. The decode cycle is then
    // one 12-input AND-OR per flag against the one-hot bl.
    reg  [11:0] cL1, cR1, cL0, cR0, cXH, cXL, cXR;
    reg         tz3;                    // tp3 == 0
    reg  [5:0]  tp3m1, tp3m2;           // tp3 - 1, tp3 - 2
    reg         tp3_lt61, tp3m1_lt61, tp3_lt62, tp3p1_lt62;   // stripe-row compares of the flush candidates
    integer r0, pg;
    reg  [23:0] rL, rR;                 // raw trits of pqr: lanes 0..11 row 2m + 1, 12..23 row 2m + 2
    reg  [11:0] nL1, nR1, nL0, nR0, nXH, nXL, nXR;
    reg         uL, uR, xh, lo2, l0, rfx;
    integer     ru;

    wire        bt     = so[S_BT];
    wire        dec    = bt && tv3;
    wire        up     = !tl3;                                     // row 2m + 2 decoded this cycle
    wire        lft1   = (bl & cL1) != 12'd0;
    wire        rgt1   = (bl & cR1) != 12'd0;
    wire        xh1    = (bl & cXH) != 12'd0;
    wire        lft0   = (bl & cL0) != 12'd0;
    wire        rgt0   = (bl & cR0) != 12'd0;
    wire        xL     = (bl & cXL) != 12'd0;
    wire        xR     = (bl & cXR) != 12'd0;
    wire        lo     = !xh1;                                     // row 2m + 1 decoded this cycle
    reg  [11:0] cM2, cP2, cM1, cP1, cZ0;   // one-hot net step of the pair from lane p (-2, +2, -1, +1, 0)
    wire        dm2    = (bl & cM2) != 12'd0, dp2 = (bl & cP2) != 12'd0;   // one-hot: bl is one-hot and the vectors are disjoint
    wire        dm1    = (bl & cM1) != 12'd0, dp1 = (bl & cP1) != 12'd0, dz = (bl & cZ0) != 12'd0;
    wire [11:0] bl_n   = ({12{dm2}} & {bl[1:0], bl[11:2]}) | ({12{dp2}} & {bl[9:0], bl[11:10]}) |
                         ({12{dm1}} & {bl[0], bl[11:1]})   | ({12{dp1}} & {bl[10:0], bl[11]})   | ({12{dz}} & bl);
    wire        bt_done = dec && tz3 && lo;
    reg         pn1;                      // p + 1 == nseam (p is stable during S_BT): the pass after this backtrace is the output pass
    always @(posedge i_clk) pn1 <= ({2'd0, p + 6'd1} == nseam);
    reg         pa;                       // S_PREP's datapath work: the cycle after bt_done (DP t0, or S_PREP before the output pass)
    always @(posedge i_clk) if (pa && !ovb && th0 != tinm(thv, bcol, pmk, pmg)) $display("TINR HAZARD @%0t", $time);
`ifdef SCE_DBG
    always @(posedge i_clk) if (pa && knx0 != div24(thl[7:0])) $display("KNX0 HAZARD %0d vs %0d @%0t", knx0, div24(thl[7:0]), $time);
`endif
    wire       ld0 = bt_done && !pn1;     // DP t0 follows: load slot 0's vectors at t0 (P >> 1)
    // s0n: a non-write-back DP pass starts at slot 1 (row 0 never fires and writes nothing back; row 1 reads M as 0 and its U from
    // a stale prv, which loses every tie to U anyway). The missing slot-0 rotate is replayed at pa + 2 (xr).
    wire       sk0 = !pn1 && !pp_wrn;
    wire        flush  = dec && (xh1 || (!tz3 && (xL || xR)));
    wire [3:0]  nh     = xL ? bh - 4'd1 : xR ? bh + 4'd1 : bh;
    wire        issue  = bt && (flush || iss);
    wire [5:0]  pair_i = flush ? (xh1 ? tp3 : tp3m1) : ra;
    wire [5:0]  ra_i   = flush ? (xh1 ? tp3m1 : tp3m2) : ra - 6'd1;          // pair_i - 1
    wire        iss_i  = flush ? (xh1 ? !tz3 : tp3 != 6'd1) : ra != 6'd0;    // pair_i != 0
    wire        lo_i   = flush && xh1;
    wire [3:0]  half_i = flush ? nh : bh;
    wire [7:0]  bcm1 = bcol - 8'd1, bcm2 = bcol - 8'd2, bcp1 = bcol + 8'd1, bcp2 = bcol + 8'd2;
    wire [7:0]  ncol = ({8{dm2}} & bcm2) | ({8{dp2}} & bcp2) | ({8{dm1}} & bcm1) | ({8{dp1}} & bcp1) | ({8{dz}} & bcol);

    function [1:0] pdec;                    // lane ps (0: even, 1: odd) of a lane-pair code (3 d0 + d1; 7 = R R, R L cannot occur)
        input [2:0] c; input ps;
        if (c == 3'd7) pdec = 2'd2;
        else           pdec = ps ? c % 3'd3 : c / 3'd3;
    endfunction
    function [2:0] penc;
        input [1:0] d0, d1; reg [3:0] v;
        begin v = 4'd3 * {2'd0, d0} + {2'd0, d1}; penc = (v == 4'd8) ? 3'd7 : v[2:0]; end
    endfunction
    function [1:0] trit;                    // trit ps (0..2) of a 5-bit base-3 group v = d0 + 3 d1 + 9 d2
        input [4:0] v; input [1:0] ps;
        case (ps)
            2'd0:    trit = v % 5'd3;
            2'd1:    trit = (v / 5'd3) % 5'd3;
            default: trit = v / 5'd9;
        endcase
    endfunction
    // group g of address {m, h} holds half h of row 2m + 2 if g == h % 2, else of row 2m + 1; its overflow bits sit in image
    // banks 20..21 (g = 0) / 22..23 (g = 1) at slot k = h / 2 of the row's {r, 7} word
    reg  [1:0]  ov1, ov2;                   // overflow bits of the row 2m + 1 / row 2m + 2 half
    integer     os;
    always @* begin
        ov1 = 2'd0; ov2 = 2'd0;
        for (os = 0; os < 16; os = os + 1) begin
            ov1 = ov1 | ({2{oh1[os]}}      & pqo[2*os +: 2]);
            ov2 = ov2 | ({2{oh1[os ^ 8]}}  & pqo[2*os +: 2]);
        end
    end
    assign pqw = hp2 ? {ov2, pqr[31:16], ov1, pqr[15:0]} : {ov2, pqr[15:0], ov1, pqr[31:16]};
    always @* begin                         // unpack: pqr -> pair composite for the word's mode (tl2, tp2)
        for (ru = 0; ru < 24; ru = ru + 1) begin
            rL[ru] = (pdec(pqw[18*(ru / 12) + 3*((ru % 12) / 2) +: 3], ru % 2) == 2'd1);
            rR[ru] = (pdec(pqw[18*(ru / 12) + 3*((ru % 12) / 2) +: 3], ru % 2) == 2'd2);
        end
        for (ru = 0; ru < 12; ru = ru + 1) begin
            uL  = !tl2 && rL[12 + ru];
            uR  = !tl2 && rR[12 + ru];
            xh  = (ru == 0 && uL) || (ru == 11 && uR);
            lo2 = !xh;
            l0  = lo2 && (uL ? (ru > 0  ? rL[(ru + 11) % 12] : 1'b0) : uR ? (ru < 11 ? rL[(ru + 1) % 12] : 1'b0) : rL[ru]);
            rfx = lo2 && (uL ? (ru > 0  ? rR[(ru + 11) % 12] : 1'b0) : uR ? (ru < 11 ? rR[(ru + 1) % 12] : 1'b0) : rR[ru]);
            nL1[ru] = uL; nR1[ru] = uR; nL0[ru] = l0; nR0[ru] = rfx; nXH[ru] = xh;
            // landing lane = ru - uL + uR; row 2m + 1 leaves the half from landing lane 0 (left) or 11 (right)
            nXL[ru] = (ru == 0 && uL) || (l0  && ((ru == 0 && !uL && !uR) || (ru == 1 && uL)));
            nXR[ru] = (ru == 11 && uR) || (rfx && ((ru == 11 && !uL && !uR) || (ru == 10 && uR)));
        end
    end
    always @(posedge i_clk) begin
        cL1 <= nL1; cR1 <= nR1; cL0 <= nL0; cR0 <= nR0; cXH <= nXH; cXL <= nXL; cXR <= nXR;
        cM2 <= nL1 & nL0;  cP2 <= nR1 & nR0;
        cM1 <= ((nL1 & ~nR0) | (nL0 & ~nR1)) & ~(nL1 & nL0);
        cP1 <= ((nR1 & ~nL0) | (nR0 & ~nL1)) & ~(nR1 & nR0);
        cZ0 <= ~((nL1 & nL0) | (nR1 & nR0) | (nL1 & ~nR0) | (nL0 & ~nR1) | (nR1 & ~nL0) | (nR0 & ~nL1));
        tz3 <= tp2 == 6'd0; tp3m1 <= tp2 - 6'd1; tp3m2 <= tp2 - 6'd2; tp3p1 <= tp2 + 6'd1;
        tp3_lt61 <= tp2 < 6'd61; tp3m1_lt61 <= (tp2 - 6'd1) < 6'd61; tp3_lt62 <= tp2 < 6'd62; tp3p1_lt62 <= (tp2 + 6'd1) < 6'd62;
        nh0 <= half_i[3:1]; nh1 <= nh0;
        sbj0 <= sbl; sbj1 <= sbj0;   slj0 <= slg; slj1 <= slj0; sbk0 <= sbl2; sbk1 <= sbk0;
        for (os = 0; os < 4; os = os + 1) begin osa[os] <= slj1 && sbj1 == os; osb[os] <= slj1 && sbk1 == os; end
        osa[4] <= !slj1; osb[4] <= !slj1; hp0 <= half_i[0]; hp1 <= hp0; hp2 <= hp1;
        for (os = 0; os < 16; os = os + 1) oh1[os] <= (os == {!hp1, nh1});   // row 2m + 1 sits in group !(h % 2)
    end

    reg  [35:0] pk;                         // dirr packed: 12 lane-pair codes
    always @* for (r0 = 0; r0 < 12; r0 = r0 + 1) pk[3*r0 +: 3] = penc(dirr[4*r0 +: 2], dirr[4*r0 + 2 +: 2]);
    wire        pwr    = s3v && (s3row != 7'd127);                 // pointer write (row 127 is not stored)
    wire        orl    = pwr && s3l;                    // the row's last write: its overflow bits are complete
    reg  [31:0] oaccm;
    always @* begin oaccm = oacc; oaccm[2*s3k +: 2] = s3row[0] ? pk[35:34] : pk[17:16]; oaccm[16 + 2*s3k +: 2] = s3row[0] ? pk[17:16] : pk[35:34]; end
    assign      os0_d = os0;
    assign      os1_d = os1;
    assign      os2_d = os2;
    assign      os3_d = orec;
    wire [5:0]  pair_i1 = flush ? (xh1 ? tp3p1 : tp3) : ra + 6'd1;   // pair_i + 1
    wire        q_i     = bh[0] ^ (flush && (xL || xR));                   // half_i[0]
    wire [6:0]  orow_i  = q_i ? {pair_i, 1'b1} : {pair_i1, 1'b0};   // row held by group 0 (image banks 20..21)
    wire [6:0]  orow_i2 = q_i ? {pair_i1, 1'b0} : {pair_i, 1'b1};   // row held by group 1 (banks 22..23)
    // slg = stp && orow_i < 123, oi1 = orow_i + 1, oi21 = orow_i2 + 1, with the compares per candidate (decode only muxes)
    wire [5:0]  ra1     = ra + 6'd1;
    wire        s_lt61  = flush ? (xh1 ? tp3_lt61 : tp3m1_lt61) : (ra < 6'd61);     // pair_i  < 61
    wire        s1_lt62 = flush ? (xh1 ? tp3p1_lt62 : tp3_lt62) : (ra1 < 6'd62);    // pair_i1 < 62
    assign slg = stp && (q_i ? s_lt61 : s1_lt62);   assign oi1 = {pair_i1, !q_i};   assign oi21 = {pair_i1, q_i};   // slg: pair below 61 reads stripes
    assign sbt = bt && slg && issue;   assign bst = bt && slg;   assign sba = {oi1[6:2], 5'd7};   assign sba2 = {oi21[6:2], 5'd7};   assign sbl = oi1[1:0];   assign sbl2 = oi21[1:0];

    always @* begin                         // image banks 20..23: backtrace nibble read / orec write / like the other banks
        ovf_go = orv && !bt && !ovs_go && (icen_c[23:20] == 4'hF || (!finR[6] && !wx && img_rd && rd_k == hk) ||
                               (!finR[6] && !img_rd && dp_wr && (wra[2:0] == 3'd7 || (wx && wra[2:0] == 3'd6))));
        o_cen  = (dp_wr && !img_rd && !finR[6] && (wra[2:0] == 3'd7 || (wx && wra[2:0] == 3'd6))) ? 4'hF : icen_c[23:20];
        o_wen  = iwen_c;
        o_a    = ia_c;
        o_a2   = ia_c;
        if (bt) begin
            o_cen = {4{!issue}}; o_wen = 1'b1; o_a = slg ? sba2 : {orow_i, 3'd7}; o_a2 = slg ? sba2 : {orow_i2, 3'd7};
        end else if (ovs_go) begin
            o_cen = 4'h0; o_wen = 1'b0; o_a = ovs_a; o_a2 = ovs_a;
        end else if (ovf_go) begin
            o_cen = 4'h0; o_wen = 1'b0; o_a = {ovrow, 3'd7}; o_a2 = {ovrow, 3'd7};
        end
    end

    always @(posedge i_clk) begin
        pqr    <= pq;
`ifndef M_PQO
        pqo    <= iq[191:160];
`endif
        for (pg = 0; pg < 2; pg = pg + 1) begin
            // write: row r, chunk k of pair m (odd r = 2m + 1, even r = 2m + 2) puts half 0 / 1 into group r % 2 / !(r % 2), at {m, k, group ^ r[0]}
`ifdef M_PA
            if (pg == 0) begin
                pa0   <= bt ? {pair_i, half_i} : {s3row[0] ? s3row[6:1] : s3row[6:1] - 6'd1, s3k, s3row[0]};
                pcen0 <= bt ? !issue : !pwr;
                pwen0 <= bt ? 1'b1   : !pwr;
                pa1b  <= bt ? half_i[0] : !s3row[0];
            end
`else
            pa_r[pg]   <= bt ? {pair_i, half_i} : {s3row[0] ? s3row[6:1] : s3row[6:1] - 6'd1, s3k, pg[0] ^ s3row[0]};
            pcen_r[pg] <= bt ? !issue : !pwr;
            pwen_r[pg] <= bt ? 1'b1   : !pwr;
`endif
        end
        pd <= s3row[0] ? {pk[15:0], pk[33:18]} : {pk[33:18], pk[15:0]};
        if (pwr) oacc <= oaccm;
        if (orl) begin orec <= oaccm; ovrow <= s3row; end
        if (orl && s3row[1:0] == 2'd3) os0 <= oaccm;
        if (orl && s3row[1:0] == 2'd0) os1 <= oaccm;
        if (orl && s3row[1:0] == 2'd1) os2 <= oaccm;
    end

    generate
        for (g = 0; g < 4; g = g + 1) begin : G_PTR
            sram_1024x8_t13 u_ptr (.Q(pq[8*g +: 8]), .CLK(i_clk), .CEN(pcen_r[g / 2]), .WEN(pwen_r[g / 2]), .A(pa_r[g / 2]), .D(pd[8*g +: 8]));
        end
    endgenerate

    // ------------------------------------------------------------------ DP stage 0: neighbour mux (registered raw into Lr/Ur/Rr; see stream chunk)
    reg  [7:0] cw [0:25];                   // row[24k-1 .. 24k+24] of the firing chunk k = fk
    reg  [7:0] pw [0:23];                   // prv chunk k (row above); S_OUT: the output word
    reg  [7:0] Un [0:23];                   // stage 0: U neighbours, registered raw (the abs diffs + sums are stage 1)
    reg  [7:0] Lr [0:23], Ur [0:23], Rr [0:23];    // Lr / Rr are views of cwr (L = cwr[e], R = cwr[e + 2])
    reg  [55:0] tsR;                        // fk == e, per 4 lanes: [7e + lane / 4]; S_OUT: prv word one-hot ([7e + 6] unused)
    reg  [23:0] rpz;                        // fk == lastk && lane == lastl (R neighbour wraps to pixel 0)
    reg         c0f, fxe;                   // fk == 0 / read fire: iqr holds stored chunk fk + 1 (patches the last lanes)
    integer e0, e1;

    // ------------------------------------------------------------------ DP stage 2a: M neighbours (mux, registered) + cost sums
    // pipeline: fire cw mux -> q0 (Lr/Ur/Rr; M line tap) -> qa (abs diffs qcu/qdl/qdr, mwr)
    //   -> s1 (sums sU = m + qcu, sL/sR = m + qcu + qdl/qdr) -> s2 (min, 2-operand compares; ltl/ltr; M line push) -> s3 (dirr)
    // M line: every valid chunk is pushed into ML[0] at the end of s2 (the line shifts by one chunk). Chunk k of row i+1, read at q0,
    // needs chunk k of row i: nC - 1 chunks were issued in between, F of them (the valid ones at qa, s1, s2) not yet pushed, so it is
    // entry nC - 1 - F (3..7 as nC >= 7, width >= 156) and chunk k+1 is entry nC - 2 - F. Needs a slot >= 3 + 2 cycles (chunk k+1 pushed).
    reg  [14:0] mwr [0:24];                 // M row i-1, chunks k (24 lanes) and k+1 (lane 0), k = qak, registered (zero for row 1)
    reg  [14:0] sU_r [0:23], sL_r [0:23], sR_r [0:23];  // s1
    reg  [14:0] mnr [0:23];                              // s2: min(a, b, c) before the common CU
    reg  [7:0]  cuA [0:23], cuB [0:23];                  // |R-L| (qcu + qcs) at s1 / s2
    reg         p0xd;                                    // p0x at s2
    reg  [47:0] dirq;                                    // dirr delayed (argmin w4 runs one stage after dirr)
    wire [14:0] cs0 = mnr[0] + {7'd0, cuB[0]};            // lane 0 sum, shared by bs2[0] and c0v
    reg  [14:0] bs2 [0:23];                              // s2: min(sU, sL, sR) = the new M
    reg  [23:0] ltlr, ltrr;                              // s2: L / R won (masked)
    reg  [14:0] mwn [0:24];
    // Entries 1..7 of the M line live in a latch file FL (7 slots; ML is entry 0). In every s3 cycle (push at its end) ML's current
    // value (entry 0, entry 1 after the push) is spilled into the slot holding entry 7, during the high phase (ICG-gated transparent
    // latch, D = ML, same discipline as before): the push numbered n spills chunk n - 1 into slot n mod 7. The slot written in a cycle
    // holds entry 7 (or 0) there, never read: a read in an s3 cycle has tap = nC - 1 - (qav + s1v + s2v + s3v) <= 6 (fl/fl7_model.py,
    // every fire pattern of 16 cycles x nC 1..8). tpP is the one-hot read tap per group of 4 lanes of mwn, by slot:
    // slot = P - e mod 7 for entry e at the q0 cycle (P = pushes done; lane 24, g = 6: entry e - 1); all 0 for row 1 (row 0 has M = 0)
    wire [MW-1:0] FL  [0:167];
    reg  [6:0]  pc;                          // one-hot (P + s3v) mod 7 = the slot the next push spills into (ring)
    reg  [6:0]  fe;                          // s2v && pc == slot: spill enable (the ICG opens the slot in the high phase of the s3 cycle)
    wire [6:0]  pc_n = s2v ? {pc[5:0], pc[6]} : pc;
    reg  [48:0] tpP;
    reg  [2:0]  ifl;                         // q0v + qav + s1v + s2v, registered (the sum of last cycle's fd + q0v + qav + s1v)
    wire [2:0]  tap_n = nC[2:0] - 3'd1 - ifl;   // in-flight count one cycle ahead (fire)
    reg  [2:0]  tap_e;                       // tap_n one cycle early (3-bit wrap)
    reg  [7:2]  tpo;                         // one-hot tap_n, registered from the same sum (nC is loaded in S_PREP, >= 2 cycles before a fire)
    reg         aL0;                         // s1k != 0
    reg  [23:0] aRm, pad1, padm;             // s1k == lastk && lane == lastl / s1k == lastk && lane > lastl / same at s2
    reg         p0x;                         // s1: chunk 0 of row 127 (column 0 leaves the argmin stream, see argmin)
    reg  [7:0]  czm;
    reg         czq;                         // q0: chunk 0 of a row >= 2 (M(row - 1, 0) gets the missing cz)
    reg  [11:0] lwR;                         // s3v (push at the end of this cycle), per group of 2 lanes of ML: [lane / 2] (30 loads each: the ML enable path)
    reg         tpS;                         // one tap bit for slot s (rotation of pc by the decoded tap)
    integer     mt;
    integer     mq;
    integer f0, f1;

    function [7:0] absn; input [8:0] d; absn = (d[7:0] ^ {8{d[8]}}) + {7'd0, d[8]}; endfunction   // |d| of a 9-bit two's complement diff
    function [8:0] sgx;  input [8:0] d; sgx = {d[8], d[7:0] ^ {8{d[8]}}}; endfunction              // {sign, |d| - sign}

    always @* begin
        for (f1 = 0; f1 < 25; f1 = f1 + 1) mwn[f1] = 15'd0;
        for (f0 = 0; f0 < 7; f0 = f0 + 1) begin
            for (f1 = 0; f1 < 24; f1 = f1 + 1) mwn[f1] = mwn[f1] | ({MW{tpP[7*(f1 / 4) + f0]}} & FL[24*f0 + f1]);
            mwn[24] = mwn[24] | ({MW{tpP[42 + f0]}} & FL[24*f0]);
        end
    end

    // ------------------------------------------------------------------ DP stage 2b: min / direction (s2, M push), dirr (s3)
    reg  [14:0] best_n [0:23];
    reg  [23:0] ltl_n, ltr_n;
    reg  [1:0]  dir_n  [0:23];
    integer g2;

    reg ltl, ltr, aL, aR, lru, lrl;
    always @* begin                         // min(U, L, R), ties U, L, R, from 2-operand compares of the registered sums
        for (g2 = 0; g2 < 24; g2 = g2 + 1) begin
            aL  = (g2 != 0) || aL0;
            aR  = !aRm[g2];
            ltl = aL && (sL_r[g2] < sU_r[g2]);
            lru = aR && (sR_r[g2] < sU_r[g2]);
            lrl = aR && (!aL || (sR_r[g2] < sL_r[g2]));   // !aL: L is no candidate, so R only has to beat U
            ltr = lru && lrl;                 // = ltl ? lrl : lru (R below both), one AND after the compares
            ltl_n[g2]  = ltl;
            ltr_n[g2]  = ltr;
            best_n[g2] = ({15{ltr}} & sR_r[g2]) | ({15{ltl && !lrl}} & sL_r[g2]) | ({15{!ltl && !lru}} & sU_r[g2]);
            dir_n[g2]  = ltrr[g2] ? 2'd2 : ltlr[g2] ? 2'd1 : 2'd0;
            if (padm[g2]) dir_n[g2] = 2'd0;       // padding lanes (X from the unwritten SRAM cells) (kept: written as defined 0)
        end
    end

    // argmin over the bottom row (leftmost minimum), streamed: each row-127 chunk is reduced as it leaves s2 (the last one in the
    // second cycle of S_DRN); per chunk: bs2 -> f4 (pairwise compares in 6 groups of 4) -> w (group winners) -> f6 (pairwise
    // compares of the 6) -> y (chunk winner). Chunk winners (in chunk order) update one running minimum bm, compared and updated
    // in the same cycle; strict less keeps the lower chunk on ties. Column 0 is out of the stream (its bs2 is short by cz): c0l =
    // (c0v + cz <= the minimum) is registered beside bm (from ycv on an update) and column 0 wins ties (leftmost).
    reg  [14:0] c0v;   reg c0l;
    reg  [5:0]  f4 [0:5];                    // 01 02 03 12 13 23: later lane strictly less
    reg  [3:0]  bvp;         reg [2:0] bkp [0:3];   // bottom-row chunk tag: bvp[i] / bkp[i] = chunk at f4 + i
    reg  [14:0] w4 [0:5];    reg [4:0] w4i [0:5];
    reg  [14:0] f6;                          // pairs (i < j) of w4, row-major
    reg  [14:0] w6 [0:5];    reg [4:0] w6i [0:5];
    reg  [14:0] yv;          reg [4:0] yi;
    reg  [14:0] ycv;         reg [4:0] yci;  reg [2:0] yck;  reg [7:0] ycc;
    reg         gm;
    reg  [14:0] bm;          reg [4:0] im;      reg [2:0] km;       reg [7:0] cmn;
    reg  [1:0]  w4d [0:5], w6d [0:5], yd, ycd, dm, c0d;   // row-127 step of the candidate (rides with w4 .. bm)
    reg  [1:0]  w4dn [0:5], ydn;
    wire        upd  = gm && (ycv < bm);   // chunk winner replaces the running minimum
    wire [1:0]  d127 = c0l ? c0d : dm;
    wire [3:0]  h127 = c0l ? 4'd0 : {km, im >= 5'd12};
    wire [11:0] l127 = c0l ? 12'd1 : 12'd1 << (im % 5'd12);
    wire [7:0]  c127 = c0l ? 8'd0 : cmn;
    assign sv_lo = ovb && dec && !xh1;   assign sv_up = ovb && dec && !tl3;   assign sv_dn = ovb && st == S_DRN && dn == DN;
    always @(posedge i_clk) begin
        svq0 <= sv_lo || sv_dn;   svq4 <= sv_up || sv_dn;   svqm <= sv_dn ? 6'd63 : tp3;
        svqd0 <= sv_dn ? ((d127 == 2'd1) ? c127 - 8'd1 : (d127 == 2'd2) ? c127 + 8'd1 : c127) : ncol;
        svqd4 <= sv_dn ? c127 : bcol - {7'd0, lft1} + {7'd0, rgt1};
        svw0 <= svq0;   svw4 <= svq4;   svd0 <= svqd0;   svd4 <= svqd4;
        sx1 <= sv_rd;  sx2 <= sx1;  sx3 <= sx2;  srp2 <= srp1;  srp3 <= srp2;
    end
    always @* sv_rd = st == S_OUT && skp && sreq && cur_vld && !rbusy && !img_rd && !dp_wr && !orow[7];
    always @* begin
        ds_n = ds;
        if (st == S_OUT) begin
            if (!cur_vld) begin if (rowin) ds_n = {1'b0, osn}; end
            else if (rem >= 8'd4) ds_n = ds - 9'sd4;
            else if (rowin) ds_n = {1'b0, osn} - 9'sd4 + {7'd0, rem[1:0]};
        end
    end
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
            w4n[q0] = 15'd0; w4in[q0] = 5'd0; w4dn[q0] = 2'd0;
            for (q1 = 0; q1 < 4; q1 = q1 + 1)
                if (wsel[q0][q1]) begin
                    w4n[q0] = w4n[q0] | ML[4*q0 + q1]; w4in[q0] = w4in[q0] | (4*q0 + q1); w4dn[q0] = w4dn[q0] | dirq[2*(4*q0 + q1) +: 2];
                end
        end
        for (q0 = 0; q0 < 6; q0 = q0 + 1) begin
            ysel[q0] = 1'b1;
            for (q1 = 0; q1 < 6; q1 = q1 + 1)
                if (q1 < q0)      ysel[q0] = ysel[q0] &&  f6[fidx(q1, q0)];
                else if (q1 > q0) ysel[q0] = ysel[q0] && !f6[fidx(q0, q1)];
        end
        yvn = 15'd0; yin = 5'd0; ydn = 2'd0;
        for (q0 = 0; q0 < 6; q0 = q0 + 1) if (ysel[q0]) begin yvn = yvn | w6[q0]; yin = yin | w6i[q0]; ydn = ydn | w6d[q0]; end
    end

    // ------------------------------------------------------------------ stream chunk with on-the-fly seam removal
    // out[O] = stored[O + cnt(O)], cnt(O) = #{i: th[i] <= O}; lane c of chunk rdk_d is output O = 24 rdk_d + c.
    // Sources past lane 23 belong to the next chunk: they are patched into lanes 24-NL..23 (fixq) when that chunk is in iqr,
    // which is when the chunk fires (sq + fixq -> cw -> Lr/Rr and prv).
    reg  [7:0]  cq [0:23];                  // chunk to load into sq: SRAM read (seams removed) or, in S_IN, the input word
    reg  [5:0]  inqR;                       // in_v && st == S_IN, per 4 lanes of cq
    reg  [7:0]  fixq [0:NL-1];
    reg         fixv [0:NL-1];
    wire [7:0]  qbase = {rdk_p1, 4'd0} + {1'b0, rdk_p1, 3'd0};   // chunk issued one cycle ago
    reg  [3:0]  cn;
    reg  [CW-1:0] cn_n [0:23];  reg [CW-1:0] cn_r [0:23];
    reg  [CW-1:0] fcn_n [0:NL-1]; reg [CW-1:0] fcn_r [0:NL-1];
    reg  [7:0]  thq [0:NL-1];                // issue + 1: thresholds in force when the read was issued
    // issue + 2: threshold - chunk base, reduced to what the lane tests need: dlneg = negative, dlbig = >= 32 (never <= a lane),
    // dlfar = < -8 (valid with dlneg; below every fix-lane test since cm - NL >= -NL >= -8), dlo = low 5 bits
    reg  [NL-1:0] dlneg, dlbig, dlfar;
    reg  [4:0]  dlo [0:NL-1];
    reg  [8:0]  dd;
    integer     c0, ci, cm;
    // th is sorted: the tests are monotone in ci, so the count is a thermometer decode
    function [CW-1:0] tcnt;
        input [NL-1:0] tt;
        integer i; reg [3:0] n;
        begin
            if (NL == 4) tcnt = {tt[3], tt[1] & ~tt[3], (tt[0] & ~tt[1]) | (tt[2] & ~tt[3])};
            else begin n = 4'd0; for (i = 0; i < NL; i = i + 1) n = n + tt[i]; tcnt = n[CW-1:0]; end
        end
    endfunction
    reg [NL-1:0] tl_c, tl_f;
    always @* begin
        for (c0 = 0; c0 < 24; c0 = c0 + 1) begin
            for (ci = 0; ci < NL; ci = ci + 1) tl_c[ci] = dlneg[ci] || (!dlbig[ci] && dlo[ci] <= c0);
            cn_n[c0] = tcnt(tl_c);
        end
        for (cm = 0; cm < NL; cm = cm + 1) begin       // dlf <= 24 - NL + cm  <=>  dlq <= cm - NL  (dlq + 24 <= 24 - NL + cm)
            for (ci = 0; ci < NL; ci = ci + 1) tl_f[ci] = dlneg[ci] && (dlfar[ci] || dlo[ci][2:0] <= cm + 8 - NL);
            fcn_n[cm] = tcnt(tl_f);
        end
    end
    reg pa1;                                  // pa registered
    always @(posedge i_clk) begin
        pa1 <= pa;
        for (ci = 0; ci < NL; ci = ci + 1) begin
            thq[ci] <= th[ci];
            dd = {1'b0, (pa1 ? th[ci] : thq[ci])} - {1'b0, qbase};   // pa + 1: th already holds thl (thq would)
            dlneg[ci] <= dd[8]; dlbig[ci] <= !dd[8] && (|dd[7:5]); dlfar[ci] <= dd[7:3] != 5'h1f; dlo[ci] <= dd[4:0];
        end
        for (c0 = 0; c0 < 24; c0 = c0 + 1) cn_r[c0] <= cn_n[c0];
        for (cm = 0; cm < NL; cm = cm + 1) fcn_r[cm] <= fcn_n[cm];
    end
    always @* begin
        for (c0 = 0; c0 < 24; c0 = c0 + 1) begin
            cq[c0] = iqm[8*23 +: 8];
            for (ci = 0; ci <= NL; ci = ci + 1)
                if (cn_r[c0] == ci && c0 + ci <= 23) cq[c0] = iqm[8*(c0 + ci) +: 8];
            if (inqR[c0 / 4]) cq[c0] = in_d[31 - 8*(c0 % 4) -: 8];   // S_IN: the input word (no SRAM read lands then)
        end
        for (cm = 0; cm < NL; cm = cm + 1) begin
            fixq[cm] = 8'd0;
            fixv[cm] = (rdk_d != 3'd0) && (24 - NL + cm + fcn_r[cm] >= 24);
            for (ci = 0; ci <= NL; ci = ci + 1)
                if (fcn_r[cm] == ci && 24 - NL + cm + ci >= 24) fixq[cm] = iqm[8*(24 - NL + cm + ci - 24) +: 8];
        end
    end

    reg  [7:0]  rqx;                       // reset copies for the flag groups below
    reg  [5:0]  ldA;                       // load cq into sq, per 4 lanes: SRAM read landing (rdv_d) or input word il == g (S_IN)
    // fire: out chunk fk of row frw is complete in cw this cycle (fv). Read fire: stored chunk fk + 1 is in iqr (fxe), or the last
    // chunk one cycle after its own read when the stored row has no chunk after it (nR == nC); S_IN: the first word of chunk fk + 1
    // is in in_d, or (isw) the cycle after the row's last word. fd: the fire is computed (row >= 1, not S_OUT).
    reg         fv, fd;   reg [2:0] fk;   reg [6:0] frw;
    always @* begin
        for (e1 = 0; e1 < 24; e1 = e1 + 1) cw[e1 + 1] = sq[e1];
        for (e1 = 24 - NL; e1 < 24; e1 = e1 + 1) if (fxe && fixv[e1 - (24 - NL)]) cw[e1 + 1] = fixq[e1 - (24 - NL)];
        cw[0]  = c0f ? sq[1] : lpv;                       // column 0: L = R, |R-L| = 0 (cz adds the real one later)
        cw[25] = (fxe || inqR[0]) ? cq[0] : 8'd0;          // lane 0 of the next chunk (0 when there is none: keeps X out)
        for (e1 = 0; e1 < 24; e1 = e1 + 1) pw[e1] = 8'd0;
        for (e0 = 0; e0 < 8; e0 = e0 + 1)
            for (e1 = 0; e1 < 24; e1 = e1 + 1) pw[e1] = pw[e1] | ({8{tsR[7*e0 + e1 / 4]}} & prv[24*e0 + e1]);
        for (e1 = 0; e1 < 24; e1 = e1 + 1) begin
            Un[e1] = pw[e1]; Lr[e1] = cwr[e1]; Rr[e1] = cwr[e1 + 2];
        end
    end

    // ------------------------------------------------------------------ output word
    // The row being output sits in prv (chunks land as they fire) and is read 4 aligned bytes per cycle through pw (tsR = word
    // one-hot in S_OUT). The row's bytes pos.. sit in oC (aligned word pos / 4) and oR (the next one); the output word is
    // {oC, oR} shifted by oh = pos % 4 (fixed per row). The next row is read when rem = 36..39 (8 cycles before the row end):
    // its chunk c lands after the gearbox has read chunk c of the current row and chunk 0 (prv bytes 0..11, the leading
    // words, taken straight from prv) by the row end (rowin).
    reg  [31:0] mixw, ow;
    reg  [7:0]  mb;
    reg  [7:0]  oC [0:3], oR [0:3], oP [0:3];
    reg  [1:0]  oh;
    reg  [2:0]  xs;
    reg  [5:0]  oidx;                       // aligned prv word read this cycle (tsR)
    reg  [5:0]  oidx_n;
    integer x0, x1, x2;

    always @* begin
        for (x0 = 0; x0 < 4; x0 = x0 + 1) begin
            oP[x0] = 8'd0;
            for (x1 = 0; x1 < 6; x1 = x1 + 1) oP[x0] = oP[x0] | pw[4*x1 + x0];
        end
        for (x0 = 0; x0 < 4; x0 = x0 + 1) begin
            xs = x0 + oh + (skp && skm[x0]);
            mb = xs[2] ? oR[xs[1:0]] : oC[xs[1:0]];
            ow[31 - 8*x0 -: 8] = mb;
            for (x1 = 0; x1 < 4; x1 = x1 + 1)
                if (x0 >= rem[1:0] && x0 - rem[1:0] == x1) mb = prv[x1 + (skp && x1 >= osn)];
            mixw[31 - 8*x0 -: 8] = mb;
        end
        oidx_n = oidx;
        if (st == S_OUT) begin
            if (!cur_vld) begin if (rowin) oidx_n = 6'd2; end
            else if (rem >= 8'd4) oidx_n = oidx + 6'd1;
            else if (rowin) oidx_n = (rem[1:0] == 2'd0) ? 6'd3 : 6'd2;
        end
    end

    // p / dn: sync reset from rq_p, kept in front of D by sync_set_reset (a plain sync reset gets merged into
    // the incrementer as x^x, which 3-valued gate sim leaves X and spreads into st). No async reset: Innovus
    // writes RN checks as RECREM, which the tsmc13_neg.v $setuphold(CK, RN) model ignores.
    reg rq_p;
    // synopsys sync_set_reset "rq_p"
    always @(posedge i_clk) rq_p <= i_rst;
    always @(posedge i_clk) begin
        if (rq_p) begin p <= 6'd0; dn <= 4'd0; end
        else begin
            if (st == S_ARG) dn <= 4'd0;
            else if (st == S_DRN) dn <= dn + 4'd1;
            if (bt_done) p <= p + 6'd1;
        end
    end

    // registered reset copies (i_rst arrives late: input delay 1.0)
    reg rq_c, rq_s, rq_k;
    // synopsys sync_set_reset "rq_c, rq_s, rq_k"
    // (DC keeps these resets in front of D: otherwise a rebuilt hold mux, e.g. rem[2] ? a : b with a == b, keeps the power-up X in gate sim)
    reg [7:0] seam_q;           // i_seam_num registered at the port
    integer jc;
    always @(posedge i_clk) begin rq_c <= i_rst; rq_s <= i_rst; rq_k <= i_rst; end
    wire   ov_n = !rq_c && (st == S_OUT) && cur_vld && (rem >= 8'd4 || rowin);   // the S_OUT emit cases of the control block
    DFFHQX8 u_ov (.Q(ov), .D(ov_n), .CK(i_clk));
    always @(posedge i_clk) orv <= rq_s ? 1'b0 : (orl && (!stp || s3row >= 7'd123)) || (orv && !ovf_go);   // orec pending (see back-pointer SRAM)

    // ------------------------------------------------------------------ control
    always @(posedge i_clk) begin
        if (rq_c) begin
            st <= S_IN; nseam <= 8'd0;
            ir <= 7'd0; ic <= 3'd0; il <= 3'd0;
            w_img <= 8'd188; pend <= 0; pins <= 0; wrp <= 1'b0; wx <= 1'b0; iss <= 1'b0; ra <= 6'd0;
            tv0 <= 1'b0; tv1 <= 1'b0; tv2 <= 1'b0; tv3 <= 1'b0;
            si <= 8'd0; t <= 5'd0; isw <= 1'b0;
            wdp <= 8'd188; lastj <= 8'd187; nR <= 4'd8; nC <= 4'd8; stp <= 1'b0; lastk <= 3'd7; lastl <= 5'd19;
            orow <= 8'd0; rbusy <= 1'b0; rt <= 4'd0; rowin <= 1'b0; cur_vld <= 1'b0; rem <= 8'd0;
            wout <= 8'd188; skp <= 1'b0;
            bm <= 15'h7FFF;
            rdv_p1 <= 1'b0; rdv_p2 <= 1'b0; rdv_d <= 1'b0; frl_q <= 1'b0; frm_r <= 1'b0; frm_oh <= 7'd0; ifl <= 3'd0; tpo <= 6'd0; q0v <= 1'b0; qav <= 1'b0; s1v <= 1'b0; s2v <= 1'b0; s3v <= 1'b0; in_v <= 1'b0;
        end else begin
            rdv_p1 <= img_rd; rdv_p2 <= rdv_p1; rdv_d <= rdv_p2;
            frl_q <= rdv_p2 && (rdk_p2 == lastk) && (nR == nC || rsh_p2);
            frm_r <= rdv_p1 && (rdk_p1 != 3'd0);
            for (kq = 0; kq < 7; kq = kq + 1) frm_oh[kq] <= rdv_p1 && (rdk_p1 == kq + 1);
            q0v   <= fd;
            ifl   <= {2'd0, fd} + {2'd0, q0v} + {2'd0, qav} + {2'd0, s1v};
            tap_e = nC[2:0] - 3'd1 - ({2'd0, fd} + {2'd0, q0v} + {2'd0, qav} + {2'd0, s1v});
            for (kq = 2; kq < 8; kq = kq + 1) tpo[kq] <= tap_e == kq;
            qav   <= q0v;
            s1v   <= qav;
            s2v   <= s1v;
            s3v   <= s2v;
            tv0   <= issue;
            tv1   <= tv0 && !flush;
            tv2   <= tv1 && !flush;
            tv3   <= tv2 && !flush;
            if (issue) begin ra <= ra_i; iss <= iss_i; end
            // running minimum of the chunk winners, see argmin
            if (upd) begin bm <= ycv; im <= yci; km <= yck; cmn <= ycc; dm <= ycd; end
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
                S_TAIL: if (!isw) st <= S_ARG;     // row 127's last chunk fired at isw and is at q0 now
                S_PREP: begin           // only before the output pass
                    orow <= 8'd0; rbusy <= 1'b0; rt <= 4'd0; rowin <= 1'b0; cur_vld <= 1'b0; rem <= 8'd0;
                    st <= S_OUT;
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
                    if (dn == DN) begin st <= S_BT; iss <= 1'b1; ra <= 6'd62; end
                end
                S_BT: begin
`ifdef SCE_DBG
                    if (dec && up) $display("SEAM p=%0d row=%0d col=%0d", p, {tp3, 1'b0} + 7'd2, {bcol - {7'd0, lft1} + {7'd0, rgt1}});
                    if (dec && lo) $display("SEAM p=%0d row=%0d col=%0d", p, {tp3, 1'b1}, ncol);
`endif
                    if (bt_done) begin
                        if (wrp) w_img <= wdp; pend <= (wrp ? {PW{1'b0}} : pend) + 1'b1;
                        wdp   <= pp_wn;
                        lastj <= pp_wl;
                        nR    <= pp_nR;   wx <= pp_x;   stp <= pp_s && !pn1;
                        nC    <= pp_nC;
                        lastk <= pp_lk[2:0];
                        lastl <= pp_ll[4:0];
                        si <= {7'd0, sk0}; t <= 5'd0;
                        wrp   <= pp_wrn;
                        wout  <= pp_wo;   skp <= pp_ovq;
                        bm <= 15'h7FFF;                    // argmin minimum (row 127 streams in during the last slot)
                        st <= pn1 ? S_PREP : S_DP;         // the first DP cycle does S_PREP's work (pa)
                    end
                end
                S_OUT: begin
                    if (!rbusy && !orow[7] && !rowin && (!cur_vld || rem[7:2] == 6'd9)) begin
                        rbusy <= 1'b1; rt <= 4'd0;
                    end else if (rbusy) begin
                        rt <= rt + 4'd1;
                        if (rt == nR - 4'd1) begin rbusy <= 1'b0; orow <= orow + 8'd1; end
                    end
                    if (!cur_vld) begin
                        if (rowin) begin rem <= wout; cur_vld <= 1'b1; rowin <= 1'b0; end
                    end else if (rem >= 8'd4) begin
                        rem <= rem - 8'd4;
                    end else if (rowin) begin
                        rem <= wout - 8'd4 + {6'd0, rem[1:0]}; rowin <= 1'b0;
                    end else if (rem == 8'd0 && orow == 8'd128 && !rbusy) st <= S_END;
                    if (fv && c0f) rowin <= 1'b1;     // the row being read has its chunk 0 in prv
                end
                default: ;
            endcase
        end
    end

    // ------------------------------------------------------------------ registers with no reset value
    // (kept out of the reset block so i_rst does not gate every one of them)
    always @(posedge i_clk) begin
        rdk_p1 <= rd_k;   rdk_p2 <= rdk_p1;   rdk_d <= rdk_p2;   k7p2 <= (rdk_p1 == hk) && !wx;   hk <= nR[2:0] - 3'd1;
        q0k   <= fk;
        q0row <= frw;
        qak   <= q0k;
        qarow <= q0row;
        // read at q0 of the chunk firing now: slot s holds entry e iff pc[(s + e) % 7] (pc = P at the q0 cycle); tpo = one-hot tap_n (2..7)
        for (mq = 0; mq < 49; mq = mq + 1) begin
            tpS = 1'b0;
            for (mt = 2; mt < 8; mt = mt + 1) tpS = tpS | (tpo[mt] && pc[(mq % 7 + mt - (mq / 7 == 6 ? 1 : 0)) % 7]);
            tpP[mq] <= (frw != 7'd1) && tpS;
        end
        s1k   <= qak;
        s1row <= qarow;
        s2k   <= s1k;
        s2row <= s1row;
        s3row <= s2row;
        s3k   <= s2k;   s3l <= (s2k == lastk);
        tp0   <= pair_i;  tl0 <= lo_i;
        tp1   <= tp0;     tl1 <= tl0;
        tp2   <= tp1;     tl2 <= tl1;
        tp3   <= tp2;     tl3 <= tl2;
        if (st == S_DRN) begin              // row 127's argmin, stepped to row 126 by its direction (d127)
            bh   <= (d127 == 2'd1 && l127[0]) ? h127 - 4'd1 : (d127 == 2'd2 && l127[11]) ? h127 + 4'd1 : h127;
            bl   <= (d127 == 2'd1) ? {l127[0], l127[11:1]} : (d127 == 2'd2) ? {l127[10:0], l127[11]} : l127;
            bcol <= (d127 == 2'd1) ? c127 - 8'd1 : (d127 == 2'd2) ? c127 + 8'd1 : c127;
        end
        if (st == S_BT && dec) begin bh <= nh; bl <= bl_n; bcol <= ncol; end
        if (bt_done && ovb) osn <= ncol;                                       // row 0's skipped column
        else if (sx3) osn <= srp3 ? iqr[39:32] : iqr[7:0];
        if (st == S_OUT && rowin && (!cur_vld || rem < 8'd4)) oq <= wout - osn;
        ds <= ds_n;                          // ds tracks rem - oq through rem's S_OUT updates
        for (skx = 0; skx < 4; skx = skx + 1) skm[skx] <= ds_n <= skx;
        if (st == S_PREP) sreq <= 1'b0;
        else if (sv_rd) sreq <= 1'b0;
        else if (st == S_OUT && rowin && (!cur_vld || rem < 8'd4)) sreq <= 1'b1;
        if (sv_rd) srp1 <= orow[0];
        in_d  <= i_in_data;
        if (st == S_OUT && cur_vld) begin
            if (rem >= 8'd4) od <= ow;
            else if (rowin) od <= mixw;
        end
        // output gearbox (see output word)
        if (rq_s) begin oidx <= 6'd0; oh <= 2'd0; end
        else begin
            oidx <= oidx_n;
            if (st == S_OUT) begin
                if (!cur_vld) begin
                    if (rowin) begin oh <= 2'd0; for (x2 = 0; x2 < 4; x2 = x2 + 1) begin oC[x2] <= prv[x2]; oR[x2] <= prv[4 + x2]; end end
                end else if (rem >= 8'd4) begin
                    for (x2 = 0; x2 < 4; x2 = x2 + 1) begin oC[x2] <= oR[x2]; oR[x2] <= oP[x2]; end
                end else if (rowin) begin
                    oh <= 2'd0 - rem[1:0];
                    for (x2 = 0; x2 < 4; x2 = x2 + 1)
                        if (rem[1:0] == 2'd0) begin oC[x2] <= prv[4 + x2]; oR[x2] <= prv[8 + x2]; end
                        else                  begin oC[x2] <= prv[x2];     oR[x2] <= prv[4 + x2]; end
                end
            end
        end
    end

    // ------------------------------------------------------------------ next-state shadow
    // The control block above stays as the reference. This block recomputes its next st / t / si / rowin / cur_vld / rem / rbusy / rt
    // (SCE_DBG checks the two agree) so the wide-fanout selects (prv, idat, T) can be flops instead of decodes of st / t.
    reg  [3:0]  st_n;   reg [4:0] t_n;   reg [7:0] si_n;   reg rw_n, cv_n, rb_n;   reg [7:0] rem_n;   reg [3:0] rt_n;
    reg  [2:0]  ic_n, il_n;   reg [7:0] orow_n;
    wire        o_go = !rbusy && !orow[7] && !rowin && (!cur_vld || rem[7:2] == 6'd9);   // S_OUT: start reading the next row
    always @* begin
        st_n = st; t_n = t; si_n = si; rw_n = rowin; cv_n = cur_vld; rem_n = rem; rb_n = rbusy; rt_n = rt;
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
            S_TAIL: if (!isw) st_n = S_ARG;
            S_PREP: begin
                si_n = 8'd0; t_n = 5'd0; rb_n = 1'b0; rt_n = 4'd0; rw_n = 1'b0; cv_n = 1'b0; rem_n = 8'd0; orow_n = 8'd0;
                st_n = S_OUT;
            end
            S_DP:   begin t_n = slot_end ? 5'd0 : t + 5'd1; if (slot_end) begin si_n = si + 8'd1; if (last_slot) st_n = S_ARG; end end
            S_ARG:  st_n = S_DRN;
            S_DRN:  if (dn == DN) st_n = S_BT;
            S_BT:   if (bt_done) begin st_n = pn1 ? S_PREP : S_DP; si_n = {7'd0, sk0}; t_n = 5'd0; end
            S_OUT: begin
                if (o_go) begin rb_n = 1'b1; rt_n = 4'd0; end
                else if (rbusy) begin
                    rt_n = rt + 4'd1;
                    if (rt == nR - 4'd1) begin rb_n = 1'b0; orow_n = orow + 8'd1; end
                end
                if (!cur_vld) begin
                    if (rowin) begin rem_n = wout; cv_n = 1'b1; rw_n = 1'b0; end
                end else if (rem >= 8'd4) rem_n = rem - 8'd4;
                else if (rowin) begin rem_n = wout - 8'd4 + {6'd0, rem[1:0]}; rw_n = 1'b0; end
                else if (rem == 8'd0 && orow == 8'd128 && !rbusy) st_n = S_END;
                if (fv && c0f) rw_n = 1'b1;
            end
            default: ;
        endcase
    end
    // next-phase flags from the one-hot so and flops (== st_n == S_*, checked under SCE_DBG); pnq = (p == nseam), registered from p's next value
    reg        pnq;
    always @(posedge i_clk) pnq <= ({2'd0, p + {5'd0, bt_done}} == nseam);
    reg  [46:0] inpos;   reg irl;          // one-hot ic * 6 + il (ic 7 il 5 is never reached), ir == 127 (registered, set >= 47 cycles before use)
    wire [46:0] inpos_n = in_v ? {inpos[45:0], inpos[46]} : inpos;
    wire       in_end = in_v && inpos[46] && irl;
    wire       dp_n   = (bt_done && !pn1) || (so[S_DP] && !(slot_end && last_slot));
    wire       pre_n  = 1'b0;
    wire       prep_n = bt_done && pn1;
    wire       in_n   = so[S_IN] && !in_end;
    // == (st_n == S_OUT), written from the flops (the st_n case pulls t's compares into the tsR / cpR selects)
    wire       os_inc = so[S_OUT] && cur_vld && rem >= 8'd4;                       // oidx_n = oidx + 1
    wire       os_ld3 = so[S_OUT] && cur_vld && rem < 8'd4 && rowin && rem[1:0] == 2'd0;   // oidx_n = 3
    wire       os_ld2 = so[S_OUT] && rowin && (!cur_vld || (rem < 8'd4 && rem[1:0] != 2'd0));   // oidx_n = 2
    wire       os_hold = !(os_inc || os_ld3 || os_ld2);                              // oidx_n = oidx
    wire       out_n  = so[S_PREP] || (so[S_OUT] && !(cur_vld && !rowin && rem == 8'd0 && orow == 8'd128 && !rbusy));
`ifdef SCE_DBG
    always @(posedge i_clk) if (!rq_c && out_n != (st_n == S_OUT)) $display("OUT_N MISMATCH st %0d @%0t", st, $time);
`endif

    // ------------------------------------------------------------------ one-cycle lookahead of the slot counter
    // tN / siN / dpL are flops holding t_n / si_n / dp_n (the next cycle's t, si, ...); rk / wk are the chunks of the read / write
    // in the next cycle (counted from the slot start). Their own next values are the shadow's next-next state: seN (slot_end in the
    // next cycle) replaces se_r; n_* are stable from t = 4 up to slot_end (a_se >= 6). Checked against the shadow under SCE_DBG.
    reg  [4:0] tN, tN_d;   reg [7:0] siN, siN_d;   reg [6:0] siN1, siNm1;   reg dpL;   reg [2:0] rk;
    // Dynamic schedule: a write-back of chunk c of row r is issued in the fire cycle of that chunk (D = cwr in the cycle after), when
    // c >= knx(r) in a write-back pass; a read yields to it. wfm_q / wfl_q are the registered pre-decodes (frm / frl fire next cycle and
    // its chunk is changed by the seam), compared at the p1 stage against tk (thermometer of knx, taken in t = 0..1 from th[0]).
    reg  [3:0]  nRm1, nRm2;
    reg  [7:0]  rot_pre;                     // rotR two cycles ahead, one flop per 2 rotR flops
    wire       seN;
    wire       iswN  = so[S_IN] && in_v && inpos[46];
    wire [4:0] nR5_n = {1'b0, so[S_PREP] ? pp_nR : nR};
    reg        nRC;                         // nR == nC: no stored chunk after the last one
    reg  [6:0] rdr_p1, rdr_p2, rdr_d;       // row of the read in flight (with rdv_p1 / rdv_p2 / rdv_d)
    reg        wfm_q, wfl_q, kl1;           // write at the next cycle: frm / frl fire (c >= knx)
    reg  [9:0] wram_q;                      // {row, chunk} of the frm fire / row of the frl fire (from rdr_d)
    reg  [7:0] tk;                          // tk[j] = (j >= knx)
    reg        rklast;                      // rk == nR - 1 (nR - 2 in a short row)
    reg        sh;                          // the row of rk is short (stripe pass, not a dummy row)
    reg  [3:0] nRm3;
    wire       shN = stp && !(siN1[1:0] == 2'd0 || siN1 >= 7'd125);   // row siN + 1 is short
    reg        kdf, dfl_q, dfw, dfc, bv;    // kdf: a chunk-7 write now would be held (compaction 12 / 16, rows 0..126)
    wire       wf_n   = dpL && (wfm_q || wfl_q);
    wire       rd_n   = dpL && !siN[7] && !wf_n;
    wire       se128  = dpL && siN[7] && (tN == 5'd4);
    wire       mg_n   = rd_n && bv && (rk == 3'd7);          // row si's tail read carries row si - 1's held tail write
    always @* begin
        tN_d = tN;
        if (dpL)         tN_d = seN ? 5'd0 : tN + 5'd1;
        else if (pre_n)  tN_d = (tN == 5'd1) ? 5'd0 : tN + 5'd1;
        else if (bt_done) tN_d = {4'd0, !pn1};
        siN_d = siN;
        if (bt_done)               siN_d = {7'd0, sk0};
        else if (dpL && seN)       siN_d = siN + 8'd1;
    end
    always @(posedge i_clk) begin
        // rq_k (a sync_set_reset signal), not an rqx copy: DC folded rqx[6] into tN[4]'s next-state AOI with tN[4] as an input,
        // so the power-up X survived reset in gate sim and hung it
        if (rq_k) begin
            tN <= 5'd0; siN <= 8'd0; siN1 <= 7'd1; siNm1 <= 7'h7F; dpL <= 1'b0; rk <= 3'd0; rklast <= 1'b0; sh <= 1'b0;
        end else begin
            tN  <= tN_d;
            siN <= siN_d;
            if (bt_done) begin siN1 <= sk0 ? 7'd2 : 7'd1; siNm1 <= sk0 ? 7'd0 : 7'h7F; end
            else if (dpL && seN) begin siN1 <= siN1 + 7'd1; siNm1 <= siNm1 + 7'd1; end
            dpL <= ld0 || (dpL && !(seN && siN[7]));
            rk  <= ld0 ? 3'd1 : (!dpL || seN) ? 3'd0 : rk + {2'd0, rd_n};             // ld0: slot 0 chunk 0 is read from bt_done
            rklast <= ld0 ? (pp_nR - {3'd0, pp_s} == 4'd2) : (!dpL || seN) ? (shN ? nRm2 == 4'd0 : nRm1 == 4'd0) : rd_n ? ({1'b0, rk} == (sh ? nRm3 : nRm2)) : rklast;
            sh     <= ld0 ? pp_s : (!dpL || seN) ? shN : sh;   // ld0 implies !pn1; row 0 is short
        end
    end
    always @(posedge i_clk) begin
        nRm1 <= (bt_done ? pp_nR : nR) - 4'd1;   // nR loads pp_nR at bt_done: DP t0 needs nRm2 already
        nRm2 <= (bt_done ? pp_nR : nR) - 4'd2;
        nRm3 <= (bt_done ? pp_nR : nR) - 4'd3;
        rsh_a <= dpL && sh;   rsh_p1 <= rsh_a;   rsh_p2 <= rsh_p1;
    end
    assign     seN = (rd_n && rklast) || se128;
    // fire two cycles ahead (comb inputs of wfm_q / the kl1 flop): the write at c + 2
    wire [6:0] wfm_oh;
    wire       wfm_d, kl1_d;
    genvar gw;
    generate for (gw = 0; gw < 7; gw = gw + 1) begin : g_wfm
        assign wfm_oh[gw] = rdv_p1 && (rdk_p1 == gw + 1) && tk[gw];
    end endgenerate
    reg  kl1_c; integer jw;
    always @* begin kl1_c = 1'b0; for (jw = 0; jw < 8; jw = jw + 1) if (rdk_p1 == jw && lastk == jw && tk[jw]) kl1_c = 1'b1; end
    assign wfm_d = wrp && (|wfm_oh);
    assign kl1_d = wrp && rdv_p1 && nRC && kl1_c;
    wire   wf2   = wfm_d || (kl1 && !kdf);
    wire [2:0] rdk_n = dpL ? rk : rt_n[2:0];
    wire [6:0] rdr_n = dpL ? siN[6:0] : {orow_n[6:1], orow_n[0] | (ld0 && sk0)};   // s0n: the first read is row 1
    wire       ord_n = so[S_OUT] && ((rbusy && rt < nRm1) || o_go);   // out_n && rb_n && rt_n < nR
    integer    k0, kf, kg;
    always @(posedge i_clk) rqx <= {8{i_rst}};
    // fire lookahead (see stream chunk): the fire of the next cycle from the read pipeline / input position flops
    wire       frm_n = rdv_p2 && (rdk_p2 != 3'd0);                 // stored chunk rdk_p2 lands: chunk rdk_p2 - 1 fires
    wire       frl_n = frl_q;                                      // the last chunk landed with nothing after it
    // fim_q: a word 6 kf is next in S_IN (in_end only ever precedes word 0); the fire itself waits for i_in_valid, but the chunk
    // selects (fk / rpz / tsR / c0f) take fic_n from fim_q alone so the 1 ns input delay only reaches the enables
    // in_v picks between the encodings of inpos (no shift) and inpos rotated by one (inpos_n[i] = inpos[i - 1]), so in_v is the last
    // level of the fk / tsR selects instead of the first
    reg        fim_q, fim_n;   reg [2:0] fic_n;   reg [5:0] ilg_n;
    reg        fimA, fimB;     reg [2:0] ficA, ficB;
    always @* begin
        fimA = 1'b0; ficA = 3'd0; fimB = 1'b0; ficB = 3'd0;
        for (kf = 1; kf < 8; kf = kf + 1) begin
            if (inpos[6*kf])     begin fimA = 1'b1; ficA = kf - 1; end
            if (inpos[6*kf - 1]) begin fimB = 1'b1; ficB = kf - 1; end
        end
        fim_q = (in_v ? fimB : fimA) && so[S_IN];
        fic_n = in_v ? ficB : ficA;
        fim_n = fim_q && i_in_valid;
        for (kg = 0; kg < 6; kg = kg + 1) begin
            ilg_n[kg] = 1'b0;
            for (kf = 0; kf < 8; kf = kf + 1) if (6*kf + kg < 47) ilg_n[kg] = ilg_n[kg] | inpos_n[6*kf + kg];
        end
    end
    wire       fire_n = frm_n || frl_n || fim_n || iswN;
    wire [2:0] fk_n   = frm_n ? rdk_p2 - 3'd1 : (fim_q && !frl_n) ? fic_n : lastk;
    wire       fim_qA = fimA && so[S_IN], fim_qB = fimB && so[S_IN];                  // fim_q for in_v = 0 / 1
    wire [2:0] fk_nA  = frm_n ? rdk_p2 - 3'd1 : (fim_qA && !frl_n) ? ficA : lastk;   // fk_n for in_v = 0 / 1
    wire [2:0] fk_nB  = frm_n ? rdk_p2 - 3'd1 : (fim_qB && !frl_n) ? ficB : lastk;
    // one-hot fk_nA / fk_nB == e (e = 0..7) from the registered frm_r / frm_oh: no rdk_p2 decode in front of the tsR / cpA / cpB selects
    wire       selIn = so[S_IN] && !frl_n;
    wire [7:0] fkoA, fkoB;
    genvar ge;
    generate for (ge = 0; ge < 8; ge = ge + 1) begin : g_fko
        if (ge < 7) begin
            assign fkoA[ge] = frm_r ? frm_oh[ge] : (selIn && fimA) ? inpos[6*(ge+1)]     : (lastk == ge);
            assign fkoB[ge] = frm_r ? frm_oh[ge] : (selIn && fimB) ? inpos[6*(ge+1) - 1] : (lastk == ge);
        end else begin
            assign fkoA[ge] = !frm_r && !(selIn && fimA) && (lastk == ge);
            assign fkoB[ge] = !frm_r && !(selIn && fimB) && (lastk == ge);
        end
    end endgenerate
    reg  [2:0] lastk1;                                              // lastk + 1 (lastk is stable long before use)
    wire       fkl_n  = frm_n ? (rdk_p2 == lastk1) : (fim_q && !frl_n) ? (fic_n == lastk) : 1'b1;   // fk_n == lastk without the decrement
    wire [6:0] frw_n  = frm_n ? rdr_p2 : frl_n ? rdr_d : ir;
    always @(posedge i_clk) begin
        if (rqx[0]) begin
            so <= 10'd1 << S_IN; se_r <= 1'b0; finR <= 7'h7F; frd <= 1'b0; fwr <= 1'b0; rdA <= 10'd0; fmw <= 1'b0; bv <= 1'b0;
        end else begin
            so    <= 10'd1 << st_n;
            se_r  <= seN;
            finR  <= {7{in_n}};
            frd   <= ld0 || rd_n || ord_n;   // ld0: slot 0 chunk 0 (rdA = {orow_n, rt_n} = 0 outside S_OUT)
            fwr   <= wf_n;
            fmw   <= mg_n;
            bv    <= dfw || (bv && !mg_n);
            rdA   <= {rdr_n, rdk_n};
        end
        wra <= (wfl_q || dfl_q) ? {rdr_d, lastk} : wram_q;
        kdf <= wrp && (w180r || w176r) && !siN[7];
        dfw <= dfl_q; dfc <= dfw;
        if (dfw) begin
            bufA <= wra; bufS16 <= w176r && !pm;
            bufG <= pm ? (w176r ? 5'b01000 : 5'b10001) : wra[3] ? (w176r ? 5'b10000 : 5'b11000) : (w176r ? 5'b00001 : 5'b00011);
        end
        if (dfc) for (k0 = 0; k0 < 8; k0 = k0 + 1) bufD[k0] <= cwr[k0 + 1];
        wram_q <= {rdr_p1, rdk_p1 - 3'd1};
        if (rqx[0]) begin wfm_q <= 1'b0; wfl_q <= 1'b0; dfl_q <= 1'b0; kl1 <= 1'b0; end
        else begin wfm_q <= wfm_d; kl1 <= kl1_d; wfl_q <= kl1 && !kdf; dfl_q <= kl1 && kdf; end
// synopsys translate_off
        if (dfw && bv) $display("G284 OVERRUN @%0t", $time);
        if (dpL && seN && bv && !mg_n) $display("G284 MISS @%0t", $time);
// synopsys translate_on
`ifdef M_T
        if (rqx[1]) begin tupG <= 0; end
        else begin tupG <= {`NT{(so[S_DRN] && dn == DN) || (dec && lo)}}; end
`else
        if (rqx[1]) begin tupR <= 16'd0; end
        else begin tupR <= {16{(so[S_DRN] && dn == DN) || (dec && lo)}}; end
`endif
        // rot_pre = rotR of the next cycle: DP the slot end of slots 0..127 (t_n + 1 == a_se without a slot end), or S_OUT rt == nR after a burst
        if (rqx[2]) begin rot_pre <= 8'd0; rotR <= 16'd0; end
        else begin
            rot_pre <= {8{(pa && dpL && !wrp) || (dpL && !seN && !siN[7] && !wf2 && (rd_n ? ({1'b0, rk} == (sh ? nRm3 : nRm2)) : rklast)) || (so[S_OUT] && rbusy && rt == nRm2)}};
            for (k0 = 0; k0 < 16; k0 = k0 + 1) rotR[k0] <= rot_pre[k0 / 2];
        end
        ivR <= i_in_valid;
`ifdef M_CP
        if (rqx[3]) begin cpAg <= 8'd0; cpBg <= 8'd0; end
        else for (k0 = 0; k0 < 8; k0 = k0 + 1) begin
            cpAg[k0] <= (frm_n || frl_n || iswN) && (in_v ? fkoB[k0] : fkoA[k0]);
            cpBg[k0] <= in_v ? (fim_qB && fkoB[k0]) : (fim_qA && fkoA[k0]);
        end
`else
        if (rqx[3]) begin cpA <= 24'd0; cpB <= 24'd0; end
        else for (k0 = 0; k0 < 24; k0 = k0 + 1) begin   // in_v selects last: fk_n per in_v value (fk_nA / fk_nB)
            cpA[k0] <= (frm_n || frl_n || iswN) && (in_v ? fkoB[k0 / 3] : fkoA[k0 / 3]);
            cpB[k0] <= in_v ? (fim_qB && fkoB[k0 / 3]) : (fim_qA && fkoA[k0 / 3]);
        end
`endif
        if (rqx[4]) begin
            ldA <= 6'd0; inqR <= 6'd0; inpos <= 47'd1; irl <= 1'b0; fv <= 1'b0; fd <= 1'b0; fxe <= 1'b0;
        end else begin
            for (k0 = 0; k0 < 6; k0 = k0 + 1) ldA[k0] <= rdv_p2 || (i_in_valid && in_n && ilg_n[k0]);
            inqR <= {6{i_in_valid && in_n}};
            if (so[S_IN]) inpos <= inpos_n;
            irl <= (ir == 7'd127);
            fv  <= fire_n;
            fd  <= fire_n && !out_n && (frw_n != 7'd0);
            fxe <= frm_n;
        end
        lastk1 <= lastk + 3'd1;
        fk  <= fk_n;   frw <= frw_n;   c0f <= (fk_n == 3'd0);
        rdr_p1 <= rdA[9:3];   rdr_p2 <= rdr_p1;   rdr_d <= rdr_p2;
        ro8p <= rdk_p1 == 3'd7 && rdr_p1[0] && w180r && !pm; ro12p <= rdk_p1 == 3'd7 && ((rdr_p1[0] && w176r && !pm) || (pm && w172r));
        ro16p <= rdk_p1 == 3'd7 && rdr_p1[0] && w172r && !pm; rq12p <= rdk_p1 == 3'd7 && pm && w176r;
        nRC <= (nR == nC);
        pc  <= rqx[5] ? 7'd1 : pc_n;
        fe  <= rqx[5] ? 7'd0 : {7{s1v}} & pc_n;
        if (rqx[5]) lwR <= 12'd0;
        else lwR <= {12{s2v}};
        // oidx_n == c without the incrementer: oidx + 1 == c is oidx == c - 1 (the selects come from rem / rowin / cur_vld flops, one AND-OR level)
        for (k0 = 0; k0 < 56; k0 = k0 + 1) tsR[k0] <= out_n ? (k0 % 7 != 6 && (
              (os_inc  && oidx == (6 * (k0 / 7) + k0 % 7 + 63) % 64)
           || (os_hold && oidx == 6 * (k0 / 7) + k0 % 7)
           || (os_ld3  && 6 * (k0 / 7) + k0 % 7 == 3)
           || (os_ld2  && 6 * (k0 / 7) + k0 % 7 == 2))) : (in_v ? fkoB[k0 / 7] : fkoA[k0 / 7]);
        for (k0 = 0; k0 < 24; k0 = k0 + 1) begin
            rpz[k0]  <= fkl_n && lm_eq[k0];
            aRm[k0]  <= (qak == lastk) && lm_eq[k0];
            pad1[k0] <= (qak == lastk) && lm_gt[k0];
            padm[k0] <= pad1[k0];
        end
        aL0 <= (qak != 3'd0);
        p0x <= qav && (qak == 3'd0) && (qarow == 7'd127);
    end
    always @(posedge i_clk) begin
        seam_q <= i_seam_num;
        rdy    <= rq_s ? 1'b1 : in_n;
    end
`ifdef SCE_DBG
    reg [3:0] st_c; reg [4:0] t_c; reg [7:0] si_c; reg rw_c, cv_c, rb_c; reg [7:0] rem_c; reg [3:0] rt_c; reg chk_on;
    always @(posedge i_clk) begin
        st_c <= st_n; t_c <= t_n; si_c <= si_n; rw_c <= rw_n; cv_c <= cv_n; rb_c <= rb_n; rem_c <= rem_n; rt_c <= rt_n; chk_on <= !rq_c;
        if (chk_on && !rq_c && (rdy != (st == S_IN) || st != st_c || t != t_c || si != si_c || rowin != rw_c || cur_vld != cv_c || rbusy != rb_c || rem != rem_c || rt != rt_c))
            $display("SHADOW MISMATCH st %0d/%0d t %0d/%0d si %0d/%0d rw %b/%b cv %b/%b rb %b/%b rem %0d/%0d rt %0d/%0d @%0t", st, st_c, t, t_c, si, si_c, rowin, rw_c, cur_vld, cv_c, rbusy, rb_c, rem, rem_c, rt, rt_c, $time);
    end
`endif
`ifdef SCE_DBG_CTL   // stale control model (a_ls / a_wst / a_se were removed upstream); kept out of SCE_DBG
    // reference decodes of the flags above (from st / t / a_* and the current pipeline flops), checked every cycle
    wire       r_dp  = (st == S_DP);
    wire       r_rd  = (r_dp && !a_ls && ((t < a_wst) || (t >= a_wend))) || ((st == S_OUT) && rbusy);
    wire       r_wr  = r_dp && (t >= a_wst) && (t < a_wend);
    wire [4:0] r_rk  = (t < a_wst) ? t : t - (a_wend - a_wst);
    wire [9:0] r_ra  = {r_dp ? si[6:0] : orow[6:0], r_dp ? r_rk[2:0] : rt[2:0]};
    wire [4:0] r_wk  = {2'd0, a_knx} + t - a_wst;
    reg        r_lf, r_ro1, r_ro2;   reg [6:0] r_lrow;
    reg        r_fv, r_fx;   reg [2:0] r_fk;   reg [6:0] r_frw;
    always @* begin                  // reference fire of this cycle
        r_fv = 1'b0; r_fx = 1'b0; r_fk = lastk; r_frw = ir;
        if (rdv_d && rdk_d != 3'd0)                      begin r_fv = 1'b1; r_fx = 1'b1; r_fk = rdk_d - 3'd1; r_frw = rdr_d; end
        else if (r_lf)                                   begin r_fv = 1'b1; r_fk = lastk; r_frw = r_lrow; end
        else if (in_v && st == S_IN && il == 3'd0 && ic != 3'd0) begin r_fv = 1'b1; r_fk = ic - 3'd1; r_frw = ir; end
        else if (isw)                                    begin r_fv = 1'b1; r_fk = 3'd7; r_frw = ir - 7'd1; end
    end
    reg        cbad;
    integer    kd;
    reg [9:0] rdA_d1, rdA_d2, rdA_d3;
    reg r_wrq; reg [2:0] r_wkq;
    always @(posedge i_clk) begin rdA_d1 <= rdA; rdA_d2 <= rdA_d1; rdA_d3 <= rdA_d2; r_wrq <= r_wr; r_wkq <= r_wk[2:0]; end
    always @(posedge i_clk) begin
        r_lf <= rdv_d && rdk_d == lastk && nR == nC;   r_lrow <= rdr_d;
        r_ro1 <= (st == S_OUT) && rbusy && (rt == nR - 4'd2);   r_ro2 <= r_ro1;
    end
    always @(posedge i_clk) if (chk_on && !rq_c) begin
        cbad = 1'b0;
        if (so != (10'd1 << st) || se_r != (r_dp && t >= a_se) || frd != r_rd || fwr != r_wr || finR != {7{st == S_IN}}) cbad = 1'b1;
        if (r_rd && rdA != r_ra) cbad = 1'b1;
        if (frl_q != (rdv_d && rdk_d == lastk && nRC)) cbad = 1'b1;
        if (fkoA != (1 << fk_nA) || fkoB != (1 << fk_nB)) cbad = 1'b1;
        if (r_wr && (wra != {si[6:0] - 7'd1, r_wk[2:0]})) cbad = 1'b1;
        if ((in_v && st == S_IN) && rdv_d) cbad = 1'b1;
        if (rdv_d && (rdr_d != rdA_d3[9:3] || rdk_d != rdA_d3[2:0])) cbad = 1'b1;
        if (bt_done && (pp_wn != pp_w - pp_pd || pp_wl != pp_wn - 8'd1 || pp_nR != nck(pp_w + 8'd4) - {3'd0, pp_x} || pp_nC != nck(pp_wn) ||
            {1'b0, pp_lk, 4'd0} + {2'd0, pp_lk, 3'd0} + {4'd0, pp_ll} != {1'b0, pp_wl} || pp_ll >= 8'd24)) cbad = 1'b1;
        if (fv != r_fv || (r_fv && (fk != r_fk || frw != r_frw || fxe != r_fx || fd != (st != S_OUT && r_frw != 7'd0) || c0f != (r_fk == 3'd0)))) cbad = 1'b1;
        for (kd = 0; kd < 24; kd = kd + 1) begin
            if (cpR[kd] != (r_fv && r_fk == kd / 3)) cbad = 1'b1;
            if (r_fv && rpz[kd] != ((r_fk == lastk) && lm_eq[kd])) cbad = 1'b1;
            if (s1v && aRm[kd] != (s1k == lastk && lm_eq[kd])) cbad = 1'b1;
            if (s2v && padm[kd] != (s2k == lastk && lm_gt[kd])) cbad = 1'b1;
        end
        for (kd = 0; kd < 6; kd = kd + 1) if (ldA[kd] != (rdv_d || (in_v && st == S_IN && il == kd))) cbad = 1'b1;
        for (kd = 0; kd < 48; kd = kd + 1) begin
            if (r_wrq && wpR[kd] != (r_wkq == kd / 6)) cbad = 1'b1;
            if (kd < 12 && lwR[kd] != s3v) cbad = 1'b1;
        end
        for (kd = 0; kd < 56; kd = kd + 1)
            if ((st == S_OUT) ? tsR[kd] != (kd % 7 != 6 && oidx == 6 * (kd / 7) + kd % 7) : (r_fv && tsR[kd] != (r_fk == kd / 7))) cbad = 1'b1;
        if (s1v && aL0 != (s1k != 3'd0)) cbad = 1'b1;
        if (s1v && p0x != (s1k == 3'd0 && s1row == 7'd127)) cbad = 1'b1;
        if (rotR != {16{(r_dp && !si[7] && t == a_se) || r_ro2 || xr}}) cbad = 1'b1;
        if (st == S_IN && inpos != (47'd1 << (ic * 6 + il))) cbad = 1'b1;
        if (inqR != {6{in_v && st == S_IN}} || (inqR[0] && rdv_d)) cbad = 1'b1;
        if (r_dp && t > 5'd15) cbad = 1'b1;
        if (siN1 != siN[6:0] + 7'd1 || siNm1 != siN[6:0] - 7'd1) cbad = 1'b1;
        if (!bt_done && (tN != t_n || siN != si_n || dpL != dp_n)) cbad = 1'b1;   // bt_done is combinational: ld0 loads DP t0 directly
        if (dp_n != (st_n == S_DP) || pre_n != (st_n == S_PRE) || prep_n != (st_n == S_PREP) || in_n != (st_n == S_IN)) cbad = 1'b1;
        if (cbad) $display("CTL MISMATCH st %0d t %0d si %0d @%0t", st, t, si, $time);
    end
`endif
`ifdef SCE_DBG
    // row tags: prv chunk c holds row ptag[c]; sq lanes 4g.. hold (qtr[g], qtk[g]). A fire must find the row above in prv, the stream
    // chunk complete in sq; a write must find its row in prv; the gearbox must read its row from prv.
    reg [7:0] ptag [0:7];   reg [7:0] qtr [0:5];   reg [2:0] qtk [0:5];   reg [7:0] grow;   integer kt;
    always @(posedge i_clk) begin
        if (rq_s) begin
            for (kt = 0; kt < 8; kt = kt + 1) ptag[kt] <= 8'hFF;
            grow <= 8'hFF;
        end else begin
            if (fv) begin
                if (fd && ptag[fk] != {1'b0, frw} - 8'd1 && !(frw == 7'd1 && !wrp)) $display("TAG HAZARD U row %0d chunk %0d has %0d @%0t", frw, fk, ptag[fk], $time);
                for (kt = 0; kt < 6; kt = kt + 1)
                    if ((fk != lastk || 4 * kt <= lastl) && (qtr[kt] != {1'b0, frw} || qtk[kt] != fk))
                        $display("TAG HAZARD sq row %0d chunk %0d group %0d has %0d/%0d @%0t", frw, fk, kt, qtr[kt], qtk[kt], $time);
                ptag[fk] <= {1'b0, frw};
            end
            if (fwr && ptag[wra[2:0]] != {1'b0, wra[9:3]}) $display("TAG HAZARD write row %0d chunk %0d has %0d @%0t", wra[9:3], wra[2:0], ptag[wra[2:0]], $time);
            if (st == S_OUT) begin
                if (!cur_vld && rowin || cur_vld && rem < 8'd4 && rowin) begin
                    if (ptag[0] != grow + 8'd1) $display("TAG HAZARD gearbox start row %0d has %0d @%0t", grow + 8'd1, ptag[0], $time);
                    grow <= grow + 8'd1;
                end
                if (cur_vld && rem >= 8'd8 && 4 * oidx < wdp && ptag[oidx / 6] != grow)
                    $display("TAG HAZARD gearbox row %0d word %0d has %0d @%0t", grow, oidx, ptag[oidx / 6], $time);
            end
            if (pa) grow <= 8'hFF;
        end
        for (kt = 0; kt < 6; kt = kt + 1)
            if (ldA[kt]) begin
                qtr[kt] <= rdv_d ? {1'b0, rdr_d} : {1'b0, ir};
                qtk[kt] <= rdv_d ? rdk_d : ic;
            end
    end
`endif

    // ------------------------------------------------------------------ slot constants (see slot control)
    integer tki;
    always @(posedge i_clk) begin
        if (rq_k) tk <= 8'd0;
        else if (dp && t < 5'd2) for (tki = 0; tki < 8; tki = tki + 1)
            // pa: thl[7:0] <= K without the tinm compare (thl[7:0] = pend == 0 || pmg[0] ? 255 : min(pmk[0] ? th[0] : 255, bcol))
            tk[tki] <= ((pa && pw8) || (pr1 && wrp)) ? 1'b1 : pw8 ? !(th[NL-1] <= 24 * tki) : pa ? (pend != 0 && !pmg[0] && ((pmk[0] && th[0] <= 24 * tki + 23) || (!ovb && bcol <= 24 * tki + 23))) : (th[0] <= 24 * tki + 23);
    end

    // ------------------------------------------------------------------ datapath registers
    integer j0, j1;
    reg [TW-1:0]   tnew;                    // row entry leaving T[127] with the new seam's step in slot pins (higher slots cleared)
    reg [1:0]      tdd;                     // step of the row being pushed: 1 = lft, 2 = rgt
    reg            rq_t, prep_d, xr;
    reg  [1:0]     tsd [0:NL-1];
    reg  [1:0]     tm3 [0:NG-1];            // per group of T[127]: % 3 / % 9, registered from the value T[127] takes at this edge
    reg  [3:0]     tm9 [0:NG-1];
    reg  [1:0]     tddB;                    // step of the second row pushed in a two-row push
    reg [TW-1:0]   tnewB;                   // same as tnew for the entry leaving T[126]
    reg  [1:0]     tm3b [0:NG-1];           // per group of T[126]
    reg  [3:0]     tm9b [0:NG-1];
    // T[124..127] hold power-up X during the first backtrace (rows pushed up from below, T[0] / T[1] reset); every read of them is
    // masked by pins there, but a reconverging gate mapping lets the X through (tsd X with so[S_PREP] = 0). tok (0 until the first
    // S_PREP) zeroes them at the read; from the first S_PREP on (T[126] / T[127] = the reset zeros) the masks are transparent.
    reg            tok;
    wire [TW-1:0]  Tm124 = T[124] & {TW{tok}}, Tm125 = T[125] & {TW{tok}}, Tm126 = T[126] & {TW{tok}}, Tm127 = T[127] & {TW{tok}};
    wire [TW-1:0]  tnx127 = tupR[15] ? Tm125 : rotR[15] ? T[0]  : Tm127;
    wire [TW-1:0]  tnx126 = tupR[15] ? Tm124 : rotR[15] ? Tm127 : Tm126;
    integer        g1;
    integer        k1;
    reg  [7:0]     plq_n, plq;              // the row's last pixel (lane lastl = cw[lastl + 1] at the fire), registered with Lr for q0
    integer        kp;
    always @* begin
        plq_n = 8'd0;
        for (kp = 0; kp < 24; kp = kp + 1) if (lm_eq[kp]) plq_n = plq_n | cw[kp + 1];
    end
    reg  [14:0]    c0s;                     // c0v + cz, registered (both settle long before the final merge)

    always @(posedge i_clk) begin
        for (j0 = 0; j0 < 26; j0 = j0 + 1) cwr[j0] <= (j0 >= 2 && j0 < 26 && rpz[(j0 + 22) % 24]) ? p0r : cw[j0];
        for (j0 = 0; j0 < 24; j0 = j0 + 1) begin
            Ur[j0] <= Un[j0];
            {qcs[j0], qcu[j0]} <= sgx({1'b0, Rr[j0]} - {1'b0, Lr[j0]});   // straight from the q0 registers (no mux in front)
            {qls[j0], qdl[j0]} <= sgx({1'b0, Ur[j0]} - {1'b0, Lr[j0]});
            {qrs[j0], qdr[j0]} <= sgx({1'b0, Ur[j0]} - {1'b0, Rr[j0]});
            sU_r[j0] <= (j0 == 0) ? mwr[0] + {7'd0, czm} : mwr[j0];
            sL_r[j0] <= ((j0 == 0) ? msave : (j0 == 1) ? mwr[0] + {7'd0, czm} : mwr[j0 - 1]) + {7'd0, qdl[j0]} + {14'd0, qls[j0]};
            sR_r[j0] <= mwr[j0 + 1] + {7'd0, qdr[j0]} + {14'd0, qrs[j0]};
            cuA[j0] <= qcu[j0] + {7'd0, qcs[j0]};  cuB[j0] <= cuA[j0];
            mnr[j0] <= best_n[j0];
            bs2[j0]  <= ((j0 == 0) ? cs0 : mnr[j0] + {7'd0, cuB[j0]}) | {15{padm[j0] || (j0 == 0 && p0xd)}};
        end
        for (j0 = 0; j0 < 24; j0 = j0 + 1) dirr[2*j0 +: 2] <= dir_n[j0];
        // argmin stages (see argmin)
        for (j0 = 0; j0 < 6; j0 = j0 + 1) begin
            f4[j0] <= {bs2[4*j0 + 3] < bs2[4*j0 + 2], bs2[4*j0 + 3] < bs2[4*j0 + 1], bs2[4*j0 + 2] < bs2[4*j0 + 1],
                       bs2[4*j0 + 3] < bs2[4*j0],     bs2[4*j0 + 2] < bs2[4*j0],     bs2[4*j0 + 1] < bs2[4*j0]};
            w4[j0] <= w4n[j0]; w4i[j0] <= w4in[j0]; w4d[j0] <= w4dn[j0];
            w6[j0] <= w4[j0];  w6i[j0] <= w4i[j0];  w6d[j0] <= w4d[j0];
        end
        // (v1 = bs2 one stage on is ML[0..23]: the row-127 chunk is pushed at the same edge, the next push comes after w4 reads it)
        for (j0 = 0; j0 < 6; j0 = j0 + 1)
            for (j1 = j0 + 1; j1 < 6; j1 = j1 + 1) f6[fidx(j0, j1)] <= w4[j1] < w4[j0];
        yv <= yvn; yi <= yin; yd <= ydn;
        // bvp / gm reset: gm must be 0 when rq_c releases bm (the first argmin follows S_TAIL, not S_PRE)
        bvp <= rqx[5] ? 4'd0 : {bvp[2:0], s3v && s3row == 7'd127}; bkp[0] <= s3k; for (j0 = 1; j0 < 4; j0 = j0 + 1) bkp[j0] <= bkp[j0 - 1];
        ycv <= yv; yci <= yi; ycd <= yd; yck <= bkp[3]; ycc <= {bkp[3], 4'd0} + {1'b0, bkp[3], 3'd0} + {3'd0, yi};
        gm <= !rqx[5] && bvp[3];
        p0xd <= p0x; dirq <= dirr;
        if (p0xd) begin c0v <= cs0; c0d <= ltrr[0] ? 2'd2 : ltlr[0] ? 2'd1 : 2'd0; end
        c0s  <= c0v + {7'd0, cz};   plq <= plq_n;
        c0l  <= upd ? (c0s <= ycv) : (c0s <= bm);
        ltlr <= ltl_n; ltrr <= ltr_n;
        for (j0 = 1; j0 < 25; j0 = j0 + 1) mwr[j0] <= mwn[j0];
        mwr[0] <= mwn[0];   czm <= czq ? cz : 8'd0;           // M(i-1, 0) was stored without its |R-L| (cz of row i-1): czm is added in s1
        czq <= fd && (fk == 3'd0) && (frw != 7'd1);
        // column 0's missing |R-L|: |p1 - plast| once the last chunk is at q0 (plast = lane lastl = Lr[lastl + 1], or Rr[22] for lane 23)
        if (q0v && q0k == lastk) cz <= absn({1'b0, plq} - {1'b0, p1r});
        if (qav) msave <= mwr[23];
        // a firing chunk replaces the row above in prv (after the DP read it as U); the stream chunk loads as chunks land
        if (fv) lpv <= cw[24];
        if (fv && c0f) begin p0r <= sq[0]; p1r <= sq[1]; end
        for (j0 = 0; j0 < 128; j0 = j0 + 1)
            if (tupR[j0 / 8])      T[j0] <= (j0 == 0) ? tnewB : (j0 == 1) ? tnew : T[(j0 + 126) % 128];
            else if (rotR[j0 / 8]) T[j0] <= T[(j0 + 1) % 128];
        // T[0] / T[1] cleared at reset: the first pass pushes 63 times before S_PREP, so these power-up entries are T[126] / T[127]
        // at the first S_PREP (read by tsd / tnewB / tm3b before ever being written; logically masked by pins, but a reconverging gate
        // mapping turns the X into tsd X, p19e). T[1] is also read by tsd before the first push.
        if (rq_s) begin T[0] <= {TW{1'b0}}; T[1] <= {TW{1'b0}}; end
        // seam trajectories: the push of row r (cycle after its dec) stores col(r) - col(r + 1) as a trit; row 127 stores 0.
        // Two rows decoded: the first (tdd, from T[127]) is pushed to T[1], the second (tddB, from T[126]) to T[0]
        // S_DRN's last cycle pushes {row 128 (0), row 127 (d127)}; a decode pushes {row 2m + 2, row 2m + 1}, an upper-row
        // crossing pushes nothing (its step waits in tsv for the re-read of row 2m + 1)
        tdd  <= !dec ? 2'd0 : up ? {rgt1, lft1} : tsv;
        tddB <= dec ? {rgt0, lft0} : d127;
        if (rq_s) tsv <= 2'd0; else if (dec && xh1) tsv <= {rgt1, lft1};
        // tanc[k] is read (masked by k < pend) before seam k writes it: cleared at reset
        if (rq_s) for (k1 = 0; k1 < NL; k1 = k1 + 1) tanc[k1] <= 8'd0;
        else if (pa) for (k1 = 0; k1 < NL; k1 = k1 + 1) if (pins == k1) tanc[k1] <= bcol;   // bcol = row 0 of the new seam
        rq_t <= i_rst;
        tok  <= rq_s ? 1'b0 : (tok || pa);
        pa     <= !rq_t && bt_done;
        prep_d <= !rq_t && pa;
        xr     <= prep_d && dpL && !wrp;   // s0n: the replayed slot-0 rotate (rotR at pa + 2)
        // decoded steps for the next tc update: in S_PREP those of row 0's entry being pushed (tnewB), else those of T[1]
        // (stable for >= 7 cycles before a rotate, and row 1's entry from the first S_PRE cycle on)
        for (k1 = 0; k1 < NL; k1 = k1 + 1)
            if (!pa)                     tsd[k1] <= trit(tfld(T[1], k1 / 3), k1 % 3);
            else if (pins == k1)         tsd[k1] <= tddB;
            else if (pins < k1)          tsd[k1] <= 2'd0;
            else if (pins / 3 > k1 / 3)  tsd[k1] <= trit(tfld(Tm126, k1 / 3), k1 % 3);   // row 0's entry is built from T[126] (tnewB)
            else if (k1 % 3 == 0)        tsd[k1] <= tm3b[k1 / 3];
            else                         tsd[k1] <= trit({1'b0, tm9b[k1 / 3]}, 2'd1);
        hs[1] <= h1n;
        for (k1 = 2; k1 <= NL - 2; k1 = k1 + 1) hs[k1] <= tins(hs[k1 - 1], tc[k1], k1);
        // tc: next row's columns. S_PREP: row 0, then + step(T[0]) = row 1 (first S_PRE cycle, before any rotate); rotate: + step(T[1]); rows 128 / 129 wrap to rows 0 / 1
        if (rq_t) begin
            ar <= 7'd0; a126 <= 1'b0; a127 <= 1'b0;
            for (k1 = 0; k1 < NL; k1 = k1 + 1) begin tc[k1] <= 8'd255; th[k1] <= 8'd255; end
        end else if (pa) begin
            ar <= 7'd0; a126 <= 1'b0; a127 <= 1'b0;
            for (k1 = 0; k1 < NL; k1 = k1 + 1) begin
                th[k1] <= thl[8*k1 +: 8];
                tc[k1] <= (k1 >= pend) ? 8'd255 : (pins == k1) ? bcol : tanc[k1];   // row 0; stepped to row 1 next cycle (row 0's entry is pushed at this edge)
            end
        end else if (prep_d) begin
            for (k1 = 0; k1 < NL; k1 = k1 + 1) if (k1 < pend) tc[k1] <= tstep(tc[k1], tsd[k1]);
        end else if (rotR[0]) begin
            ar <= ar + 7'd1; a126 <= (ar == 7'd125); a127 <= a126;
            for (k1 = 0; k1 < NL; k1 = k1 + 1) begin
                if (!xr) th[k1] <= thn[8*k1 +: 8];   // xr: th = thl is already row 1's (row 0's entry steps nothing)
                if (k1 < pend)
                    tc[k1] <= a126 ? tanc[k1] : tstep(a127 ? tanc[k1] : tc[k1], tsd[k1]);
            end
        end
        // remainders of the entry that will sit in T[127] after this edge (for the push re-encode)
        for (g1 = 0; g1 < NG; g1 = g1 + 1) begin tm3[g1] <= tfld(tnx127, g1) % 5'd3; tm9[g1] <= tfld(tnx127, g1) % 5'd9; end
        for (g1 = 0; g1 < NG; g1 = g1 + 1) begin tm3b[g1] <= tfld(tnx126, g1) % 5'd3; tm9b[g1] <= tfld(tnx126, g1) % 5'd9; end
    end
    reg [4:0] tng, tngB;
    always @* begin
        tnew = {TW{1'b0}}; tnewB = {TW{1'b0}};
        for (g1 = 0; g1 < NG; g1 = g1 + 1) begin
            if (pins / 3 > g1 || pins >= NL) begin tng = tfld(Tm127, g1); tngB = tfld(Tm126, g1); end
            else if (pins / 3 < g1)  begin tng = 5'd0; tngB = 5'd0; end
            else case (pins % 3)
                0:       begin tng = {3'd0, tdd};                          tngB = {3'd0, tddB}; end
                1:       begin tng = {3'd0, tm3[g1]} + 5'd3 * {3'd0, tdd};  tngB = {3'd0, tm3b[g1]} + 5'd3 * {3'd0, tddB}; end
                default: begin tng = {1'd0, tm9[g1]} + 5'd9 * {3'd0, tdd};  tngB = {1'd0, tm9b[g1]} + 5'd9 * {3'd0, tddB}; end
            endcase
            tnew  = tnew  | ({{TW{1'b0}}, tng}  << (5 * g1));
            tnewB = tnewB | ({{TW{1'b0}}, tngB} << (5 * g1));
        end
    end
`ifdef SCE_DBG
    // the threshold pipeline must have settled from tc when th loads it at a rotate
    reg [8*NL-1:0] thref; integer tq0;
    always @* begin thref = {8*NL{1'b1}}; for (tq0 = 0; tq0 < NL; tq0 = tq0 + 1) thref = tins(thref, tc[tq0], tq0); end
    always @(posedge i_clk) if (!rq_t && rotR[0] && !pa && !prep_d && !xr && thn != thref) $display("TH HAZARD ar %0d @%0t", ar, $time);
    reg [8*NL-1:0] thcur; integer tq1;
    always @* for (tq1 = 0; tq1 < NL; tq1 = tq1 + 1) thcur[8*tq1 +: 8] = th[tq1];
    always @(posedge i_clk) if (xr && thcur != thref) $display("XR TH HAZARD @%0t", $time);
`endif

`ifdef SCE_DBG
    // M loop check: every read must see the previous row's chunk k at the tap (and chunk k+1 next to it); the line carries row/chunk tags.
    // Argmin check: every row-127 chunk has been reduced (and none is still in flight) when S_DRN registers the result.
    reg [6:0] lrow [0:7]; reg [2:0] lchk [0:7]; integer mk, tp, ntp;
    reg [41:0] tpR;   // logical one-hot tap (the tpP before the slot mapping)
    always @(posedge i_clk) for (mk = 0; mk < 42; mk = mk + 1) tpR[mk] <= (frw != 7'd1) && (tap_n == mk % 6 + 2);
    // shadow shift line: mwn must equal the tpR-selected entries of a plain 8-entry shift register
    reg [MW-1:0] shd [0:191]; reg [MW-1:0] shx; integer sk, sj;
    always @(posedge i_clk) if (lwR[0]) begin
        for (sk = 191; sk >= 24; sk = sk - 1) shd[sk] <= shd[sk - 24];
        for (sk = 0; sk < 24; sk = sk + 1) shd[sk] <= bs2[sk];
    end
    always @(posedge i_clk) if (q0v) begin
        for (sk = 0; sk < 25; sk = sk + 1) begin
            shx = {MW{1'b0}};
            for (sj = 0; sj < 6; sj = sj + 1) shx = shx | ({MW{tpR[6*(sk / 4) + sj]}} & (sk < 24 ? shd[24*(sj + 2) + sk] : shd[24*(sj + 1)]));
            if (shx !== mwn[sk]) $display("M LATCH MISMATCH lane %0d @%0t", sk, $time);
        end
    end
    reg [14:0] bs2_d [0:23];
    always @(posedge i_clk) for (mk = 0; mk < 24; mk = mk + 1) bs2_d[mk] <= bs2[mk];
    always @(posedge i_clk) begin
        if (s3v) begin
            for (mk = 7; mk > 0; mk = mk - 1) begin lrow[mk] <= lrow[mk - 1]; lchk[mk] <= lchk[mk - 1]; end
            lrow[0] <= s3row; lchk[0] <= s3k;
        end
        tp = 0; ntp = 0;
        for (mk = 0; mk < 6; mk = mk + 1) begin if (tpR[mk]) tp = tp | (mk + 2); if (tpR[36 + mk]) ntp = ntp | (mk + 1); end
        for (mk = 6; mk < 36; mk = mk + 1) if (q0v && tpR[mk] != tpR[mk % 6]) $display("M TAP SPLIT @%0t", $time);
        if (q0v && q0row >= 7'd2 && (tp != {nC} - 1 - qav - s1v - s2v - s3v || ntp != tp - 1 || lrow[tp] != q0row - 7'd1 || lchk[tp] != q0k ||
            (q0k < lastk && (lrow[tp - 1] != q0row - 7'd1 || lchk[tp - 1] != q0k + 3'd1))))
            $display("M HAZARD row %0d chunk %0d @%0t", q0row, q0k, $time);
        if (q0v && q0row == 7'd1 && tpR != 42'd0) $display("M HAZARD row 1 not zero @%0t", $time);
        if (fd && tap_n >= 3'd2 && tpo != 6'd1 << (tap_n - 3'd2)) $display("M HAZARD tpo @%0t", $time);
        // bm / c0l must be final in DN (both registered from the last update one cycle earlier)
        if (st == S_DRN && dn >= DN && (bvp != 4'd0 || gm || q0v || qav || s1v || s2v || s3v)) $display("M HAZARD argmin @%0t", $time);
        if (bvp[0] && (ML[0] != bs2_d[0] || ML[23] != bs2_d[23])) $display("M HAZARD v1 @%0t", $time);
    end
    integer nbot;
    always @(posedge i_clk) begin
        if (rq_c || bt_done) nbot = 0;   // (row 127 streams in during S_IN in the input pass)
        if (gm) nbot = nbot + 1;
        if (st == S_DRN && dn == DN && nbot != nC) $display("M HAZARD argmin count %0d @%0t", nbot, $time);
    end
    integer dq;
    always @(posedge i_clk) begin
        if (s3v && s3row == 7'd1 && p == 6'd0) begin
            $write("M1K%0d", s3k); for (dq = 0; dq < 24; dq = dq + 1) $write(" %0d/%0d", bs2[dq], dirr[2*dq +: 2]); $write("\n");
        end
    end
`endif
`ifdef SCE_DBG
    // pointer pairing: every word the backtrace reads was written in this pass, each written word holds rows {2m + 2, 2m + 1}
    integer opass [0:127];
    integer wpass [0:1023]; integer wi; reg [6:0] rg0 [0:1023], rg1 [0:1023]; reg [5:0] wm;
    initial for (wi = 0; wi < 1024; wi = wi + 1) wpass[wi] = -1;
    initial for (wi = 0; wi < 128; wi = wi + 1) opass[wi] = -1;
    always @(posedge i_clk) if (!rq_c) begin
        if (!bt && pwr) begin
            wm = s3row[0] ? s3row[6:1] : s3row[6:1] - 6'd1;
            wpass[{wm, s3k, 1'b0}] = p;  wpass[{wm, s3k, 1'b1}] = p;
            rg0[{wm, s3k, s3row[0]}] = s3row;  rg1[{wm, s3k, !s3row[0]}] = s3row;
        end
        if (bt && s3v) $display("PW WRITE IN BT @%0t", $time);
        if (issue && wpass[{pair_i, half_i}] != p) $display("PW STALE pair %0d half %0d @%0t", pair_i, half_i, $time);
        // group g = half % 2 holds row 2m + 2, the other group row 2m + 1 (the old pair-pairing check, now per group)
        if (issue && wpass[{pair_i, half_i}] == p && ((half_i[0] ? rg1[{pair_i, half_i}] : rg0[{pair_i, half_i}]) != {pair_i, 1'b0} + 7'd2 ||
                                                       (half_i[0] ? rg0[{pair_i, half_i}] : rg1[{pair_i, half_i}]) != {pair_i, 1'b0} + 7'd1))
            $display("PW ROW MISMATCH pair %0d half %0d @%0t", pair_i, half_i, $time);
        if (ovf_go) opass[ovrow] = p;
        if (issue && (opass[orow_i] != p || opass[orow_i2] != p)) $display("PW STALE nibble row %0d/%0d @%0t", orow_i, orow_i2, $time);
        if (orl && orv && !ovf_go) $display("PW OVF FULL row %0d @%0t", s3row, $time);
        if (bt && (orv || img_rd || dp_wr || finR[6])) $display("PW IMG BUSY IN BT @%0t", $time);
        for (wi = 0; wi < 12; wi = wi + 1) if (s3v && dirr[4*wi +: 2] == 2'd2 && dirr[4*wi + 2 +: 2] == 2'd1) $display("PW RL pair row %0d chunk %0d lane %0d @%0t", s3row, s3k, 2*wi, $time);
    end
`endif

    // synopsys translate_off
    // GPT29-1 checks: every stored row of a group has its orl by the stripe write; the backtrace reads stripes of this pass
    // holding the row's own orl bits; no legacy orec traffic in a stripe pass
    integer sp_l [0:127]; integer sp_w [0:31]; reg [31:0] sp_v [0:127]; integer si9, sj9;   reg [6:0] sr9; reg [6:0] sr0, sr1, sr2, sq0, sq1, sq2; reg sv0, sv1, sv2;
    initial for (si9 = 0; si9 < 128; si9 = si9 + 1) sp_l[si9] = -1;
    initial for (si9 = 0; si9 < 32; si9 = si9 + 1) sp_w[si9] = -1;
    always @(posedge i_clk) if (!rq_c) begin
        if (orl && stp) begin sp_l[s3row] = p; sp_v[s3row] = oaccm; end
        if (ovs_go) begin
            if (!(rdA[4:3] == 2'd0 && rdA[9:3] != 7'd0 && rdA[9:3] <= 7'd124) || ovrow != rdA[9:3] - 7'd2)
                $display("G29 GROUP row %0d ovrow %0d @%0t", rdA[9:3], ovrow, $time);
            for (sj9 = 0; sj9 < 4; sj9 = sj9 + 1) begin
                sr9 = {ovrow[6:2], 2'd0} + sj9 - 1;
                if (sr9 != 0 && sr9 != 127 && sp_l[sr9] != p) $display("G29 INCOMPLETE row %0d @%0t", sr9, $time);
            end
            sp_w[ovrow[6:2]] = p;
        end
        if (stp && (ovf_go || orv) && ovrow < 7'd123) $display("G29 LEGACY OREC row %0d @%0t", ovrow, $time);
        if (sbt && (sp_w[sba[9:5]] != p || sp_w[sba2[9:5]] != p)) $display("G29 STALE row %0d/%0d @%0t", orow_i, orow_i2, $time);
        sv0 <= sbt; sv1 <= sv0; sv2 <= sv1; sr0 <= orow_i; sr1 <= sr0; sr2 <= sr1; sq0 <= orow_i2; sq1 <= sq0; sq2 <= sq1;
        if (sv2 && (pqo[15:0] != sp_v[sr2][15:0] || pqo[31:16] != sp_v[sq2][31:16]))
            $display("G29 DATA row %0d/%0d got %h want %h/%h @%0t", sr2, sq2, pqo, sp_v[sr2][15:0], sp_v[sq2][31:16], $time);
    end
    // synopsys translate_on

    // hold-mux registers as scan flops: D = Q (hold), SI = new value, SE = load enable (SDFFQX1 [lib value] um^2 < DFFQX1 + AO22XL [lib value])
    localparam SD_ML = 0, SD_PRV = 0, SD_SQ = 0;   // 0: inferred enable flops, clock-gated by DC (-gate_clock)
    genvar sg, sb;
    generate
        for (sg = 0; sg < 24; sg = sg + 1) begin : g_ML
            wire [MW-1:0] nv = bs2[sg];
            wire        se = lwR[sg / 2];
            reg [MW-1:0] r; always @(posedge i_clk) if (se) r <= nv; assign ML[sg] = r;
        end
        // latch file: one hand ICG per slot and group of 2 lanes; enable = fe (s3 next cycle and this slot), the latch opens in the high
        // phase of the next cycle (the s3 cycle) and keeps ML's value from before the push at its end. The Q delay only matters in zero-delay RTL sim (the slot opening at the edge is read by flops
        // sampling at the same edge: real hold margin = ICG + latch delay); synthesis ignores it.
        for (sg = 0; sg < 7; sg = sg + 1) begin : g_FL
            for (sb = 0; sb < 12; sb = sb + 1) begin : g
                wire gc;
                TLATNCAX2 u_fcg (.ECK(gc), .E(fe[sg]), .CK(i_clk));
                reg [MW-1:0] la, lb;
                always @* if (gc) la = ML[2*sb];
                always @* if (gc) lb = ML[2*sb + 1];
                assign #0.2 FL[24*sg + 2*sb]     = la;
                assign #0.2 FL[24*sg + 2*sb + 1] = lb;
            end
        end
        for (sg = 0; sg < 192; sg = sg + 1) begin : g_prv
            wire [7:0] nv = cw[sg % 24 + 1];
            wire       se = cpR[sg / 8];
            if (SD_PRV) begin : s
                for (sb = 0; sb < 8; sb = sb + 1) begin : b
                    SDFFQX1 u_sd (.Q(prv[sg][sb]), .D(prv[sg][sb]), .SI(nv[sb]), .SE(se), .CK(i_clk));
                end
            end else begin : s
                reg [7:0] r; always @(posedge i_clk) if (se) r <= nv; assign prv[sg] = r;
            end
        end
        for (sg = 0; sg < 24; sg = sg + 1) begin : g_sq
            wire [7:0] nv = cq[sg];
            wire       se = ldA[sg / 4];
            if (SD_SQ) begin : s
                for (sb = 0; sb < 8; sb = sb + 1) begin : b
                    SDFFQX1 u_sd (.Q(sq[sg][sb]), .D(sq[sg][sb]), .SI(nv[sb]), .SE(se), .CK(i_clk));
                end
            end else begin : s
                reg [7:0] r; always @(posedge i_clk) if (se) r <= nv; assign sq[sg] = r;
            end
        end
    endgenerate
    // ------------------------------------------------------------------ GPT30-2.2 prefix mode
    wire [7:0] bmx1 = bmx + 8'd1, bmn1 = (bmn == 8'd0) ? 8'd0 : bmn - 8'd1;
    wire [3:0] rpre = (bmx1 < 8'd4) ? 4'd0 : div24(bmx1 - 8'd4) + 4'd1;
    wire [3:0] rsuf = 4'd8 - div24(bmn1);
    wire       pm_on = (bmx1 <= 8'd144) && (rsuf >= rpre + 4'd2) && (nseam >= 8'd13);
    wire       pm_n  = so[S_IN] ? 1'b0 : (bt_done && pp_w == 8'd184 && pp_wrn) ? pm_on : pm;
    always @(posedge i_clk) begin
        decq <= (st == S_BT) && dec;
        if (so[S_IN] || (bt_done && pp_wrn)) begin bmn <= 8'd255; bmx <= 8'd0; end
        else if (decq) begin
            if (bcol < bmn) bmn <= bcol;
            if (bcol + (wrp ? 8'd0 : {{(8-PW){1'b0}}, pend}) > bmx) bmx <= bcol + (wrp ? 8'd0 : {{(8-PW){1'b0}}, pend});
        end
        if (rq_k) begin pm <= 1'b0; pw8 <= 1'b0; pr1 <= 1'b0; end
        else begin
            pm <= pm_n;
            if (bt_done) begin pw8 <= pm_n && pp_w == 8'd184 && pp_wrn; pr1 <= pm_n && pp_w == 8'd180; end
        end
        pr1q <= pr1;
    end
// synopsys translate_off
    reg [9:0] g30_lra; reg [23:0] g30_nd; integer g30_l, g30_t, g30_b;
    always @(posedge i_clk) begin
        if (bt_done && pm_n && pp_w == 8'd184 && pp_wrn && !pm) $display("G30 ON bmn %0d bmx %0d rpre %0d rsuf %0d @%0t", bmn, bmx, rpre, rsuf, $time);
        if (img_rd && !finR[6]) begin
            g30_lra <= rd_addr;
            if (pm) begin
                g30_t = (rd_k == 3'd7) ? w_img - 8'd168 : 24;  g30_nd = 24'd0;
                for (g30_l = 0; g30_l < g30_t; g30_l = g30_l + 1) begin
                    if (pr1) g30_b = (g30_l + 4) % 24;
                    else if (rd_k == 3'd7 && w_img == 8'd176) g30_b = (g30_l < 4) ? g30_l : g30_l + 12;
                    else if (rd_k == 3'd7 && w_img == 8'd172) g30_b = g30_l + 12;
                    else g30_b = g30_l;
                    g30_nd[g30_b] = 1'b1;
                end
                for (g30_b = 0; g30_b < 20; g30_b = g30_b + 1)
                    if (g30_nd[g30_b] && ((mw_c && bufG[g30_b / 4]) || (ovs_go && g30_b >= 8)))
                        $display("G30 CONFLICT bank %0d read %0d.%0d @%0t", g30_b, rd_addr[9:3], rd_k, $time);
            end
        end
        if (pw8 && dp_wr && !img_rd && wra[2:0] != 3'd7 && g30_lra[9:3] == wra[9:3] && g30_lra[2:0] <= wra[2:0])
            $display("G30 OVERWRITE row %0d chunk %0d before read @%0t", wra[9:3], wra[2:0] + 3'd1, $time);
    end
// synopsys translate_on
// synopsys translate_off
    always @(posedge i_clk) if (bt && (q_i != half_i[0] || slg != (stp && orow_i < 7'd123) || oi1 != orow_i + 7'd1 || oi21 != orow_i2 + 7'd1))
        $display("G31 MISMATCH q %b/%b slg %b oi1 %0d/%0d @%0t", q_i, half_i[0], slg, oi1, orow_i + 7'd1, $time);
// synopsys translate_on
endmodule
