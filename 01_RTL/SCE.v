`define RSK
`ifdef RSK
`define R_INP
`endif
`define R371_SRX
`define R371_SRC
`define R393_OH
`define R370_NOICG
`define CYC_WB16
`define CYC_PF
`define CYC_DRN
`define R370_ICG
`define R370_WG
`define R370_SN
`define R370_RT
`define R370_XR_A
`define R370_XR_B
`define R370_XR_C
`define R370_YV
`define R370_DLB
`define R370_SOD
`define R370_XRQ
`define R370_RTQ
`define R370_K7
`define R370_BTP
`define R370_BHQ
`define R370_PPS
`define R370_RTP
`define R370_REM
`define R370_P0R
`define R370_I144
`define R370_IQP
`define R370_FB_R95
`define R370_SBM

`define R370_FB_DLB
`define R370_I22W
`define R370_I22R
`define R370_BLR
`define R370_RG4
`define R370_SN7
`define R370_LJ6
`define R371_S2R
`define R370_SBR
`define R370_XRS
`define R370_XK7
`define R370_XPA
`define H365_OD
`define H365_RDY
`define S3_TLR
`define S3_TR
`define S3_TCQ
`define S3_PSEL
`ifndef R370_ICG
`define S3_ICEN
`endif
`define R_DP6
`define R_RING
`define R_PP
`define R_SI
`define R_T
`define R_DM
`define R_ODR
`define R_TH0
`define SCE353_ICGX
`define SCE353_TRING
`define CYC_A
`define CYC_B
`define CYC_C
`define LSK_CUTA
`define LSK_CUTB
`define LSK_HL4
`define LSK_V3
`define LSK_TQ
`define LSK_WRP
`define LSK_C6
`define M_PQO
`define M_CP
`define M_ICEN
`ifdef S3_TLR
`undef R_TH0
`endif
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
// SCE353 (cTm f35bc839 + separable defines SCE353_PH3B / SCE353_ICG / SCE353_TRING)
// cR = cTm + pixel shift line (prv -> P1..P7 behind cwr) + paced S_OUT (extra-census)
// + S_IN chunk-wide writes from cwr (extra-census sin.py)
// SCE354: + SCE353_ICGX (msave shares mwr[24] ICG) / RDO_THR (no speculation after 2 redos) defines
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
`ifdef S3_TR
    reg  [3:0]  st_o;   wire [3:0] st;     // S3: st from hand flops (end of module); st_o = the original register, reference only
`define S3ST st_o
`else
    reg  [3:0]  st;
`define S3ST st
`endif
    reg  [7:0]  nseam;
    wire [6:0]  ir;
    wire [2:0]  ic, il;
    reg  [5:0]  p;              // seams found so far
    wire [7:0]  w_img;          // width stored in SRAM (still holding the pending seam if rm)
    reg  [PW-1:0] pend;           // seams found but not yet written back (T holds their thresholds)
    reg  [PW-1:0] pins;           // pending seams that existed before the seam being backtraced
`ifdef R370_PPS
    reg  [PW-1:0] r370_pins_o;    // SCE370 PPS: control-block reference (SCE_DBG)
`define R370PINS r370_pins_o
`else
`define R370PINS pins
`endif
    wire        wx;             // write-back pass whose last stored chunk is full (w = 24k): nR = nck(w), no spare read for orec, banks 20..23 free in the chunk lastk write
    wire        wrp;            // this DP pass writes the compacted rows back
    reg  [7:0]  wdp;            // width after removal
    reg  [7:0]  lastj;          // wdp - 1
`ifdef R370_LJ6
    wire [4:0]  r370_ljd6;      // SCE370 LJ6: == lastj / 6
`endif
    reg  [3:0]  nR; wire [3:0] nC;         // chunks to read / to compute
    wire [2:0]  lastk;
    reg  [4:0]  lastl;
    reg  [23:0] lm_eq, lm_gt;     // lane == lastl / lane > lastl, registered (lastl is stable well before first use)
    integer     lm;
    always @(posedge i_clk) for (lm = 0; lm < 24; lm = lm + 1) begin lm_eq[lm] <= (lm == lastl); lm_gt[lm] <= (lm > lastl); end
    reg  [7:0]  si;             // slot (row being read), 0..128
    reg  [4:0]  t;              // cycle inside the slot
`ifdef S3_TR
    reg  [7:0]  orow_o; wire [7:0] orow;   // S3: orow from hand flops; orow_o reference only
`define S3OR orow_o
`else
    reg  [7:0]  orow;
`define S3OR orow
`endif
    reg         rbusy; wire rowin, cur_vld;  // S_OUT: read burst / next row's chunk 0 is in prv / a row is in the gearbox
`ifdef R370_RT
    reg  [3:0]  rt_o; wire [3:0] rt;   // SCE370: rt from hand flops (rt_o = reference)
`define R370RT rt_o
`else
    reg  [3:0]  rt;
`define R370RT rt
`endif
`ifdef R370_REM
    reg  [7:2]  rem_hi;
    wire [1:0]  rem_lo;
    wire [7:0]  rem = {rem_hi, rem_lo};
`else
    reg  [7:0]  rem;
`endif
    reg         rg4;   // == (rem >= 4), registered from rem_n so the S_OUT gearbox / od / oidx selects start at a flop
    reg  [3:0]  dn;             // drain counter for the argmin pipeline
    localparam  DN = 4'd9;      // last S_DRN cycle: the argmin (bq/bl/bcol) is registered at its end
    wire [4:0]  bq;             // backtrace: 6-column quarter of the current column
`ifdef R370_XR_C
    reg  [5:0]  r370_bl_o;   // SCE370 XR_C reference (SCE_DBG)
`endif
    wire [5:0]  bl;             // one-hot lane inside quarter bq
    reg  [7:0]  bcol;
    reg         iss;            // backtrace: still issuing pointer reads
    wire [4:0]  ra;             // next row group (4 rows) to issue
    wire [1:0]  ent;            // entry (top row) of the group at ra
    reg         tv0, tv1, tv2, tv3;  // tags of the four pointer-read stages (address reg / SRAM Q / pqr / composite)
    reg  [4:0]  tg0, tg1, tg2, tg3;  // row group of each stage
    reg  [1:0]  te0, te1, te2, te3;  // entry (top row to decode) of each stage
    reg  [4:0]  qs0, qs1;            // quarter of the read in the SRAM / pin stages
    reg  [3:0]  ro;                  // one-hot rotation: row j of the word in pqr sits in macro (j + x) % 4
    reg  [7:0]  ks;                  // one-hot chunk of the word in pqr (overflow bit select)
    reg         en3, en2, en1;       // rows 3 / 2 / 1 are decoded (entry >= 3 / 2 / 1) for the word in pqr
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
    reg  [6:0]  s3rm;           // s3row - 1 = {group, j}
    reg  [9:0]  pa_r [0:3];     // pointer SRAM pins, all registered, one per macro
    reg         pcen_r [0:3], pwen_r [0:3];
    reg  [31:0] pqr;            // pointer Q
`ifdef M_PQO
    wire [31:0] pqo;            // = iqr[191:160]: same D (iq) and CK, the copy was redundant
`else
    reg  [31:0] pqo;            // image banks 20..23 Q (overflow bits)
`endif
    reg  [31:0] pd;             // pointer write data: one quarter byte per macro
    wire [31:0] oacc;
    reg  [31:0] orec, oaccm;    // overflow bits of the quarter code: [8 bank + k], of the row being written / of the last finished row
    reg         s3l;            // s3k == lastk, registered off the lastk fanout
    reg  [6:0]  ovrow;          // image row that orec goes to (chunk 7, banks 20..23)
    reg         orv;            // orec waiting for a free cycle of banks 20..23
    reg  [3:0]  o_cen;  reg o_wen;  reg [9:0] oa [0:3];    // pins of image banks 20..23
    reg         ovf_go;         // orec is written this cycle
    reg  [1:0]  tsv3, tsv2, tsv1;   // steps of rows 3..1 of the group saved when a decode left the quarter before the group's row 0
    wire [47:0] dirr;           // dir_n registered (s3), 2 bits per lane (SCE347 fl3: per-lane regs in g_dp)
`ifdef H365_OD
`ifdef SCE_DBG
    reg  [31:0] od;                // reference only (H365)
`endif
`else
    reg  [31:0] od;
`endif
    reg  [31:0] in_d;           // input registered once: the testbench drives on the clock edge
    reg         in_v;
    wire        ov;
    reg         isw;            // the cycle after a row's last input word (its last chunk is computed)

    wire [7:0]  sq  [0:23];
    reg  [7:0]  sqr [0:23];     // SCE347 ff4: sq flops (hand-ICG clocked, g_sqc)     // stream chunk: the last chunk landed (SRAM read with seams removed, or input words)
    wire [7:0]  pl  [0:167];   // cR: pixel shift line P1..P7 (stage m, lane e at 24 (m - 1) + e); P1 <- cwr[1..24] on every fire
    reg  [29:0] utR;           // cR: one-hot U tap (P3..P7 = fires per row - 1), per 4 lanes: [5 (lane / 4) + m - 3]
    reg  [2:0]  utx;
    reg  [5:0]  ws;            // cR: S_OUT one-hot aligned word of the chunk in cwr (oidx % 6)
    reg  [2:0]  opg;           // cR: S_OUT read pace counter
    reg  [4:0]  ofd;           // cR: S_OUT delay of the last chunk's own fire (frl)
    reg  [3:0]  nRm1, nRm2;
`ifdef R370_RTQ
    reg         r370_rteq;   // SCE370 RTQ: registered (rt == nRm1)
`endif
    wire        o_iss, o_r3s, o_r3;   // cR: S_OUT issues a read at the next edge / read 2 of a row
    wire [7:0]  p0r; reg [7:0] lpv, p1r;  // last lane of the previous chunk, row pixels 0 and 1 (captured with chunk 0)
    wire [7:0]  cz;             // |p1 - plast| of the last row computed (the |R-L| term column 0 was computed without)
`ifdef RSK
    // R-skip. The write-back pass seeds stored column 72. The prefix
    // moves left by one lane per pending seam, the PTR grid stays fixed.
    wire rs, rs_seed; reg rs_bad, rs_hi, rs_zero;
    wire rs4 = 1'b0;
    wire [1:0] rs_miss;
    wire [1:0] rs_off = rs ? pend[1:0] : 2'b00;
    wire [2:0] lastk_e = rs ? 3'd3 : lastk;
    // R and L seed/consume in disjoint passes. Both use the same four
    // image banks, the same held data and the same suffix/prefix minimum.
    reg rs_have;
    wire rs_cap, rs_grant;
    // Decode the pass mode before the DP pipeline fills. Only the
    // schedule needs the decision on the BT edge.
    reg [3:0] rs_shift;
    reg rs_fast_q;
    wire [47:0] rs_dn;
    wire [47:0] rs_dir;
    always @(posedge i_clk) begin
        rs_shift <= 4'b0001 << rs_off;
    end
    reg [7:0] rs_plast;
    wire [4:0] rs_lane = 5'd24 - {3'd0,rs_off};
`endif
    localparam MW = 15;        // M width (ML / FL / shadow follow it)
    wire [MW-1:0] ML  [0:23];    // M line: entry e (lanes 24e..24e+23) = the e-th most recently written chunk. 15 bits: U is always
                                // legal and dRL <= 255, so M <= 255 r and every candidate <= 32,640 < 15'h7fff
    reg  [14:0] msave;
    // left-skip (Fable F3 V2): skip chunks 0..2 (cols 0..71 + dummy chunk 3) in passes whose new seam stays right of column 98
`ifdef LSK_WRP
    reg         hw, hwD, skt1, tz0, tz1, dmW;   reg [6:0] dmRq, dmRa, dmRs, dmRw;   wire dmy_n;
`endif
    reg         fv, fd;   reg [2:0] fk;   reg [6:0] frw;
    // SCE347 fl3: elastic DP pipeline. The whole q0..s3 pipeline and the M line advance only on a fire (adv), so 4 chunks are
    // always in flight and the M-line read of chunk (i, k) is the fixed entry nC - 5. lk passes free-run (as before); tail
    // free-runs the drain from the last fire of row 127 until pa (S_DRN / argmin timing as before).
    reg         tail;
`ifdef RDO_THR
    reg  [1:0]  rdn;
`endif
    wire lk, lkA, lkC, ckpe; reg lk_n, skt, dmQ, dmA, dmS, dmC, dmM, ckhv, ckgr, bcl, ckv, ckc, ckbad, rdo, rdp, hl, hlD, iwen16_r;
`ifdef RSK
    // The shared DP gate enable is the registered next value of
    // fv || lk || rs || tail. Keep the write-control fanout separate.
    wire        adv;
    wire        adv_write = fv || lk || rs || tail;
`else
    wire        adv  = fv || lk || tail;
`endif
`ifdef RSK
    wire        push = s3v && adv_write;
`else
    wire        push = s3v && adv;
`endif
`ifdef LSK_C6
    // SCE345 C6: second left-skip regime at stored widths 164 / 160 (non-write-back passes 25..27, 29..31). A skip row reads
    // chunks 1..6 (chunk 1 = dummy fire: pixel context of cols 46..48 and the R candidate of col 47 from M(i-1, 48)), 6-cycle slot.
    // Checkpoint {M(i,47), dir R, overflow bits of chunks 0..1} lives in the pointer macros at {i[6:2], chunk 7, i[1:0]} (unused
    // when nC <= 7). Seeded by the write-back passes into 164 / 160 (passes 24 / 28): captured at s3 of chunk 1 into ckq, written
    // in a free pointer cycle (hv6). Skip pass: row i + 1's word is read in row i's dummy s3 cycle (the only free pointer cycle),
    // row 1's at pa; it lands in ckR three cycles later and the regime-A compare / msave / oacc restore use it unchanged.
    reg         cw6, cs6, c6m, c6pe, hv6, ck6v, c6lost, bqlo6, c6x, c6y, c6q1, c6q2, c6q3;
    reg  [6:0]  c6r;
    wire        c6rd, c6w, c6cap;
    wire [6:0]  c6a;
`ifdef CYC_C6D
    reg deep, low71;  // certificate format chosen at the seed edge, fixed until next seed
    wire [2:0] cutchunk = deep ? 3'd2 : 3'd1;
    wire [2:0] aftercut = deep ? 3'd3 : 3'd2;

`define DMK(x) ((lkA && (x) == 3'd3) || (lkC && (x) == cutchunk))
`else
`define DMK(x) ((lkA && (x) == 3'd3) || (lkC && (x) == 3'd1))
`endif
`else
`define DMK(x) (lk && (x) == 3'd3)
`endif
    reg  [4:0]  bqmin;
`ifdef LSK_TQ
    reg         bqlo, rdoT, rdoM;
    reg  [7:0]  lj1;
`define RDO (rdo | rdoT | rdoM)
`ifdef S3_TCP
    wire [7:0]  tcP;   // S3: tc[pins] mirror (hand flops, end of module)
`define S3TP tcP
`elsif S3_PSEL
    wire [7:0]  tcS;   // S3c: tc[pins] as an AND-OR select from the one-hot pins flops (end of module)
`define S3TP tcS
`else
`define S3TP tc[pins]
`endif
`else
`define RDO rdo
`endif
    reg  [14:0] mprev;
    reg  [14:0] nR95;
    wire og_line, og_or, og_oc, og_nr_en, og_ck_en, og_seed3, og_k3, og_restore, og_read3, og_read7, og_s12;
    wire og_pwr, og_hi, og_lo;
    wire [31:0] ckq; reg [31:0] ckR;
    reg  [6:0] ckrw; reg [6:0] ckRr;
    reg  [9:0]  ia16_r;
    reg  [7:0]  thS [0:NL-1];
`ifdef R370_XR_A
    reg  [14:0] r370_sbm_o;   // SCE370 XR_A reference (SCE_DBG)
`endif
    reg  [14:0] sbm;  reg [4:0] sbi;  reg [2:0] sbk;  reg [7:0] sbc;  reg [1:0] sbd;
    wire [31:0] ckw;
    wire        ckg, ckt, ckmask, lkL, rdg;
    // SCE339: the T array (128 x base-3 entries, rotated per row) is replaced by the stationary planes G_PL (one per pending slot)
    reg  [7:0]  qcu [0:23];     // qa: R-L, U-L, U-R in ones' complement magnitude (d ^ sign); |d| = q + sign, the signs are
    reg  [7:0]  qdl [0:23];     // carry-ins of the s1 sums (L costs |R-L| + |U-L|, R |R-L| + |U-R|)
    reg  [7:0]  qdr [0:23];
    wire [23:0] qcs, qls, qrs;

`ifdef H365_RDY
    wire        rdy;            // H365: = ~h_rq (the inverted-store flop behind the o_in_ready driver)
`ifdef SCE_DBG
    reg         rdy_ref;
`endif
`else
    reg         rdy;            // o_in_ready straight from a flop (== st == S_IN, from the shadow's next state)
    assign o_in_ready  = rdy;
`endif
`ifndef H365_OD
    assign o_out_data  = od;
`endif
    assign o_out_valid = ov;

    // ------------------------------------------------------------------ slot control
    // Control flags registered one cycle ahead from the next-state shadow (cycle-identical, SCE_DBG checks them):
    // so = one-hot st, se_r = slot_end. Wide selects below are replicated per group of <= 64 flops.
    reg  [9:0]  so;
    reg         se_r;
    wire        dp        = so[S_DP];
`ifdef R_SI
    reg         si7;                     // SCE360: == si[7] (si itself only feeds SCE_DBG)
    wire        last_slot = si7;
`else
    wire        last_slot = si[7];
`endif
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
`ifdef R370_K7
    reg         r370_k7;   // SCE370 K7: registered (rd_k == 7), loaded with rdA
`define R370K7 r370_k7
`else
`define R370K7 (rd_k == 3'd7)
`endif
    wire [9:0]  rd_addr   = rdA;
    // Thresholds of the row at T[0] (out[O] = stored[O + #{t_i <= O}], 255 = unused). They are rebuilt from the raw seam
    // columns by inserting the pending seams in the order they were found (each column is in the coordinates it was found in).
    // th is a register loaded at each rotate from the next row's columns tc (one row ahead), sorted one insertion per cycle (hs[j] after
    // seams 0..j, then the last seam); at S_PREP row 0 gets the new seam inserted into the old row-0 thresholds still in th.
`ifdef RSK
    reg [7:0] th_hold [0:NL-1];
    reg [7:0] rs_th1;
    wire rs_first1;
    wire [7:0] th [0:NL-1];
    genvar rs_t;
    generate for (rs_t=0;rs_t<NL;rs_t=rs_t+1) begin : G_RTH
        assign th[rs_t] = (rs_t==1 && rs_first1) ? rs_th1 : th_hold[rs_t];
    end endgenerate
`else
    reg  [7:0]  th [0:NL-1];
`endif
`ifdef S3_TCQ
    reg  [7:0]  tc_o [0:NL-1];   wire [7:0] tc [0:NL-1];   // S3: tc from hand flops; tc_o reference only
`define S3TC tc_o
`else
    reg  [7:0]  tc [0:NL-1];
`define S3TC tc
`endif
                   // column of pending seam k in row ar + 1 (255 = slot unused)
    reg  [7:0]  tanc [0:NL-1];              // column of pending seam k in row 0
    wire [6:0]  ar;                         // row at T[0]
    wire        a126, a127;                 // registered ar == 126 / 127 (keeps the compare off the tc mux select)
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
`ifdef S3_TLR
`ifndef S3_TLRM
`define S3_TLMW
`endif
`endif
`ifdef S3_TLMW
    reg  [8*NL-1:0] tlr;  wire [8*NL-1:0] tlmr;   // S3: tlmr = tlr - 1 per lane, combinational (parallel to tinr's tlr <= bcol compare)
    genvar tlg;
    generate for (tlg = 0; tlg < NL; tlg = tlg + 1) begin : G_TLM assign tlmr[8*tlg +: 8] = tlr[8*tlg +: 8] - 8'd1; end endgenerate
    integer tli;
    always @(posedge i_clk) for (tli = 0; tli < NL; tli = tli + 1) tlr[8*tli +: 8] <= pmk[tli] ? th[tli] : 8'd255;
`else
    reg  [8*NL-1:0] tlr, tlmr;
    integer tli;
    always @(posedge i_clk) for (tli = 0; tli < NL; tli = tli + 1) begin
        tlr[8*tli +: 8]  <= pmk[tli] ? th[tli] : 8'd255;
        tlmr[8*tli +: 8] <= (pmk[tli] ? th[tli] : 8'd255) - 8'd1;
    end
`endif
    function [8*NL-1:0] tinr;
        input [8*NL-1:0] tl; input [8*NL-1:0] tm; input [7:0] c; input [NL-1:0] mg;
        reg [NL-1:0] tle; integer i;
        begin
`ifdef RSK
            for (i=0;i<NL;i=i+1)
                tle[i] = (tl[8*i+4 +: 4] < c[7:4]) ||
                         ((tl[8*i+4 +: 4] == c[7:4]) && tl[8*i +: 4] <= c[3:0]);
`else
            for (i = 0; i < NL; i = i + 1) tle[i] = (tl[8*i +: 8] <= c);
`endif
            for (i = 0; i < NL; i = i + 1)
                if (mg[i])                      tinr[8*i +: 8] = 8'd255;
                else if (tle[i])                tinr[8*i +: 8] = tl[8*i +: 8];
                else if (i == 0 || tle[i - 1])  tinr[8*i +: 8] = c;
                else                            tinr[8*i +: 8] = tm[8*(i - 1) +: 8];
        end
    endfunction
`ifdef R_TH0
    wire [8*NL-1:0] th0 = tinm(thv, bcol, pmk, pmg);
`else
    wire [8*NL-1:0] th0 = tinr(tlr, tlmr, bcol, pmg);
`endif
    reg  [8*NL-1:0] thl;                    // th as pa loads it (row 0 of the next pass); DP t0 reads it before th holds it
    integer thj;
    always @* for (thj = 0; thj < NL; thj = thj + 1) thl[8*thj +: 8] = (thj < pend) ? th0[8*thj +: 8] : 8'd255;
    // div24(thl[7:0]) without the tinm compare: th0[0] = pmg[0] ? 255 : min(pmk[0] ? th[0] : 255, bcol), div24 is monotonic
    wire [3:0] kxt = div24(th[0]), kxb = div24(bcol);
    wire [3:0] knx0 = (pend == 0 || pmg[0]) ? 4'd7 : (pmk[0] && kxt < kxb) ? kxt : kxb;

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
`ifdef R_PP   // SCE360: the second-stage copies are wires (inputs only change at bt_done / the redo edge)
    reg  [7:0]  pp_wn0, pp_wl0, pp_ll;   reg [3:0] pp_nR0, pp_nC, pp_lk;   reg pp_x0;
    wire [7:0]  pp_wn = pp_wn0, pp_wl = pp_wl0;   wire [3:0] pp_nR = pp_nR0;   wire pp_x = pp_x0;
`else
    reg  [7:0]  pp_wn0, pp_wn, pp_wl0, pp_wl, pp_ll;   reg [3:0] pp_nR0, pp_nR, pp_nC, pp_lk;   reg pp_x0, pp_x;
`endif
    wire [7:0]  pp_w   = wrp ? wdp : w_img;
    wire [PW-1:0] pp_pe = (wrp ? {PW{1'b0}} : pend) + 1'b1;
    wire        pp_wrn  = (pp_pe == NL) && ({2'd0, p} + 8'd1 != nseam);   // the next pass writes back
    always @(posedge i_clk) begin
        pp_wn0 <= pp_w - pp_pe;   pp_nR0 <= pp_wrn ? nck(pp_w) : nck(pp_w + 8'd4);   pp_x0 <= pp_wrn && (nck(pp_w) != nck(pp_w + 8'd4));   // one read more when the last chunk uses lanes 20..23: that read frees banks 20..23 for orec
        pp_wl0 <= pp_wn0 - 8'd1;   pp_nC <= nck(pp_wn0);   pp_lk  <= div24(pp_wl0);
`ifndef R_PP
        pp_wn  <= pp_wn0;   pp_nR <= pp_nR0;   pp_x <= pp_x0;   pp_wl  <= pp_wl0;
`endif
        pp_ll  <= pp_wl - {pp_lk, 4'd0} - {1'b0, pp_lk, 3'd0};
    end

    // ------------------------------------------------------------------ image SRAM
    wire [191:0] iq;
`ifdef R370_GARB
    wire [191:0] r370_iqg;   wire [31:0] r370_pqg;   // sim only: Q randomized after an original CEN=1 edge
`endif
    reg  [191:0] idat_c;
    reg  [7:0]   cwr [0:25];                // q0: cw registered (lane lastl + 2 of the last chunk replaced by pixel 0: R wraps); write-back data              // icen/iwen/ia are flops, D is idat_c (its sources in_dd / finD / wpR lag one cycle so it matches
                                            // the registered controls); Q is registered into iqr: 2 cycles more read latency
    reg  [23:0]  icen_c;
    reg          iwen_c;
    reg  [9:0]   ia_c;
    reg  [191:0] iqr;
`ifdef R371_SRC
    reg ini_c;
`endif
`ifdef R370_IQP
    wire iq164_q, iq166_q;
`ifdef R370_GARB
    wire [1:0] iq_pins_d = {r370_iqg[166], r370_iqg[164]};
`else
    wire [1:0] iq_pins_d = {iq[166], iq[164]};
`endif
    // Same unreset sample edge. The existing DC *u365_fq dont_touch pins the raw captures.
    DFFHQX4 u_iq164_u365_fq (.Q(iq164_q), .D(iq_pins_d[0]), .CK(i_clk));
    DFFHQX4 u_iq166_u365_fq (.Q(iq166_q), .D(iq_pins_d[1]), .CK(i_clk));
    wire [31:0] iq_high = {iqr[191:167], iq166_q, iqr[165], iq164_q, iqr[163:160]};
`endif
    reg          k7p2d;                 // k7p2 one cycle on: lanes 20..23 of the last chunk lie beyond the stored row (banks 20..23 may be writing orec), zero in iqm
`ifdef M_PQO
`ifdef R370_IQP
    assign pqo = iq_high;
`else
    assign pqo = iqr[191:160];
`endif
`endif
`ifdef CYC_A
    // SCE342 (a): pass 16 (stored 176 -> 172) pairs each row's chunk-7 write (4 bytes) with the next row's chunk-7 read: the
    // bytes are held in hb and written to banks 12..15 of {row, 7} (the 176 read only uses banks 0..7). Row 127 writes banks
    // 12..15 directly. Every later read of the 172 format (w_img == 172) takes lanes 0..3 of chunk 7 from banks 12..15.
    reg          pm, f7, kd, wfd_q, dfr1, dfr2, hv, prw, rlw_r, rm7, rm7d;
    reg  [6:0]   hrow;
    wire [31:0] hb;
    wire         prq, rlw;
`ifdef R370_IQP
    wire [191:0] iqm = {k7p2d ? 32'd0 : iq_high, iqr[159:32], rm7d ? iqr[127:96] : iqr[31:0]};
`else
    wire [191:0] iqm = {k7p2d ? 32'd0 : iqr[191:160], iqr[159:32], rm7d ? iqr[127:96] : iqr[31:0]};
`endif
`else
`ifdef R370_IQP
    wire [191:0] iqm = {k7p2d ? 32'd0 : iq_high, iqr[159:0]};
`else
    wire [191:0] iqm = {k7p2d ? 32'd0 : iqr[191:160], iqr[159:0]};
`endif
`endif
    reg  [31:0]  in_dd;
    reg  [5:0]   finD;
    reg  [2:0]   wk_d;
`ifdef M_ICEN
    reg  [5:0]   icenG;                  // [0..4]: banks 4g..4g+3; [5]: banks 20..23 (o_cen)
    wire [23:0]  icen;
    genvar m8ni;
`ifndef S3_ICEN
    generate for (m8ni = 0; m8ni < 24; m8ni = m8ni + 1) begin : G_ICEN assign icen[m8ni] = icenG[m8ni / 4]; end endgenerate
`endif
`else
    reg  [23:0]  icen;
`endif
`ifdef R370_ICG
    wire [23:0]  r370_ick;   wire [3:0] r370_pck;   wire ini_d;   // SCE370 gated SRAM clocks / static CEN
`endif
`ifdef R370_I144
    // Keep the original register names for the neighboring data bits.
`ifdef R370_GARB
    wire [191:0] img_capture = r370_iqg;
`else
    wire [191:0] img_capture = iq;
`endif
    wire img144_q;
`ifdef RSK
    // Bank 20..23 reads belong to the BT port when tv1 is asserted.
    // Reuse their odd data flops for the selected bit of each pair.
    integer rs_pair_i;
    wire rs_use_even = tv1 && !qs1[2];
`endif
    DFFHQX4 u_iqr144_u365_fq (.Q(img144_q), .D(img_capture[144]), .CK(i_clk));
    always @* iqr[144] = img144_q;

`endif
    reg          ovw_r;  reg [31:0] od_r;
`ifdef R370_I22W
    // SCE371 I22W (GPT img22w): only real writes consume D; input chunk 7 skips banks 20..23, a DP write to a reserved chunk
    // leaves them to the overflow record
    wire         r370_tres = (wra[2:0] == 3'd7) || (nR[0] && wra[2:0] == 3'd6);
    reg          r370_tpxr;   reg [31:0] r370_tovr;   reg [3:0] r370_ovc;   wire [31:0] r370_tacd;   // payload: pre-encoded overflow bits
    wire [31:0]  r370_td = r370_tovr | ({32{r370_tpxr}} & idat_c[191:160]);
`define R370I22D r370_td
`else
`define R370I22D (ovw_r ? od_r : idat_c[191:160])
`endif   // orec being written this cycle (banks 20..23) / its data
`ifdef CYC_A
`ifdef R371_SRD
    // SCE371 SRD (GPT sramrest d12): the three exclusive sources selected on the command edge, AND-OR of the live data
    reg r371_i12r, r371_i12p;
    always @(posedge i_clk) begin r371_i12r <= !prq && rlw; r371_i12p <= !prq && !rlw; end
    wire [31:0]  i12 = ({32{prw}} & hb) | ({32{r371_i12r}} & {cwr[4], cwr[3], cwr[2], cwr[1]}) | ({32{r371_i12p}} & idat_c[127:96]);
`ifdef SCE_DBG
    wire [31:0]  r371_i12o = prw ? hb : rlw_r ? {cwr[4], cwr[3], cwr[2], cwr[1]} : idat_c[127:96];
`endif
`else
    wire [31:0]  i12 = prw ? hb : rlw_r ? {cwr[4], cwr[3], cwr[2], cwr[1]} : idat_c[127:96];   // banks 12..15: paired / relocated tail write
`endif

    reg          cktr;  reg [31:0] ckqo;
`ifdef R371_SRD
    // SCE371 SRD (GPT sramrest d16): saved ckq pre-masked, live ckq / pixel enables registered with the command
    reg r371_ckl;  reg [31:0] r371_cks;
    always @(posedge i_clk) begin cktr <= ckt; ckqo <= ckq; r371_ckl <= ckg && !ckt; r371_cks <= {32{ckt}} & ckq; end
    wire [31:0]  r371_i16 = r371_cks | ({32{r371_ckl}} & ckq) | ({32{!ckgr}} & idat_c[159:128]);
    wire [191:0] idw = {`R370I22D, r371_i16, i12, idat_c[95:0]};
`ifdef SCE_DBG
    always @(posedge i_clk) if (^{cktr, ckgr} !== 1'bx && {r371_i16, i12} !== {cktr ? ckqo : ckgr ? ckq : idat_c[159:128], r371_i12o})
        $display("R371 MISMATCH srd i16 %h i12 %h @%0t", r371_i16, i12, $time);
`endif
`else
    wire [191:0] idw = {`R370I22D, cktr ? ckqo : ckgr ? ckq : idat_c[159:128], i12, idat_c[95:0]};
    always @(posedge i_clk) begin cktr <= ckt; ckqo <= ckq; end
`endif

`elsif LSK_CUTA
    reg          cktr;  reg [31:0] ckqo;     // cut (a): a lent tail write carries ckq as it was when ckrw was latched (ckqo = ckq one cycle late)
    wire [191:0] idw = {`R370I22D, cktr ? ckqo : ckgr ? ckq : idat_c[159:128], idat_c[127:0]};
    always @(posedge i_clk) begin cktr <= ckt; ckqo <= ckq; end
`else
    wire [191:0] idw = {`R370I22D, ckgr ? ckq : idat_c[159:128], idat_c[127:0]};
`endif
`ifdef M_IA
    reg          iwen_s; reg [9:0] ia_s;     // one copy for banks 0..19 (was 4)
    wire         iwen [0:4]; wire [9:0] ia [0:5];
    reg          iwen4_r; reg [9:0] ia4_r, ia5_r;
    assign iwen[0] = iwen_s; assign iwen[1] = iwen_s; assign iwen[2] = iwen_s; assign iwen[3] = iwen_s; assign iwen[4] = iwen4_r;
    assign ia[0] = ia_s; assign ia[1] = ia_s; assign ia[2] = ia_s; assign ia[3] = ia_s; assign ia[4] = ia4_r; assign ia[5] = ia5_r;
`else
    reg          iwen [0:4];             // shared pins replicated per group of 6 macros (post-APR wire load); [4] = banks 20..23
    reg  [9:0]   ia   [0:7];
`endif
    integer a0, a1, b0, ig;

    reg  [6:0]   finR;                      // st == S_IN: [0..5] idat lanes / 4, [6] icen / iwen / ia
`ifdef R370_I22W
    wire         r370_tpx = (finR[6] || so[S_TAIL]) ? (fv && fk != 3'd7) : (!img_rd && dp_wr && !r370_tres);
    always @(posedge i_clk) begin
        r370_tpxr <= r370_tpx;
        r370_tovr <= ({32{!r370_tpx && orv}} & orec) | ({32{!r370_tpx && !orv}} & r370_tacd);
    end
`endif
    always @* begin
        icen_c = {24{1'b1}};
        iwen_c = 1'b1;
        ia_c   = rd_addr;
        for (b0 = 0; b0 < 24; b0 = b0 + 1)
            idat_c[8*b0 +: 8] = cwr[b0 + 1];
        if (finR[6] || so[S_TAIL]) begin   // S_IN (row 127's last chunk fires in S_TAIL): the fired chunk goes to its banks from cwr
            iwen_c = 1'b0;
            ia_c   = {frw, fk};
            for (b0 = 0; b0 < 24; b0 = b0 + 1) icen_c[b0] = !(fv && (b0 < 20 || fk != 3'd7));   // chunk 7: banks 20..23 hold orec
        end else if (img_rd) begin
            icen_c = 24'd0;
        end else if (dp_wr) begin
            icen_c = 24'd0;
            iwen_c = 1'b0;
            ia_c   = wra;
        end
    end

    always @(posedge i_clk) begin
`ifdef M_ICEN
`ifdef CYC_A
        icenG <= (i_rst || ini_c) ? 6'h3f :   // TA A142: SRAM WEN is 1 (no write) from the first i_clk rise with i_rst high
                 {o_cen[0], (icen_c[16] || ckmask || rlw) && !(ckg || ckt), icen_c[12], icen_c[8] || rlw, icen_c[4] || rlw, icen_c[0] || rlw};
`else
        icenG <= ini_c ? 6'h3f : {o_cen[0], (icen_c[16] || ckmask) && !(ckg || ckt), icen_c[12], icen_c[8], icen_c[4], icen_c[0]};
`endif
`else
        icen <= {o_cen, icen_c[19:0]};
`endif
`ifdef M_IA
        iwen_s <= iwen_c; ia_s <= ia_c;
        iwen4_r <= o_wen; ia4_r <= o_a; ia5_r <= o_a2;
`else
        for (ig = 0; ig < 4; ig = ig + 1) begin iwen[ig] <= iwen_c; ia[ig] <= ia_c; end
`ifdef CYC_A
        if (prq) begin iwen[2] <= 1'b0; ia[2] <= {hrow, 3'd7}; end   // banks 12..15 write the held tail while 0..11 / 16..23 read
`endif
        iwen[4] <= o_wen; for (ig = 0; ig < 4; ig = ig + 1) ia[4 + ig] <= oa[ig];
        if (img_rd && `DMK(rd_k)) ia[0] <= {ia_c[9:3], 3'd0};   // (C6: dummy chunk 1)   // left-skip: banks 0..5 read pixel 0 (p0r) with chunk 3
`ifdef RSK
        if (rs && img_rd && rd_k==3'd3) begin
            ia[1] <= {ia_c[9:3],3'd7};
            ia[7] <= {ia_c[9:3],3'd6};
        end
`endif
`endif
        ia16_r <= (ckg || ckt) ? {ckrw, 3'd7} : ia_c;   iwen16_r <= (ckg || ckt) ? 1'b0 : iwen_c;   ckgr <= ckg || ckt;   // banks 16..19: checkpoint write
`ifdef RSK
        if (rs && img_rd && rd_k==3'd3) ia16_r <= {ia_c[9:3],3'd7};
`endif
`ifdef R_ODR
        ovw_r <= ovf_go;   od_r <= orv ? orec : oaccm;   // SCE360: read only under ovw_r
`else
        ovw_r <= ovf_go;   if (ovf_go) od_r <= orv ? orec : oaccm;
`endif
             // orec write (or the finishing row's, bypassed in its orl cycle): D of banks 20..23 in the cycle its registered pins act
`ifdef R370_I144
        iqr[191:145] <= img_capture[191:145];
`ifdef RSK
        for (rs_pair_i=0;rs_pair_i<16;rs_pair_i=rs_pair_i+1)
            if (rs_use_even) iqr[161+2*rs_pair_i] <= img_capture[160+2*rs_pair_i];
`endif
        iqr[143:0]   <= img_capture[143:0];
`else
`ifdef R370_GARB
        iqr  <= r370_iqg;
`else
        iqr  <= iq;
`endif
`endif
          k7p2d <= k7p2;   // raw capture (the mask sits after the flop, off the SRAM Q path)
    end

`ifdef R371_SRA
    // SCE371 SRA (GPT sramrest cmd): WG pins = the original A / WEN flops with the CEN_orig mask; the mask moves to the D side.
    // Pin groups (A source x CEN group): 0..3 | 4..5 | 6..7 | 8..11 | 12..15 | 16..19 | 20 | 21 | 22 | 23.
`ifndef CYC_A
    R371_SRA_needs_CYC_A u_err ();
`endif
`ifdef M_IA
    R371_SRA_needs_no_M_IA u_err ();
`endif
    wire [5:0]  r371_off = {o_cen[0], (icen_c[16] || ckmask || rlw) && !(ckg || ckt), icen_c[12], icen_c[8] || rlw, icen_c[4] || rlw, icen_c[0] || rlw};
    wire [9:0]  r371_a0  = (img_rd && `DMK(rd_k)) ? {ia_c[9:3], 3'd0} : ia_c;
    wire [9:0]  r371_a2  = prq ? {hrow, 3'd7} : ia_c;
    wire        r371_w2  = prq ? 1'b0 : iwen_c;
    wire [9:0]  r371_a16 = (ckg || ckt) ? {ckrw, 3'd7} : ia_c;
    wire        r371_w16 = (ckg || ckt) ? 1'b0 : iwen_c;
`ifdef R371_SRC
    wire        r371_ini = ini_c;
`else
    wire        r371_ini = 1'b0;
`endif
    reg  [9:0]  r371_pa [0:9];  reg [9:0] r371_pw;
    always @(posedge i_clk) begin
        r371_pa[0] <= r371_a0  & {10{!r371_off[0]}};  r371_pw[0] <= iwen_c   | r371_off[0] | r371_ini;
        r371_pa[1] <= r371_a0  & {10{!r371_off[1]}};  r371_pw[1] <= iwen_c   | r371_off[1] | r371_ini;
        r371_pa[2] <= ia_c     & {10{!r371_off[1]}};  r371_pw[2] <= iwen_c   | r371_off[1] | r371_ini;
        r371_pa[3] <= ia_c     & {10{!r371_off[2]}};  r371_pw[3] <= iwen_c   | r371_off[2] | r371_ini;
        r371_pa[4] <= r371_a2  & {10{!r371_off[3]}};  r371_pw[4] <= r371_w2  | r371_off[3] | r371_ini;
        r371_pa[5] <= r371_a16 & {10{!r371_off[4]}};  r371_pw[5] <= r371_w16 | r371_off[4] | r371_ini;
        for (ig = 0; ig < 4; ig = ig + 1) begin r371_pa[6 + ig] <= oa[ig] & {10{!r371_off[5]}};  r371_pw[6 + ig] <= o_wen | r371_off[5] | r371_ini; end
    end
`define R371GI(x) (((x) < 4) ? 0 : ((x) < 6) ? 1 : ((x) < 8) ? 2 : ((x) < 12) ? 3 : ((x) < 16) ? 4 : ((x) < 20) ? 5 : (x) - 14)
`endif
    genvar g;
    generate
        for (g = 0; g < 24; g = g + 1) begin : G_IMG
`ifdef R371_SRX
`ifndef R370_WG
            R371_SR_needs_R370_WG u_err ();
`endif
            sram_1024x8_t13 u_img (.Q(iq[8*g +: 8]), .CLK(i_clk),
`ifdef R371_SRC
                .CEN(1'b0),
`else
                .CEN(1'b0),
`endif
`ifdef R371_SRA
                .WEN(r371_pw[`R371GI(g)]), .A(r371_pa[`R371GI(g)]),
`else
                .WEN(((g >= 16 && g < 20) ? iwen16_r : iwen[(g >= 20) ? 4 : g / 6]) | icenG[g / 4]),
                .A(((g >= 16 && g < 20) ? ia16_r : ia[(g >= 20) ? g - 16 : g / 6]) & {10{!icenG[g / 4]}}),
`endif
                .D(idw[8*g +: 8]));
`else
            sram_1024x8_t13 u_img (.Q(iq[8*g +: 8]), `ifdef R370_WG .CLK(i_clk), .CEN(1'b0), `elsif R370_LECVIEW .CLK(i_clk), .CEN(icenG[g / 4]), `elsif R370_ICG .CLK(r370_ick[g]), .CEN(1'b0), `else .CLK(i_clk), .CEN(icen[g]), `endif `ifdef R370_WG .WEN(((g >= 16 && g < 20) ? iwen16_r : iwen[(g >= 20) ? 4 : g / 6]) | icenG[g / 4]), `else .WEN((g >= 16 && g < 20) ? iwen16_r : iwen[(g >= 20) ? 4 : g / 6]), `endif `ifdef R370_XR_B .A(((g >= 16 && g < 20) ? ia16_r : ia[(g >= 20) ? g - 16 : g / 6]) & {10{!icenG[g / 4]}}), `else .A((g >= 16 && g < 20) ? ia16_r : ia[(g >= 20) ? g - 16 : g / 6]), `endif .D(idw[8*g +: 8]));
`endif
        end
    endgenerate

    // ------------------------------------------------------------------ back-pointer SRAM
    // Quarter-checkerboard layout (r24-06). Row r = 4g + j + 1 (r = 1..126; row 127 is not stored, its step rides with the argmin
    // and is applied in S_DRN), quarter q = column / 6 = {k, i} (k = chunk, i = q % 4). The byte of (r, q) (three lane-pair codes
    // = 9 bits: 8 in the macro, bit 8 = overflow) sits in macro M = (r + q) % 4 at address {g, q}; its overflow bit in image bank
    // 20 + M at {g, j, 7}, bit k. One read at {g, q} on all four macros returns the four rows of group g, rotated by
    // rho = (q + 1) % 4 (row j in macro (j + rho) % 4). Rows 127 / 128 do not exist: macros / banks that would hold group 31
    // rows j >= 2 read group 30 instead (gfx), the data is masked by the entry anyway.
    // Write: all four macros take one quarter of the row each per s3 chunk: macro pg writes quarter wi = (pg - 1 - j) % 4.
    // Backtrace: one group (4 rows) per read, 4 stages (pins / SRAM Q / pqr + composite / decode). The composite stage resolves
    // the chain of the four rows for each of the 6 start lanes; decode picks the lane (bl) and steps. A pointer that leaves the
    // quarter (row 3..1: re-read the same group at the neighbour quarter with the entry below the exit row; row 0: read the next
    // group) flushes the reads in flight.
    wire [31:0] pq;
    reg  [5:0]  cS3L, cS3R, cS2L, cS2R, cS1L, cS1R;
`ifdef R370_I22R
    reg          r370_r1f4;   wire r370_sfx4, r370_sfx5, r370_r1f5;   // SCE371 I22R (GPT img22w read side)
`endif   // row 3 / 2 / 1 steps from start lane p
    reg  [5:0]  cXinL, cXinR, cX0L, cX0R;               // a pointer of rows 3..1 / of row 0 leaves the quarter to the left / right
    reg  [1:0]  cTe [0:5];              // entry of the re-read after an exit of rows 3..1
    reg  [5:0]  cB0 [0:5];              // GPT31-2: lane after row 0 from start lane p (landing map, formed at the composite edge)
    reg  [5:0]  cS0L, cS0R;             // row 0 steps left / right from start lane p
    reg         tz3, tg3is1;
    reg         tvx;                 // lat-5: extra stage between the per-row lane decode (rLj/rRj) and the chain
    reg  [4:0]  tgx;
    reg  [1:0]  tex;
    reg  [5:0]  qLj [0:3], qRj [0:3];
    reg  [4:0]  tg3m1, tg3m2;
    integer pg, pe;

    wire        bt     = so[S_BT];
    wire        dec    = bt && tv3;
    wire        inL    = |(bl & cXinL), inR = |(bl & cXinR);     // rows 3..1 leave the quarter
    wire        z0L    = |(bl & cX0L),  z0R = |(bl & cX0R);      // row 0 leaves it
    wire        xin    = inL | inR;
    wire        sIL    = dec & inL, sIR = dec & inR;
    wire        sZL    = dec & z0L & !tz3, sZR = dec & z0R & !tz3;
    wire        sI     = sIL | sIR, sZ = sZL | sZR;
    wire        flush  = sI | sZ;
    wire        bt_done = dec & tz3 & !xin;
`ifdef CYC_B
    // SCE342 (b): the last three S_DRN cycles (dn 6..8) issue groups 31..29 at the quarter bq held from dn 5 (the running
    // argmin's row-126 quarter then). At the DN edge a final bq equal to it keeps the three reads (BT starts at g28), else they are killed.
    reg         pfe;                                   // prefetch armed at the dn 5 edge
    wire        pfw    = so[S_DRN] && pfe;
    wire        issue  = (bt & (flush | iss)) | pfw;
    wire        btp    = bt | pfw;                     // pointer / bank 20..23 pins in backtrace mode
    // hit resolved one cycle late (timing: the DN compare is a flop): BT0 of a miss restarts at g31 entry 1 through ra/ent
    // overrides in the non-redirect branch and kills the three prefetched tags at its edge
    reg         pfh_r, pf1;                            // DN edge: final bq == prefetched quarter / first BT cycle after a prefetch
    wire        pmiss  = pf1 && !pfh_r;
    wire [4:0]  rae    = pmiss ? 5'd31 : ra;
    wire [1:0]  ente   = pmiss ? 2'd1  : ent;
`else
    wire        issue  = bt & (flush | iss);
`endif
`ifdef CYC_B
    wire [4:0]  grp_i  = sI ? tg3 : sZ ? tg3m1 : rae;
    wire [4:0]  ra_i   = sI ? tg3m1 : sZ ? tg3m2 : rae - 5'd1;
    wire        iss_i  = sI ? !tz3 : sZ ? !tg3is1 : rae != 5'd0;
`else
    wire [4:0]  grp_i  = sI ? tg3 : sZ ? tg3m1 : ra;
    wire [4:0]  ra_i   = sI ? tg3m1 : sZ ? tg3m2 : ra - 5'd1;
    wire        iss_i  = sI ? !tz3 : sZ ? !tg3is1 : ra != 5'd0;
`endif
    reg  [1:0]  ten;
`ifdef CYC_B
    wire [1:0]  te_i   = sI ? ten : sZ ? 2'd3 : ente;
`else
    wire [1:0]  te_i   = sI ? ten : sZ ? 2'd3 : ent;
`endif
    wire [4:0]  bqm1   = bq - 5'd1, bqp1 = bq + 5'd1;
    wire [4:0]  q_i    = (sIL | sZL) ? bqm1 : (sIR | sZR) ? bqp1 : bq;
    reg         pn1;                      // p + 1 == nseam (p is stable during S_BT): the pass after this backtrace is the output pass
    always @(posedge i_clk) pn1 <= ({2'd0, p + 6'd1} == nseam);
    reg         pa;                       // S_PREP's datapath work: the cycle after bt_done (DP t0, or S_PREP before the output pass)
    always @(posedge i_clk) if (pa && th0 != tinm(thv, bcol, pmk, pmg)) $display("TINR HAZARD @%0t", $time);
`ifdef R_TH0
`ifdef SCE_DBG
    always @(posedge i_clk) if (pa && th0 != tinr(tlr, tlmr, bcol, pmg)) $display("TH0 MISMATCH @%0t", $time);
`endif
`endif
`ifdef SCE_DBG
    always @(posedge i_clk) if (pa && knx0 != div24(thl[7:0])) $display("KNX0 HAZARD %0d vs %0d @%0t", knx0, div24(thl[7:0]), $time);
`endif
    wire       ld0 = (bt_done && !pn1) || rdg;     // DP t0 follows: load slot 0's vectors at t0 (P >> 1)
    // s0n: a non-write-back DP pass starts at slot 1 (row 0 never fires and writes nothing back; row 1 reads M as 0 and its U from
    // a stale prv, which loses every tie to U anyway). The missing slot-0 rotate is replayed at pa + 2 (xr).
    wire       skp = !pn1 && !pp_wrn;

    // Lossless recoding of stored lane pairs. R,L aliases R,R as in the original format.
    function [1:0] pdec;
        input [2:0] c; input ps;
        pdec = ps ? {~(c[0] | (c[2] & ~c[1])), (~c[1] & c[0])} : {(~c[1] & ~c[0]), ~((~c[1] & ~c[0]) | ~c[2])};
    endfunction
    function [2:0] penc;
        input [1:0] d0, d1;
        penc = {d0[0] | (d0[1] & ~d1[1] & ~d1[0]), (~d0[1] & ~d1[0]), (~d0[1] & ~d1[1])};
    endfunction
    function [1:0] trit;                    // trit ps (0..2) of a 5-bit base-3 group v = d0 + 3 d1 + 9 d2
        input [4:0] v; input [1:0] ps;
        case (ps)
            2'd0:    trit = v % 5'd3;
            2'd1:    trit = (v / 5'd3) % 5'd3;
            default: trit = v / 5'd9;
        endcase
    endfunction
    function [4:0] gfx; input [4:0] gg; input [1:0] jm; gfx = (gg == 5'd31 && jm[1]) ? 5'd30 : gg; endfunction

    // per macro / bank mi: group field, quarter field and held row of the backtrace read (candidates from flops, late selects last)
    reg  [4:0]  bgrp [0:3];
    reg  [4:0]  bqa  [0:3];
    reg  [1:0]  bjr  [0:3];
    reg  [1:0]  jn, jl, jr;
    integer     mi;
    always @* begin
        for (mi = 0; mi < 4; mi = mi + 1) begin
            jn = mi - 1 - bq[1:0]; jl = jn + 2'd1; jr = jn - 2'd1;
            if (sIL)      begin bgrp[mi] = gfx(tg3, jl); bqa[mi] = bqm1; bjr[mi] = jl; end
            else if (sIR) begin bgrp[mi] = gfx(tg3, jr); bqa[mi] = bqp1; bjr[mi] = jr; end
            else if (sZL) begin bgrp[mi] = tg3m1;        bqa[mi] = bqm1; bjr[mi] = jl; end
            else if (sZR) begin bgrp[mi] = tg3m1;        bqa[mi] = bqp1; bjr[mi] = jr; end
`ifdef CYC_B
            else          begin bgrp[mi] = gfx(rae, jn); bqa[mi] = bq;   bjr[mi] = jn; end
`else
            else          begin bgrp[mi] = gfx(ra, jn);  bqa[mi] = bq;   bjr[mi] = jn; end
`endif
        end
    end

    // stage 3: composite of the word in pqr (rows rotated back by ro, overflow bit by ks), registered for the decode cycle
    reg  [5:0]  rLj [0:3], rRj [0:3];
    reg  [7:0]  by;
    reg  [3:0]  ovb;
`ifdef RSK
    wire [15:0] rs_pairs;
    reg [3:0] rs_k4;
    genvar rs_b;
    generate for (rs_b=0;rs_b<16;rs_b=rs_b+1) begin : G_RPAIR
        assign rs_pairs[rs_b] = iqr[161+2*rs_b];
    end endgenerate
    always @(posedge i_clk) rs_k4 <= 4'b1 << qs1[4:3];
`endif
    reg         ovj;
    reg  [2:0]  cd;
    reg  [5:0]  P2, P1, P0;
    reg  [5:0]  nP0 [0:5], nB0 [0:5];
    reg  [5:0]  nS3L, nS3R, nS2L, nS2R, nS1L, nS1R, nS0L, nS0R, nXinL, nXinR, nX0L, nX0R;
    reg  [1:0]  nTe [0:5];
    reg         cx3, cx2;
`ifdef R371_S2R
    reg r371_s2a, r371_s2o, r371_s2v, r371_s3a, r371_s3o, r371_s3v;
    reg r371_s2aq, r371_s2oq, r371_s2vq, r371_s3aq, r371_s3oq, r371_s3vq;
`endif
    wire [3:0]  enj = {en3, en2, en1, 1'b1};
    integer     cb, cj, cx, cl, cp;
    always @* begin
`ifdef RSK
        for (cb=0;cb<4;cb=cb+1) ovb[cb] = |(rs_k4 & rs_pairs[4*cb+:4]);
`else
        for (cb = 0; cb < 4; cb = cb + 1) ovb[cb] = |(ks & pqo[8*cb +: 8]);
`endif
        for (cj = 0; cj < 4; cj = cj + 1) begin
            by = 8'd0; ovj = 1'b0;
            for (cx = 0; cx < 4; cx = cx + 1) begin
                by  = by  | ({8{ro[cx]}} & pqr[8*((cj + cx) % 4) +: 8]);
                ovj = ovj | (ro[cx] & ovb[(cj + cx) % 4]);
            end
`ifdef R371_S2R
            if (cj == 2) begin r371_s2a = en2 && !by[6]; r371_s2o = en2 && !by[6] && by[7]; r371_s2v = ovj; end
            if (cj == 3) begin r371_s3a = !en3 || (by[6] && by[7]); r371_s3o = !by[6] && !by[7]; r371_s3v = ovj; end
`endif
            for (cl = 0; cl < 6; cl = cl + 1) begin
                cd = (cl < 2) ? by[2:0] : (cl < 4) ? by[5:3] : {ovj, by[7:6]};
                rLj[cj][cl] = enj[cj] && pdec(cd, cl % 2) == 2'd1;
                rRj[cj][cl] = enj[cj] && pdec(cd, cl % 2) == 2'd2;
            end
        end
    end
    always @* begin
        for (cp = 0; cp < 6; cp = cp + 1) begin
`ifdef CYC_C   // SCE342 (c): 4-stage backtrace (xm-cyc-gpt bt4): the composite takes the lane decode directly, no tvx stage
            P2 = 6'd0; P2[cp] = !rLj[3][cp] && !rRj[3][cp];
            if (cp > 0) P2[cp - 1] = rLj[3][cp];
            if (cp < 5) P2[cp + 1] = rRj[3][cp];
            P1 = (P2 & ~rLj[2] & ~rRj[2]) | ((P2 & rLj[2]) >> 1) | ((P2 & rRj[2]) << 1);
            P0 = (P1 & ~rLj[1] & ~rRj[1]) | ((P1 & rLj[1]) >> 1) | ((P1 & rRj[1]) << 1);
            cx3 = (cp == 0 && rLj[3][0]) || (cp == 5 && rRj[3][5]);
            cx2 = (P2[0] && rLj[2][0]) || (P2[5] && rRj[2][5]);
            nXinL[cp] = (cp == 0 && rLj[3][0]) || (P2[0] && rLj[2][0]) || (P1[0] && rLj[1][0]);
            nXinR[cp] = (cp == 5 && rRj[3][5]) || (P2[5] && rRj[2][5]) || (P1[5] && rRj[1][5]);
            nX0L[cp]  = P0[0] && rLj[0][0];
            nX0R[cp]  = P0[5] && rRj[0][5];
            nS3L[cp]  = rLj[3][cp];            nS3R[cp] = rRj[3][cp];
            nS2L[cp]  = |(P2 & rLj[2]);        nS2R[cp] = |(P2 & rRj[2]);
            nS1L[cp]  = |(P1 & rLj[1]);        nS1R[cp] = |(P1 & rRj[1]);
            nTe[cp]   = cx3 ? 2'd2 : cx2 ? 2'd1 : 2'd0;
            nP0[cp]   = P0;
            nB0[cp]   = (P0 & ~rLj[0] & ~rRj[0]) | ((P0 & rLj[0]) >> 1) | ((P0 & rRj[0]) << 1);
            nS0L[cp]  = |(P0 & rLj[0]);        nS0R[cp] = |(P0 & rRj[0]);
`else
            P2 = 6'd0; P2[cp] = !qLj[3][cp] && !qRj[3][cp];
            if (cp > 0) P2[cp - 1] = qLj[3][cp];
            if (cp < 5) P2[cp + 1] = qRj[3][cp];
            P1 = (P2 & ~qLj[2] & ~qRj[2]) | ((P2 & qLj[2]) >> 1) | ((P2 & qRj[2]) << 1);
            P0 = (P1 & ~qLj[1] & ~qRj[1]) | ((P1 & qLj[1]) >> 1) | ((P1 & qRj[1]) << 1);
            cx3 = (cp == 0 && qLj[3][0]) || (cp == 5 && qRj[3][5]);
            cx2 = (P2[0] && qLj[2][0]) || (P2[5] && qRj[2][5]);
            nXinL[cp] = (cp == 0 && qLj[3][0]) || (P2[0] && qLj[2][0]) || (P1[0] && qLj[1][0]);
            nXinR[cp] = (cp == 5 && qRj[3][5]) || (P2[5] && qRj[2][5]) || (P1[5] && qRj[1][5]);
            nX0L[cp]  = P0[0] && qLj[0][0];
            nX0R[cp]  = P0[5] && qRj[0][5];
            nS3L[cp]  = qLj[3][cp];            nS3R[cp] = qRj[3][cp];
            nS2L[cp]  = |(P2 & qLj[2]);        nS2R[cp] = |(P2 & qRj[2]);
            nS1L[cp]  = |(P1 & qLj[1]);        nS1R[cp] = |(P1 & qRj[1]);
            nTe[cp]   = cx3 ? 2'd2 : cx2 ? 2'd1 : 2'd0;
            nP0[cp]   = P0;
            nB0[cp]   = (P0 & ~qLj[0] & ~qRj[0]) | ((P0 & qLj[0]) >> 1) | ((P0 & qRj[0]) << 1);
            nS0L[cp]  = |(P0 & qLj[0]);        nS0R[cp] = |(P0 & qRj[0]);
`endif
        end
    end
    always @(posedge i_clk) begin
        for (cp = 0; cp < 6; cp = cp + 1) begin cB0[cp] <= nB0[cp]; cTe[cp] <= nTe[cp]; end
`ifdef R370_I22R
        cS3L <= nS3L; cS3R <= nS3R; cS2L <= nS2L; cS2R <= nS2R; cS1L <= nS1L; cS1R <= {r370_sfx5, nS1R[4:0]};
`else
        cS3L <= nS3L; cS3R <= nS3R; cS2L <= nS2L; cS2R <= nS2R; cS1L <= nS1L; cS1R <= nS1R;
`endif
        cXinL <= nXinL; cXinR <= nXinR; cX0L <= nX0L; cX0R <= nX0R;
        cS0L <= nS0L; cS0R <= nS0R;
        for (pe = 0; pe < 4; pe = pe + 1) begin qLj[pe] <= rLj[pe]; qRj[pe] <= rRj[pe]; end
`ifdef CYC_C
        tz3 <= tg2 == 5'd0; tg3is1 <= tg2 == 5'd1; tg3m1 <= tg2 - 5'd1; tg3m2 <= tg2 - 5'd2;
`else
        tz3 <= tgx == 5'd0; tg3is1 <= tgx == 5'd1; tg3m1 <= tgx - 5'd1; tg3m2 <= tgx - 5'd2;
`endif
        for (pe = 0; pe < 4; pe = pe + 1) begin ro[pe] <= (qs1[1:0] == pe[1:0] - 2'd1); end
        for (pe = 0; pe < 8; pe = pe + 1) begin ks[pe] <= (qs1[4:2] == pe); end
        en3 <= te1 == 2'd3; en2 <= te1[1]; en1 <= te1 != 2'd0;
    end
    always @* begin ten = 2'd0; for (cp = 0; cp < 6; cp = cp + 1) ten = ten | ({2{bl[cp]}} & cTe[cp]); end

    // decode cycle
    reg  [5:0]  bl0;
    always @* begin bl0 = 6'd0; for (cp = 0; cp < 6; cp = cp + 1) bl0 = bl0 | ({6{bl[cp]}} & cB0[cp]); end
    wire        s0L   = |(bl & cS0L), s0R = |(bl & cS0R);
    wire        xL    = inL | z0L, xR = inR | z0R;
    wire [5:0]  bl_n  = bl0 | {xL, 4'd0, xR};
    wire [4:0]  bq_n  = xL ? bqm1 : xR ? bqp1 : bq;
`ifdef RSK
    reg [7:0] cq0;
    always @(posedge i_clk) cq0 <= {1'b0,bq,2'b00}+{2'b00,bq,1'b0}-{6'd0,rs_off};
`else
    wire [7:0]  cq0   = {1'b0, bq, 2'b00} + {2'b00, bq, 1'b0};
`endif
    // bcol_n per lane: bl0 is OR-linear in m (AND / shift), so bcol_n = OR over lanes bl[cp] & (the lane's bl0 sum) -- the
    // lane candidates come from registers only (cB0 / bq); bl then drives a 6-way select instead of m -> bl0 -> select
    reg  [7:0]  bcol_n, bcc;
    reg  [5:0]  b0c;
    integer     ck;
    always @* begin
        bcol_n = ({8{xL}} & (cq0 - 8'd1)) | ({8{xR}} & (cq0 + 8'd6));
        for (cp = 0; cp < 6; cp = cp + 1) begin
            b0c = cB0[cp];
            bcc = 8'd0;
            for (ck = 0; ck < 6; ck = ck + 1) bcc = bcc | ({8{b0c[ck]}} & (cq0 + ck));
            bcol_n = bcol_n | ({8{bl[cp]}} & bcc);
        end
    end
`ifdef R371_S2R
    always @(posedge i_clk) begin
        r371_s2aq <= r371_s2a; r371_s2oq <= r371_s2o; r371_s2vq <= r371_s2v;
        r371_s3aq <= r371_s3a; r371_s3oq <= r371_s3o; r371_s3vq <= r371_s3v;
    end
    wire        r371_r2f5 = (cS3L[5] & qRj[2][4]) | ((r371_s3aq | (r371_s3vq & r371_s3oq)) & (r371_s2oq | (~r371_s2vq & r371_s2aq)));
    wire [1:0]  stp3 = {|(bl & cS3R), |(bl & cS3L)}, stp2 = {|(bl & {r371_r2f5, cS2R[4:0]}), |(bl & cS2L)};
`ifdef SCE_DBG
    always @(posedge i_clk) if (cS2R[5] !== 1'bx && r371_r2f5 !== cS2R[5]) $display("R371 MISMATCH s2r %b/%b @%0t", r371_r2f5, cS2R[5], $time);
`endif
`else
    wire [1:0]  stp3 = {|(bl & cS3R), |(bl & cS3L)}, stp2 = {|(bl & cS2R), |(bl & cS2L)};
`endif
`ifdef R370_I22R
    wire [1:0]  stp1 = {|(bl & {r370_r1f5, cS1R[4:0]}), |(bl & cS1L)}, stp0 = {s0R, s0L};   // SCE371 I22R
`else
    wire [1:0]  stp1 = {|(bl & cS1R), |(bl & cS1L)}, stp0 = {s0R, s0L};
`endif

    // write side (self-timed, one write per s3 chunk): dir_n -> dirr (s3) -> pk (12 lane-pair codes of the chunk, 9 bits per quarter)
    reg  [35:0] pk;
`ifdef RSK
    reg pd_valid;
    always @(posedge i_clk)
        if (ini_c) pd_valid <= 1'b0;
        else if (adv) pd_valid <= s2v && s2row!=127;
    wire pd_fv;
    wire pd_data = pd_valid && (pd_fv || lk || rs || tail);
`endif
`ifdef RSK
    // Prepare physical directions in S2. On a short slot, each active
    // S2 chunk follows the preceding chunk without a bubble (adv=1).
    // The high six bits in dirr are the previous three logical lanes.
    always @(posedge i_clk) rs_fast_q <= rs4 && frw>2;
    wire [53:0] rs_pair = {rs_dn,(s2k==0 ? 6'd0 : dirr[47:42])};
    wire [47:0] rs_aligned = ({48{rs_shift[0]}} & rs_pair[53:6]) |
                             ({48{rs_shift[1]}} & rs_pair[51:4]) |
                             ({48{rs_shift[2]}} & rs_pair[49:2]) |
                             ({48{rs_shift[3]}} & rs_pair[47:0]);
`endif
`ifdef RSK
    always @* for (pe = 0; pe < 12; pe = pe + 1) pk[3*pe +: 3] = penc(rs_dir[4*pe +: 2], rs_dir[4*pe + 2 +: 2]);
`else
    always @* for (pe = 0; pe < 12; pe = pe + 1) pk[3*pe +: 3] = penc(dirr[4*pe +: 2], dirr[4*pe + 2 +: 2]);
`endif
`ifdef RSK
    wire        pwr    = push && !(rs && s3k==3) && (s3row != 7'd127);                // pointer write (row 127 is not stored), once per chunk (adv)
`else
    wire        pwr    = push && (s3row != 7'd127);                // pointer write (row 127 is not stored), once per chunk (adv)
`endif
`ifdef RSK
    wire        orl    = pwr && (rs ? s3k==2 : s3l);                    // the row's last write: its overflow bits are complete
`else
    wire        orl    = pwr && s3l;                    // the row's last write: its overflow bits are complete
`endif
    reg  [1:0]  wiq [0:3];                  // quarter of the row macro / bank pg takes: (pg - 1 - j) % 4
    integer     ob;
    always @* begin
        oaccm = oacc;
        for (ob = 0; ob < 4; ob = ob + 1) begin
            wiq[ob] = ob - 1 - s3rm[1:0];
            oaccm[8*ob + s3k] = pk[9*wiq[ob] + 8];
        end
    end

`ifdef R370_OVG
    reg  r370_gT, r370_gA, r370_gB, r370_gC, r370_gD, r370_gE;
    reg  r370_w7, r370_w6;   // SCE370 OVG: ovf_go bank-free sub-terms, registered from next state
    wire r370_gG = (r370_gT ? r370_gA : r370_gB) || (r370_gC && !wx && r370_gE) || (r370_gD && (r370_w7 || (nR[0] && r370_w6)));   // SCE393 A3: wra compares registered from next state
`endif
    always @* begin                         // image banks 20..23: backtrace overflow read / orec write / like the other banks
`ifdef R370_OVG
        ovf_go = (orv || orl) && !btp && r370_gG;
`elsif CYC_B
        ovf_go = (orv || orl) && !btp && (icen_c[23:20] == 4'hF || (!finR[6] && !wx && img_rd && rd_k == hk) ||
                               (!finR[6] && !img_rd && dp_wr && (wra[2:0] == 3'd7 || (nR[0] && wra[2:0] == 3'd6))));
`else
        ovf_go = (orv || orl) && !bt && (icen_c[23:20] == 4'hF || (!finR[6] && !wx && img_rd && rd_k == hk) ||
                               (!finR[6] && !img_rd && dp_wr && (wra[2:0] == 3'd7 || (nR[0] && wra[2:0] == 3'd6))));   // SCE331 fix C (grant): the chunk-6 write also frees banks 20..23 when the row has 7 chunks
`endif
        o_cen  = (dp_wr && !img_rd && !finR[6] && (wra[2:0] == 3'd7 || (nR[0] && wra[2:0] == 3'd6))) ? 4'hF : icen_c[23:20];
`ifdef R370_XK7
        if (img_rd && rd_k == hk && !wx && iwen_c) o_cen = 4'hF;   // SCE370 XK7: masked last-chunk lanes, no read
`endif
        o_wen  = iwen_c;
        for (ob = 0; ob < 4; ob = ob + 1) oa[ob] = ia_c;
`ifdef CYC_B
        if (btp) begin
`else
        if (bt) begin
`endif
            o_cen = {4{!issue}}; o_wen = 1'b1;
            for (ob = 0; ob < 4; ob = ob + 1) oa[ob] = {bgrp[ob], bjr[ob], 3'd7};
        end else if (ovf_go) begin
            o_cen = 4'h0; o_wen = 1'b0;
            for (ob = 0; ob < 4; ob = ob + 1) oa[ob] = {orv ? ovrow : s3rm, 3'd7};
        end
    end

    always @(posedge i_clk) begin
`ifdef R370_GARB
        pqr    <= r370_pqg;
`else
        pqr    <= pq;
`endif

`ifndef M_PQO
        pqo    <= iq[191:160];
`endif
        for (pg = 0; pg < 4; pg = pg + 1) begin
`ifdef CYC_B
`ifdef LSK_C6
`ifdef R370_XPA
            if (ini_c) pa_r[pg] <= 10'd0;   // SCE370 XPA: hold the last real address on no-op cycles (ini_c is declared later)
            else pa_r[pg] <= btp ? (issue ? {bgrp[pg], bqa[pg]} : 10'd0) : pwr ? {s3rm[6:2], s3k, wiq[pg]} : {c6a[6:2], 3'd7, c6a[1:0]};   // SCE393 A1: ungated pa_r (no hold on no-op cycles)
`else
            pa_r[pg]   <= btp ? {bgrp[pg], bqa[pg]} : pwr ? {s3rm[6:2], s3k, wiq[pg]} : {c6a[6:2], 3'd7, c6a[1:0]};
`endif
            pcen_r[pg] <= (i_rst || ini_c) ? 1'b1 : btp ? !issue : !(pwr || c6w || c6rd);
            pwen_r[pg] <= btp ? 1'b1   : !(pwr || c6w);
`else
            pa_r[pg]   <= btp ? {bgrp[pg], bqa[pg]} : {s3rm[6:2], s3k, wiq[pg]};
            pcen_r[pg] <= ini_c ? 1'b1 : btp ? !issue : !pwr;
            pwen_r[pg] <= btp ? 1'b1   : !pwr;
`endif
`else
            pa_r[pg]   <= bt ? {bgrp[pg], bqa[pg]} : {s3rm[6:2], s3k, wiq[pg]};
            pcen_r[pg] <= ini_c ? 1'b1 : bt ? !issue : !pwr;
            pwen_r[pg] <= bt ? 1'b1   : !pwr;
`endif
`ifdef LSK_C6
`ifdef RSK
            // Same write-data select as v20. The RS dummy has CEN high.
            pd[8*pg +: 8] <= pd_data ? pk[9*wiq[pg] +: 8] : ckq[8*pg +: 8];
`else
            pd[8*pg +: 8] <= pwr ? pk[9*wiq[pg] +: 8] : ckq[8*pg +: 8];
`endif
`else
            pd[8*pg +: 8] <= pk[9*wiq[pg] +: 8];
`endif
        end
    end
    // Bit 3 in each byte has both restore sources. Move just these
    // four bits to data enables, keeping the other groups independent.
    genvar og_b;
    generate for (og_b=0; og_b<4; og_b=og_b+1) begin : G_OG_ACC
        reg [2:0] lo;
        reg [3:0] hi;
        wire d = dmM ? ckR[4*og_b+3] : og_restore ? ckR[5*og_b] :
                 og_pwr ? oaccm[8*og_b+3] : oacc[8*og_b+3];
        logic q_oacc;
        always_ff @(posedge i_clk) q_oacc <= d;
        assign oacc[8*og_b+3] = q_oacc;
        always @(posedge i_clk) begin
            if (og_lo) lo <= dmM ? ckR[4*og_b+:3] : oaccm[8*og_b+:3];
            if (og_hi) hi <= og_restore ? ckR[5*og_b+1+:4] : oaccm[8*og_b+4+:4];
        end
        assign oacc[8*og_b+:3] = lo;
        assign oacc[8*og_b+4+:4] = hi;
    end endgenerate
`ifdef R371_SRA
`ifndef CYC_B
    R371_SRA_needs_CYC_B u_errp ();
`endif
`ifndef LSK_C6
    R371_SRA_needs_LSK_C6 u_errp ();
`endif
    reg  [9:0]  r371_ppa [0:3];  reg [3:0] r371_ppw;  integer r371_pg;
    always @(posedge i_clk)
        for (r371_pg = 0; r371_pg < 4; r371_pg = r371_pg + 1) begin
            r371_ppa[r371_pg] <= (btp ? {bgrp[r371_pg], bqa[r371_pg]} : pwr ? {s3rm[6:2], s3k, wiq[r371_pg]} : {c6a[6:2], 3'd7, c6a[1:0]})
                                 & {10{!(btp ? !issue : !(pwr || c6w || c6rd))}};
            r371_ppw[r371_pg] <= (btp ? 1'b1 : !(pwr || c6w)) | (btp ? !issue : !(pwr || c6w || c6rd)) | r371_ini;
        end
`endif
    generate
        for (g = 0; g < 4; g = g + 1) begin : G_PTR
`ifdef R371_SRX
            sram_1024x8_t13 u_ptr (.Q(pq[8*g +: 8]), .CLK(i_clk),
`ifdef R371_SRC
                .CEN(1'b0),
`else
                .CEN(1'b0),
`endif
`ifdef R371_SRA
                .WEN(r371_ppw[g]), .A(r371_ppa[g]),
`else
                .WEN(pwen_r[g] | pcen_r[g]), `ifdef R370_XPA .A(pa_r[g]) `else .A(pa_r[g] & {10{!pcen_r[g]}}) `endif,
`endif
                .D(pd[8*g +: 8]));
`else
            sram_1024x8_t13 u_ptr (.Q(pq[8*g +: 8]), `ifdef R370_WG .CLK(i_clk), .CEN(1'b0), `elsif R370_LECVIEW .CLK(i_clk), .CEN(pcen_r[g]), `elsif R370_ICG .CLK(r370_pck[g]), .CEN(1'b0), `else .CLK(i_clk), .CEN(pcen_r[g]), `endif `ifdef R370_WG .WEN(pwen_r[g] | pcen_r[g]), `ifdef R370_XPA .A(pa_r[g]) `else .A(pa_r[g] & {10{!pcen_r[g]}}) `endif, `else .WEN(pwen_r[g]), .A(pa_r[g]), `endif .D(pd[8*g +: 8]));
`endif
        end
    endgenerate

    // ------------------------------------------------------------------ DP stage 0: neighbour mux (registered raw into Lr/Ur/Rr; see stream chunk)
    reg  [7:0] cw [0:25];                   // row[24k-1 .. 24k+24] of the firing chunk k = fk
    reg  [7:0] pw [0:23];                   // prv chunk k (row above); S_OUT: the output word
    reg  [7:0] Un [0:23];                   // stage 0: U neighbours, registered raw (the abs diffs + sums are stage 1)
    reg  [7:0] Lr [0:23], Ur [0:23], Rr [0:23];    // Lr / Rr are views of cwr (L = cwr[e], R = cwr[e + 2])
    reg         rpzf;                       // SCE339 (Fable c): fk == lastk, registered; lm_eq is static from bt_done + 1 on
    wire [23:0] rpz = {24{rpzf}} & lm_eq;   // fk == lastk && lane == lastl (R neighbour wraps to pixel 0)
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
`ifdef R370_LTP
    wire [23:0] r370_lLU, r370_lRU, r370_lRL;           // SCE370 LTP: == (sL_r < sU_r), (sR_r < sU_r), (sR_r < sL_r)
`endif
`ifdef SCE353_PH3B
    reg  [9:0]  phxL [0:23], phxR [0:23];   // pH: s1 L / R sums as {carry into bit 9, low 9}; uppers = the neighbour lane's sU_r
    reg  [5:0]  phuL0, phuR23;              // lane 0 L (msave) / lane 23 R (mwr[24]) keep their own uppers (carry already in)
    reg  [5:0]  phW [0:23];  reg [23:0] phc;  reg [8:0] phl [0:23];   // s2: the unreconstructed winner {W, c, low 9}
    reg  [5:0]  phWn [0:23];  reg [23:0] phcn;  reg [8:0] phln [0:23];
    // pH3: upper-bit relations classified in s1 from the values sU_r takes: {d < 0, d == 0, |d| == 1} of d = a - b
    function [2:0] phkc; input [5:0] a, b; reg [6:0] d; begin d = {1'b0, a} - {1'b0, b}; phkc = {d[6] && d != 7'd0, d == 7'd0, d == 7'd1 || d == 7'h7f}; end endfunction
    reg  [2:0]  phkA [0:23], phkS [0:23], phk0, phk23;   // phkA[g]: W[g] - W[g-1]; phkS[g]: WL - WR of lane g; lane 0 U - L; lane 23 U - R   // s2: shared upper bits sU[14:9] (lane g-1/g/g+1), {carry, low9 + |R-L|}
`else
    reg  [14:0] winbase [0:23];   // s2: shared upper bits sU[14:9] (lane g-1/g/g+1), {carry, low9 + |R-L|}
`endif
    reg  [7:0]  cuA [0:23], cuB [0:23];                  // |R-L| (qcu + qcs) at s1 / s2
    reg         p0xd;                                    // p0x at s2
    reg  [47:0] dirq;                                    // dirr delayed (argmin w4 runs one stage after dirr)
`ifdef RSK
    assign rs_dir = dirq;
`endif
    reg  [14:0] bs2 [0:23];                              // s2: min(sU, sL, sR) = the new M
    wire [23:0] ltlr, ltrr;                              // s2: L / R won (masked)
    wire [14:0] sel [0:23];
`ifdef RSK
    localparam [23:0] LATE_LANE = 24'h000000;
`else
    localparam [23:0] LATE_LANE = 24'h2f7f74;
`endif
    wire [14:0] late_value[0:23];
    genvar gsl;
    generate for (gsl = 0; gsl < 24; gsl = gsl + 1) begin : G_SEL
`ifdef SCE353_PH3B
        wire [9:0]  phlo = {1'b0, phl[gsl]} + {2'd0, cuB[gsl]};
        assign sel[gsl] = {phW[gsl] + {5'd0, phc[gsl] | phlo[9]}, phlo[8:0]};
`else
        assign sel[gsl] = winbase[gsl] + {7'd0, cuB[gsl]};
`endif
    end endgenerate
    wire [14:0] cs0 = sel[0];   // lane 0 sum, shared by bs2[0] and c0v
    reg  [14:0] mwn [0:24];
    // Entries 1..7 of the M line live in a latch file FL (7 slots; ML is entry 0). In every s3 cycle (push at its end) ML's current
    // value (entry 0, entry 1 after the push) is spilled into the slot holding entry 7, during the high phase (ICG-gated transparent
    // latch, D = ML, same discipline as before): the push numbered n spills chunk n - 1 into slot n mod 7. The slot written in a cycle
    // holds entry 7 (or 0) there, never read: a read in an s3 cycle has tap = nC - 1 - (qav + s1v + s2v + s3v) <= 6 (fl/fl7_model.py,
    // every fire pattern of 16 cycles x nC 1..8). tpP is the one-hot read tap per group of 4 lanes of mwn, by slot:
    // slot = P - e mod 7 for entry e at the q0 cycle (P = pushes done; lane 24, g = 6: entry e - 1); all 0 for row 1 (row 0 has M = 0)
    wire [MW-1:0] FL  [0:167];
    wire [MW-1:0] MLn [0:23];                // SCE347: next ML (shared D net of ML and the FL FFs)
    reg  [6:0]  pc;                          // one-hot (P + s3v) mod 7 = the slot the next push spills into (ring)
    reg  [6:0]  fe;                          // s2v && pc == slot: spill enable (the ICG opens the slot in the high phase of the s3 cycle)
    wire [6:0]  pc_n = s2v ? {pc[5:0], pc[6]} : pc;
    reg  [48:0] tpP;
    reg         n9, n8, n7;                      // SCE347 fl3: q0 flags, fixed M tap (not lk, row != 1, nC = 8 / 7)
    reg  [2:0]  ifl;                         // q0v + qav + s1v + s2v, registered (the sum of last cycle's fd + q0v + qav + s1v)
    wire [2:0]  tap_n = nC[2:0] - 3'd1 - ifl;   // in-flight count one cycle ahead (fire)
    reg  [2:0]  tap_e;                       // tap_n one cycle early (3-bit wrap)
`ifdef RSK
    reg [2:0] rs_span;
    always @(posedge i_clk) rs_span <= lkA ? lastk - 3'd4 : lkC ? lastk - 3'd2 : nC[2:0] - 3'd1;
`endif
    reg  [7:2]  tpo;                         // one-hot tap_n, registered from the same sum (nC is loaded in S_PREP, >= 2 cycles before a fire)
    reg         aL0;                         // s1k != 0
    reg         s1lf, s2lf;                  // SCE339 (Fable c): s1k == lastk / s2k == lastk (flags), lanes from lm_eq / lm_gt
`ifdef RSK
    wire [23:0] aRm = {24{s1lf}} & lm_eq, pad1 = {24{s1lf}} & lm_gt, padm = ({24{s2lf}} & lm_gt) |
        ((rs && s2k==2) ? {1'b1,rs_off[1],&rs_off,21'd0} : 24'd0);
`else
    wire [23:0] aRm = {24{s1lf}} & lm_eq, pad1 = {24{s1lf}} & lm_gt, padm = {24{s2lf}} & lm_gt;
`endif
    reg         p0x;                         // s1: chunk 0 of row 127 (column 0 leaves the argmin stream, see argmin)
    reg  [7:0]  czm;
    wire [7:0]  czd;                         // SCE347 fl3e: czm through DLY1X1 (DC-SDF hold into the gated s1 flops)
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
        // SCE347 fl3: entry nC - 5 (S3 for nC = 8, S2 for nC = 7); lane 24 = chunk k + 1, one entry nearer (n8 / n7: q0 flags, 0 in row 1)
        for (f1 = 0; f1 < 24; f1 = f1 + 1) mwn[f1] = ({MW{n8}} & FL[48 + f1]) | ({MW{n7}} & FL[24 + f1]);
        mwn[24] = ({MW{n8}} & FL[24]) | ({MW{n7}} & FL[0]);
`ifdef LSK_TQ   // tpP is all 0 while skt (and tpP[48:42] while skt1): OR terms instead of a mux in front of mwr
        for (f1 = 0; f1 < 24; f1 = f1 + 1) mwn[f1] = mwn[f1] | ({MW{skt}} & ML[f1]);
        mwn[24] = mwn[24] | ({MW{skt}} & bs2[0]);
`ifdef LSK_WRP
        mwn[24] = mwn[24] | ({MW{skt1}} & ML[0]);
        for (f1 = 0; f1 < 24; f1 = f1 + 1) mwn[f1] = mwn[f1] | ({MW{skt1}} & FL[f1]);   // SCE347 c6: lk tap 1 = S1
        mwn[24] = mwn[24] | ({MW{n9}} & FL[48]);
`ifdef RSK
        if (rs_fast_q) begin
            for (f1=0;f1<24;f1=f1+1) mwn[f1]=bs2[f1];
            mwn[24]=cs0;
        end
        if (rs && q0k==2) begin
            if (rs_off==1) mwn[23]={5'd0,mprev[9:0]};
            if (rs_off==2) mwn[22]={5'd0,mprev[9:0]};
            if (rs_off==3) mwn[21]={5'd0,mprev[9:0]};
        end
`endif
`endif
`elsif LSK_WRP
        if (skt) begin for (f1 = 0; f1 < 24; f1 = f1 + 1) mwn[f1] = ML[f1]; mwn[24] = bs2[0]; end   // left-skip: tap 0 (entry 0 = ML)
        if (skt1) mwn[24] = ML[0];                                                                   // left-skip: tap 1, lane 24 = entry 0
`else
        if (skt) begin for (f1 = 0; f1 < 24; f1 = f1 + 1) mwn[f1] = ML[f1]; mwn[24] = bs2[0]; end   // left-skip: 5-cycle slot
`endif
    end

    // ------------------------------------------------------------------ DP stage 2b: min / direction (s2, M push), dirr (s3)
    reg  [23:0] ltl_n, ltr_n;
`ifdef RSK
    wire [23:0] rs_lu, rs_ru, rs_rl;
    genvar rs_g;
    generate for(rs_g=0;rs_g<24;rs_g=rs_g+1) begin : G_RS_U
        // SCE v6: the low bits of the three compares are decided at s1 (same inputs and enable as sU_r / sL_r / sR_r); s2 compares the rest
        if (1) begin : early
            localparam integer KU = (rs_g < 2) ? 3 : 5, KR = (rs_g < 2) ? 3 : 4;
            wire [14:0] mc = mwr[0] + {7'd0, czd};       // lanes 0 / 1: column 0's M with the missing cz
            wire [14:0] lm = (rs_g == 0) ? msave : (rs_g == 1) ? mc : mwr[(rs_g + 23) % 24];
            wire [14:0] um = (rs_g == 0) ? mc : mwr[rs_g];
            wire [KU-1:0] u  = um[KU-1:0];
            wire [KU-1:0] l  = lm[KU-1:0] + qdl[rs_g][KU-1:0] + qls[rs_g];
            wire [KU-1:0] r  = mwr[rs_g+1][KU-1:0] + qdr[rs_g][KU-1:0] + qrs[rs_g];
            wire [KR-1:0] l2 = lm[KR-1:0] + qdl[rs_g][KR-1:0] + qls[rs_g];
            wire [KR-1:0] r2 = mwr[rs_g+1][KR-1:0] + qdr[rs_g][KR-1:0] + qrs[rs_g];
            reg lu, ru, rl;
            always @(posedge i_clk) if (adv) begin lu <= l < u; ru <= r < u; rl <= r2 < l2; end
            assign rs_lu[rs_g] = {sL_r[rs_g][14:KU],1'b0} < {sU_r[rs_g][14:KU],lu};
            assign rs_ru[rs_g] = {sR_r[rs_g][14:KU],1'b0} < {sU_r[rs_g][14:KU],ru};
            assign rs_rl[rs_g] = {sR_r[rs_g][14:KR],1'b0} < {sL_r[rs_g][14:KR],rl};
`ifdef V6_CHK
            always @(negedge i_clk) if (^{sU_r[rs_g], sL_r[rs_g], sR_r[rs_g]} !== 1'bx &&
                {rs_lu[rs_g], rs_ru[rs_g], rs_rl[rs_g]} !== {sL_r[rs_g] < sU_r[rs_g], sR_r[rs_g] < sU_r[rs_g], sR_r[rs_g] < sL_r[rs_g]})
                $display("SM V6 compare mismatch lane %0d @%0t", rs_g, $time);
`endif
        end
    end endgenerate
`endif
    reg  [1:0]  dir_n  [0:23];
    integer g2;

`ifdef SCE353_PH3B
    reg ltl, ltr, aL, aR, lru, lrl;
    reg [5:0] hWL, hWR, hWU; reg hcL, hcR; reg [8:0] hlL, hlR, hlU; reg ul_lt, ul_eq, ur_lt, ur_eq, rl_lt, rl_eq; reg [2:0] kLU, kUR, kRL;
    always @* begin                         // min(U, L, R), ties U, L, R; pH: split compares of {W + c, low 9}
        for (g2 = 0; g2 < 24; g2 = g2 + 1) begin
            aL  = (g2 != 0) || aL0;
            aR  = !aRm[g2];
            hWU = sU_r[g2][14:9]; hlU = sU_r[g2][8:0];
            hWL = (g2 == 0)  ? phuL0  : sU_r[(g2 + 23) % 24][14:9];  hcL = (g2 == 0)  ? 1'b0 : phxL[g2][9];  hlL = phxL[g2][8:0];
            hWR = (g2 == 23) ? phuR23 : sU_r[(g2 + 1) % 24][14:9];   hcR = (g2 == 23) ? 1'b0 : phxR[g2][9];  hlR = phxR[g2][8:0];
            kLU = (g2 <= 1)  ? phkc(hWU, hWL) : phkA[g2];            // class of WU - WL (lanes 0, 1: in s2, their uppers come from adders in s1)
            kUR = (g2 == 23) ? phkc(hWU, hWR) : (g2 == 0) ? phkc(hWR, hWU) : phkA[(g2 + 1) % 24];   // lanes 0..22: class of WR - WU; lane 23: WU - WR
            kRL = (g2 <= 1 || g2 == 23) ? phkc(hWL, hWR) : phkS[g2];   // class of WL - WR
            ul_lt = !kLU[2] && !kLU[1] && !(hcL && kLU[0]);                ul_eq = hcL ? (!kLU[2] && kLU[0]) : kLU[1];
            ur_lt = (g2 == 23) ? (!kUR[2] && !kUR[1] && !(hcR && kUR[0])) : (kUR[2] && !(hcR && kUR[0]));
            ur_eq = (g2 == 23) ? (hcR ? (!kUR[2] && kUR[0]) : kUR[1])     : (hcR ? (kUR[2] && kUR[0]) : kUR[1]);
            rl_lt = (hcR == hcL) ? (!kRL[2] && !kRL[1]) : hcR ? (!kRL[2] && !kRL[1] && !kRL[0]) : (!kRL[2] || kRL[1]);
            rl_eq = (hcR == hcL) ? kRL[1] : hcR ? (!kRL[2] && kRL[0]) : (kRL[2] && kRL[0]);
            ltl = aL && (ul_lt || (ul_eq && hlL < hlU));
            lru = aR && (ur_lt || (ur_eq && hlR < hlU));
            lrl = aR && (!aL || rl_lt || (rl_eq && hlR < hlL));   // !aL: L is no candidate, so R only has to beat U
            ltr = lru && lrl;                 // = ltl ? lrl : lru (R below both), one AND after the compares
            phWn[g2] = ltr ? hWR : ltl ? hWL : hWU;  phcn[g2] = ltr ? hcR : ltl ? hcL : 1'b0;  phln[g2] = ltr ? hlR : ltl ? hlL : hlU;
`else
    reg ltl, ltr, aL, aR, lru, lrl;
    always @* begin                         // min(U, L, R), ties U, L, R, from 2-operand compares of the registered sums
        for (g2 = 0; g2 < 24; g2 = g2 + 1) begin
            aL  = (g2 != 0) || aL0;
            aR  = !aRm[g2];
`ifdef R370_LTP
            ltl = aL && r370_lLU[g2];
            lru = aR && r370_lRU[g2];
            lrl = aR && (!aL || r370_lRL[g2]);
`else
`ifdef RSK
            ltl = aL && rs_lu[g2];
            lru = aR && rs_ru[g2];
            lrl = aR && (!aL || rs_rl[g2]);
`else
            ltl = aL && (sL_r[g2] < sU_r[g2]);
            lru = aR && (sR_r[g2] < sU_r[g2]);
            lrl = aR && (!aL || (sR_r[g2] < sL_r[g2]));   // !aL: L is no candidate, so R only has to beat U
`endif
`endif
            ltr = lru && lrl;                 // = ltl ? lrl : lru (R below both), one AND after the compares
`endif
            ltl_n[g2]  = ltl;
            ltr_n[g2]  = ltr;
            dir_n[g2]  = ltrr[g2] ? 2'd2 : ltlr[g2] ? 2'd1 : 2'd0;
            if (padm[g2]) dir_n[g2] = 2'd0;       // padding lanes (X from the unwritten SRAM cells) (kept: written as defined 0)
        end
    end

    // argmin over the bottom row (leftmost minimum), streamed: each row-127 chunk is reduced as it leaves s2 (the last one in the
    // second cycle of S_DRN). Compare 12 pairs, then pick 6 group winners and reduce to 3 finalists.
    // The leftmost winner updates the running minimum bm in chunk order. The value is compared and updated
    // in the same cycle; strict less keeps the lower chunk on ties. Column 0 is out of the stream (its bs2 is short by cz): c0l =
    // (c0v + cz <= the minimum) is registered beside bm (from ycv on an update) and column 0 wins ties (leftmost).
    reg  [14:0] c0v;   reg c0l;
    reg  [5:0]  f4 [0:5];                    // 01 02 03 12 13 23: later lane strictly less
`ifdef R370_BSC
    // SCE371 BSC (GPT arcsB final): unsigned x < y from 4/3/8-bit fields, high field first
    function r370_bslt; input [14:0] x, y;
        r370_bslt = (x[14:11] < y[14:11]) | ((x[14:11] == y[14:11]) & (x[10:8] < y[10:8])) | ((x[14:11] == y[14:11]) & (x[10:8] == y[10:8]) & (x[7:0] < y[7:0]));
    endfunction
`endif
    reg [5:0] pair_01, pair_23;
    reg old_push, late_v;
    reg [2:0] late_k;
`ifdef RSK
    wire retire_last = late_v && (late_k == lastk_e);
`else
    wire retire_last = late_v && (late_k == lastk);
`endif
    // Read FL[0] only after the matching ML word has shifted.
    wire pop_arg = push || retire_last;
    wire a14_push, a14_pop, a14_win;
    reg [23:0] late_dir;
    reg  [3:0]  bvp;         reg [2:0] bkp [0:3];   // bottom-row chunk tag: bvp[i] / bkp[i] = chunk at f4 + i
    reg  [14:0] w4 [0:5];    reg [1:0] w4i [0:5];
    reg  [14:0] w6 [0:5];    reg [2:0] w6i [0:5];
    wire [14:0] f6;
    assign f6 = {12'd0, w6[2]<w6[1], w6[2]<w6[0], w6[1]<w6[0]};
    reg  [14:0] yv;          reg [4:0] yi;
    reg  [14:0] ycv;         reg [4:0] yci;  reg [2:0] yck;  reg [7:0] ycc;
    reg         gm;
    wire [14:0] bm;          reg [4:0] im;      reg [2:0] km;       reg [7:0] cmn;
    reg  [1:0]  w4d [0:5], w6d [0:5], yd, ycd, dm, c0d;   // row-127 step of the candidate (rides with w4 .. bm)
    reg  [1:0]  w4dn [0:5], ydn;
    // chunk winner replaces the running minimum: upd == gm && (ycv < bm), with the compares registered beside ycv (yv vs every value bm can take
    // next: the init 7FFF, the S_BT sbm load, ycv on an update, bm held), so the bm loop is a mux of flops (GPT35 #6 + S_BT load)
    reg         ynz, ylt_y, ylt_b, ylt_s, bmi_q, bms_q, bmu_q;
`ifdef R370_YV
    reg         ylt_y_o;   // SCE370: reference (SCE_DBG)
`endif
`ifdef R370_SBM
    wire        upd  = gm && (bmi_q ? ynz : bmu_q ? ylt_y : ylt_b);   // bms_q loads the cached argmin payload at pa
`else
    wire        upd  = gm && (bmi_q ? (bms_q ? ylt_s : ynz) : bmu_q ? ylt_y : ylt_b);
`endif
`ifdef R370_BTP
    // SCE370 BTP: r370_bln / bqn / bcn == the row-127 load values of the current (im, km, cmn, dm), updated with them
    function [5:0] r370_blf(input [4:0] i, input [1:0] d); reg [5:0] l; begin
        l = 6'd1 << (i % 5'd6); r370_blf = (d == 2'd1) ? {l[0], l[5:1]} : (d == 2'd2) ? {l[4:0], l[5]} : l; end endfunction
    function [4:0] r370_bqf(input [4:0] i, input [2:0] k, input [1:0] d); reg [5:0] l; reg [4:0] q; begin
        l = 6'd1 << (i % 5'd6); q = {k, (i >= 5'd18) ? 2'd3 : (i >= 5'd12) ? 2'd2 : (i >= 5'd6) ? 2'd1 : 2'd0};
        r370_bqf = (d == 2'd1 && l[0]) ? q - 5'd1 : (d == 2'd2 && l[5]) ? q + 5'd1 : q; end endfunction
    function [7:0] r370_bcf(input [7:0] c, input [1:0] d); begin
        r370_bcf = (d == 2'd1) ? c - 8'd1 : (d == 2'd2) ? c + 8'd1 : c; end endfunction
    reg  [5:0]  r370_bln;   reg [4:0] r370_bqn;   reg [7:0] r370_bcn;
`ifdef RSK
    wire [5:0]  r370_bld = c0l ? r370_blf({3'd0,rs_off}, c0d) : r370_bln;
`else
    wire [5:0]  r370_bld = c0l ? r370_blf(5'd0, c0d) : r370_bln;
`endif
    wire [4:0]  r370_bqd = c0l ? r370_bqf(5'd0, 3'd0, c0d) : r370_bqn;
    wire [7:0]  r370_bcd = c0l ? r370_bcf(8'd0, c0d) : r370_bcn;
`endif
    wire [1:0]  d127 = c0l ? c0d : dm;
    wire [4:0]  q127 = c0l ? 5'd0 : {km, (im >= 5'd18) ? 2'd3 : (im >= 5'd12) ? 2'd2 : (im >= 5'd6) ? 2'd1 : 2'd0};
    wire [5:0]  l127 = c0l ? 6'd1 : 6'd1 << (im % 5'd6);
    wire [7:0]  c127 = c0l ? 8'd0 : cmn;
`ifdef CYC_B
`ifdef R370_BTP
    wire [4:0]  bqF  = r370_bqd;   // SCE370 BTP
`else
    wire [4:0]  bqF  = (d127 == 2'd1 && l127[0]) ? q127 - 5'd1 : (d127 == 2'd2 && l127[5]) ? q127 + 5'd1 : q127;
`endif
    wire        pfh  = pfe && (bqF == bq);                                   // DN: the prefetched quarter is the final one
    wire        pfk  = so[S_DRN] && (dn == DN) && pfe && `RDO;               // DN: a redo kills the prefetched reads (never in an armed pass)
`ifdef CYC_B_ALL
    wire        pfa  = !orv && !lk;
`else
`ifdef CYC_PF
`ifdef CYC_PF0
    wire        pfa  = !orv;                           // non-input, non-skip passes (Astra policy)
`else
    wire        pfa  = !orv && (p != 6'd0);            // CYC_PF: + skip passes, input pass excluded
`endif
`else
    wire        pfa  = !orv && !lk && (p != 6'd0);                           // non-input, non-skip passes (Astra policy)
`endif
`endif
`endif
    reg  [3:0]  wsel [0:5];
    reg  [5:0]  ysel;
    reg  [2:0]  yselh;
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
            w4n[q0] = 15'd0; w4in[q0] = 5'd0; w4dn[q0] = f4[q0][1] ? late_dir[4*q0+2+:2] : late_dir[4*q0+:2];
            for (q1 = 0; q1 < 4; q1 = q1 + 1)
                if (wsel[q0][q1]) begin
                    w4n[q0] = w4n[q0] | FL[4*q0 + q1]; w4in[q0] = w4in[q0] | (4*q0 + q1);
                end
        end
        ysel = 6'b0;
        ysel[0] = !(f6[0] || f6[1]);
        ysel[1] = f6[0] && !f6[2];
        ysel[2] = f6[1] && f6[2];
        yvn = 15'd0; yin = 5'd0; ydn = 2'd0;
        // SCE v6: the high bits of the minimum are the minimum of the high bits, so they wait for a 10-bit compare only
        yselh = {w6[2][14:5] < w6[0][14:5] && w6[2][14:5] < w6[1][14:5], w6[1][14:5] < w6[0][14:5] && !(w6[2][14:5] < w6[1][14:5]),
                 !(w6[1][14:5] < w6[0][14:5] || w6[2][14:5] < w6[0][14:5])};
        for (q0 = 0; q0 < 3; q0 = q0 + 1) begin
            if (yselh[q0]) yvn[14:5] = yvn[14:5] | w6[q0][14:5];
            if (ysel[q0]) begin yvn[4:0] = yvn[4:0] | w6[q0][4:0]; yin = yin | {q0[1:0],w6i[q0]}; ydn = ydn | w6d[q0]; end
        end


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
`ifdef R370_DLB
    wire [8:0]  r370_qb32 = {1'b0, qbase} + 9'd32;   // SCE370: dlbig threshold
`ifdef R370_FB_DLB
    // SCE371 FB_DLB (GPT fb200 release): in units of 8 pixels the bound is 4 + 3 k; its end bits are k[2] and k[0]
    wire [4:0]  r370_fbld = 5'd4 + {rd_k, 1'b0} + rd_k;
    reg  [2:0]  r370_fblm;
    always @(posedge i_clk) r370_fblm <= r370_fbld[3:1];
    wire [4:0]  r370_fbl = {rdk_p1[2], r370_fblm, rdk_p1[0]};
    function r370_fbbig; input [7:0] t; input [4:0] l;
        r370_fbbig = (t[7:5] > l[4:2]) || ((t[7:5] == l[4:2]) && (t[4:3] >= l[1:0]));
    endfunction
`endif
`endif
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
    reg thfx;
`ifdef RSK
    reg [NL:0] rs_sq2;
    integer rs_c;
    always @(posedge i_clk) for (rs_c=0;rs_c<=NL;rs_c=rs_c+1)
        rs_sq2[rs_c] <= rdv_p2 && cn_n[2]==rs_c;
`endif
    reg pa1;                                  // pa registered
    always @(posedge i_clk) begin
`ifdef RSK
        // The first shortened slot leaves row 2's sorted thresholds one
        // cycle late. Use their fresh copy for chunk 0, as at pa+1.
        pa1 <= pa || (rs && thfx);
`else
        pa1 <= pa;
`endif
        for (ci = 0; ci < NL; ci = ci + 1) begin
            thq[ci] <= th[ci];
            dd = {1'b0, (pa1 ? th[ci] : thq[ci])} - {1'b0, qbase};   // pa + 1: th already holds thl (thq would)
`ifdef R370_DLB
`ifdef R370_FB_DLB
            dlneg[ci] <= dd[8]; dlbig[ci] <= pa1 ? r370_fbbig(th[ci], r370_fbl) : r370_fbbig(thq[ci], r370_fbl);   // SCE371 FB_DLB
`else
            dlneg[ci] <= dd[8]; dlbig[ci] <= pa1 ? ({1'b0, th[ci]} >= r370_qb32) : ({1'b0, thq[ci]} >= r370_qb32);
`endif
`else
            dlneg[ci] <= dd[8]; dlbig[ci] <= !dd[8] && (|dd[7:5]);
`endif
            dlfar[ci] <= dd[7:3] != 5'h1f; dlo[ci] <= dd[4:0];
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
`ifdef RSK
            if (c0==2) begin
                cq[c0] = {8{inqR[0]}} & in_d[15:8];
                for (ci=0;ci<=NL;ci=ci+1)
                    cq[c0] = cq[c0] | ({8{rs_sq2[ci]}} & iqm[8*(2+ci)+:8]);
            end
`endif
        end
        for (cm = 0; cm < NL; cm = cm + 1) begin
            fixq[cm] = 8'd0;
            fixv[cm] = (rdk_d != 3'd0) && (24 - NL + cm + fcn_r[cm] >= 24);
            for (ci = 0; ci <= NL; ci = ci + 1)
                if (fcn_r[cm] == ci && 24 - NL + cm + ci >= 24) fixq[cm] = iqm[8*(24 - NL + cm + ci - 24) +: 8];
        end
    end

    reg  [7:0]  inix;                       // reset copies for the flag groups below
    reg  [5:0]  ldA;                       // load cq into sq, per 4 lanes: SRAM read landing (rdv_d) or input word il == g (S_IN)
    // fire: out chunk fk of row frw is complete in cw this cycle (fv). Read fire: stored chunk fk + 1 is in iqr (fxe), or the last
    // chunk one cycle after its own read when the stored row has no chunk after it (nR == nC); S_IN: the first word of chunk fk + 1
    // is in in_d, or (isw) the cycle after the row's last word. fd: the fire is computed (row >= 1, not S_OUT).
    always @* begin
        for (e1 = 0; e1 < 24; e1 = e1 + 1) cw[e1 + 1] = sq[e1];
        for (e1 = 24 - NL; e1 < 24; e1 = e1 + 1) if (fxe && fixv[e1 - (24 - NL)]) cw[e1 + 1] = fixq[e1 - (24 - NL)];
        cw[0]  = c0f ? sq[1] : lpv;                       // column 0: L = R, |R-L| = 0 (cz adds the real one later)
        cw[25] = (fxe || inqR[0]) ? cq[0] : 8'd0;          // lane 0 of the next chunk (0 when there is none: keeps X out)
        for (e1 = 0; e1 < 24; e1 = e1 + 1) pw[e1] = 8'd0;
        for (e0 = 3; e0 < 8; e0 = e0 + 1)
            for (e1 = 0; e1 < 24; e1 = e1 + 1) pw[e1] = pw[e1] | ({8{utR[5*(e1 / 4) + e0 - 3]}} & pl[24*(e0 - 1) + e1]);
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
    assign hb = {oC[3], oC[2], oC[1], oC[0]};
    assign ckq = {oR[3], oR[2], oR[1], oR[0]};
    wire [1:0] oh;
`ifdef R393_OH
    wire [3:0] ohqa, ohqb;   // SCE393: one-hot oh, ungated hand flops (copy a: ow, copy b: mixw)
`endif
    reg  [5:0]  oidx;                       // aligned prv word read this cycle (tsR)
    reg  [5:0]  oidx_n;
    integer x0, x1, x2;

    always @* begin
        for (x0 = 0; x0 < 4; x0 = x0 + 1) begin
            oP[x0] = 8'd0;
            for (x1 = 0; x1 < 6; x1 = x1 + 1) oP[x0] = oP[x0] | ({8{ws[x1]}} & cwr[1 + 4*x1 + x0]);
        end
        for (x0 = 0; x0 < 4; x0 = x0 + 1) begin
`ifdef R393_OH
            mb = 8'd0;
            for (x1 = 0; x1 < 4; x1 = x1 + 1) mb = mb | ({8{ohqa[x1]}} & ((x0 + x1 < 4) ? oC[(x0 + x1) % 4] : oR[(x0 + x1) % 4]));
`else
            mb = (x0 + oh < 4) ? oC[(x0 + oh) % 4] : oR[(x0 + oh) % 4];
`endif
            ow[31 - 8*x0 -: 8] = mb;
`ifdef R393_OH
            mb = 8'd0;
            for (x1 = 0; x1 < 4; x1 = x1 + 1) mb = mb | ({8{ohqb[x1]}} & ((x0 + x1 < 4) ? oC[(x0 + x1) % 4] : oR[(x0 + x1) % 4]));
`endif
            for (x1 = 0; x1 < 4; x1 = x1 + 1)
                if (x0 >= rem[1:0] && x0 - rem[1:0] == x1) mb = cwr[1 + x1];
            mixw[31 - 8*x0 -: 8] = mb;
        end
        oidx_n = oidx;
        if (st == S_OUT) begin
            if (!cur_vld) begin if (rowin) oidx_n = 6'd2; end
            else if (rg4) oidx_n = oidx + 6'd1;
            else if (rowin) oidx_n = (rem[1:0] == 2'd0) ? 6'd3 : 6'd2;
        end
    end

    // p / dn: sync reset from ini_p, kept in front of D by sync_set_reset (a plain sync reset gets merged into
    // the incrementer as x^x, which 3-valued gate sim leaves X and spreads into st). No async reset: Innovus
    // writes RN checks as RECREM, which the tsmc13_neg.v $setuphold(CK, RN) model ignores.
    reg ini_p;
    // synopsys sync_set_reset "ini_p"
    always @(posedge i_clk) ini_p <= ini_d;
    always @(posedge i_clk) begin
        if (ini_p) begin p <= 6'd0; dn <= 4'd0; end
        else begin
`ifdef CYC_DRN
            if (st == S_ARG) dn <= {3'd0, (nR > nC)};
`else
            if (st == S_ARG) dn <= 4'd0;
`endif
            else if (st == S_DRN) dn <= dn + 4'd1;
            if (bt_done) p <= p + 6'd1;
        end
    end

    // Reset scheme (TA A113/A118/A125-1/A138-2/A147): i_rst goes directly, without any register, to the FSM state (st, so), the input
    // counters (ic, il, ir), the input handshake (in_v, ldA, inqR), o_in_ready and o_out_valid. Every other register is initialised by the
    // FSM: while it sits in its initial state (S_IN, no word received yet) the init flags below are 1. They decode the FSM state, not i_rst,
    // and drop when the first word is taken. The testbench gives the first word at least two cycles after reset, so no cycle is added.
`ifdef R371_SRC
    reg ini_s, ini_k;   // ini_c declared with the SRAM pins (SCE371 SRC)
`else
    reg ini_c, ini_s, ini_k;
`endif
    // synopsys sync_set_reset "ini_c, ini_s, ini_k"
    // (DC keeps these resets in front of D: otherwise a rebuilt hold mux, e.g. rem[2] ? a : b with a == b, keeps the power-up X in gate sim)
    reg [7:0] seam_q;           // i_seam_num registered at the port
    integer jc;
    always @(posedge i_clk) begin ini_c <= ini_d; ini_s <= ini_d; ini_k <= ini_d; end
    wire   ov_n;
    wire   ov_b = !((st == S_OUT) && cur_vld && (rg4 || rowin));   // the S_OUT emit cases of the control block (r12tmv2)
    NOR2X4  u_ov_u365_rdd (.Y(ov_n), .A(ov_b), .B(i_rst));   // TA A162: o_out_valid is 0 after the first i_clk rise with i_rst high
    DFFHQX8 u_ov (.Q(ov), .D(ov_n), .CK(i_clk));
    // bm next-value select, one cycle ahead of upd (mirrors the bm writes of the control block: ini_c / S_DRN redo / S_BT load override upd)
    always @(posedge i_clk) begin
`ifdef R370_YV
        ynz <= yv != 15'h7FFF;  ylt_y_o <= yv < ycv;
`else
        ynz <= yv != 15'h7FFF;  ylt_y <= yv < ycv;
`endif
         ylt_b <= yv < bm;  ylt_s <= yv < sbm;
        bmi_q <= ini_c || (st == S_DRN && dn == DN && `RDO) || (st == S_BT && bt_done);
        bms_q <= !ini_c && st == S_BT && bt_done && lk_n;
        bmu_q <= upd;
    end
    // SCE347 fl3: orec is a 2-entry queue (head orec / ovrow / orv, tail orec2 / ovrow2 / orv2); a free bank cycle with nothing
    // pending still writes the finishing row directly (od_r / oa bypass on !orv, as before)
    reg         orv2;   reg [31:0] orec2;   reg [6:0] ovrow2;
    wire        q_pop  = ovf_go && orv;
    wire        q_push = og_line && (orv || !ovf_go);
    wire a13_shift = orv2;  // A valid tail always has a valid head.
    wire a13_head = !ini_s && ((q_pop && orv2) || (q_push && (!orv || q_pop)));
    always @(posedge i_clk) begin
        if (a13_head) begin
            orec <= a13_shift ? orec2 : oaccm;
        end
        if (og_line) begin orec2 <= oaccm; ovrow2 <= s3rm; end
        orv <= !ini_s && (q_push || (orv && (!q_pop || orv2)));
        orv2 <= !ini_s && (q_pop ? orv2 && q_push : orv2 || (orv && q_push));
    end

    // Empty queue slots are unobservable. A full queue always pops
    // on a new overflow beat. Assert that invariant in A14_CHECK.
    wire [6:0] og_row_d = a13_shift ? ovrow2 : s3rm;
    always @(posedge i_clk) if (a13_head) ovrow <= og_row_d;
`ifdef A14_CHECK
    always @(posedge i_clk) if (!ini_s && ((orv2 && !orv) || (pfw && dn<7)))
        $fatal(1,"a14 queue / pfw invariant");
`endif

    // Move the reset condition into the registered enable.
    always @(posedge i_clk) if (a14_win) begin
        if (upd) begin
            im <= yci; km <= yck; cmn <= ycc; dm <= ycd;
            r370_bln <= r370_blf(yci, ycd); r370_bqn <= r370_bqf(yci, yck, ycd); r370_bcn <= r370_bcf(ycc, ycd);
        end else begin
            im <= sbi; km <= sbk; cmn <= sbc; dm <= sbd;
            r370_bln <= r370_blf(sbi, sbd); r370_bqn <= r370_bqf(sbi, sbk, sbd); r370_bcn <= r370_bcf(sbc, sbd);
        end
    end

    // ------------------------------------------------------------------ control
    always @(posedge i_clk) begin
        if (ini_c) begin
            `S3ST <= S_IN; nseam <= 8'd0;
            pend <= 0; `R370PINS <= 0; iss <= 1'b0;
            tv0 <= 1'b0; tv1 <= 1'b0; tv2 <= 1'b0; tvx <= 1'b0; tv3 <= 1'b0;
`ifdef CYC_B
            pfe <= 1'b0; pf1 <= 1'b0;
`endif
            si <= 8'd0; t <= 5'd0; isw <= 1'b0;
            wdp <= 8'd188; lastj <= 8'd187;
            nR <= 4'd8; lastl <= 5'd19;
`ifdef R370_REM
            `S3OR <= 8'd0; rbusy <= 1'b0; `R370RT <= 4'd0; rem_hi <= 6'd0;
`else
            `S3OR <= 8'd0; rbusy <= 1'b0; `R370RT <= 4'd0; rem <= 8'd0;
`endif
            rdv_p1 <= 1'b0; rdv_p2 <= 1'b0; rdv_d <= 1'b0; frl_q <= 1'b0; ofd <= 5'd0; opg <= 3'd0; frm_r <= 1'b0; frm_oh <= 7'd0; ifl <= 3'd0; tpo <= 6'd0;
`ifdef LSK_WRP
            tz0 <= 1'b0; tz1 <= 1'b0;
`endif
            q0v <= 1'b0; qav <= 1'b0; s1v <= 1'b0; s2v <= 1'b0; s3v <= 1'b0;
        end else begin
            rdv_p1 <= img_rd; rdv_p2 <= rdv_p1; rdv_d <= rdv_p2;
            ofd   <= {ofd[3:0], so[S_OUT] && rdv_p2 && (rdk_p2 == lastk) && (nR == nC)};
`ifdef RSK
            frl_q <= so[S_OUT] ? ofd[4] : (rdv_p2 && (rdk_p2 == lastk_e) && ((rs4 && rdk_p1!=4) || (!rs && nR == nC)));
`else
            frl_q <= so[S_OUT] ? ofd[4] : (rdv_p2 && (rdk_p2 == lastk) && (nR == nC));
`endif
            if (o_r3s || o_r3 || opg == 3'd5) opg <= 3'd0; else opg <= opg + 3'd1;
            frm_r <= rdv_p1 && (rdk_p1 != 3'd0) && !`DMK(rdk_p1);
            for (kq = 0; kq < 7; kq = kq + 1) frm_oh[kq] <= rdv_p1 && (rdk_p1 == kq + 1) && !`DMK(rdk_p1);
            if (adv) q0v <= fd;
            ifl   <= {2'd0, fd} + {2'd0, q0v} + {2'd0, qav} + {2'd0, s1v};
`ifdef LSK_WRP
            // lk: chunks 4..lastk are the real fires of a row; the dummy chunk-3 fire reads lane 24 = M(i-1, 96) = previous row's chunk 4, one entry deeper
            `ifdef LSK_C6
`ifdef CYC_C6D
            tap_e = (lkA ? lastk - 3'd3 : lkC ? (deep ? 3'd4 : 3'd5) : nC[2:0]) - 3'd1 - ({2'd0, fd} + {2'd0, q0v} + {2'd0, qav} + {2'd0, s1v}) + {2'd0, dmy_n};
`else
`ifdef RSK
            tap_e = rs_span - ({2'd0,fd}+{2'd0,q0v}+{2'd0,qav}+{2'd0,s1v});
`else
            tap_e = (lkA ? lastk - 3'd3 : lkC ? lastk - 3'd1 : nC[2:0]) - 3'd1 - ({2'd0, fd} + {2'd0, q0v} + {2'd0, qav} + {2'd0, s1v}) + {2'd0, dmy_n};
`endif
`endif
`else
            tap_e = (lk ? lastk - 3'd3 : nC[2:0]) - 3'd1 - ({2'd0, fd} + {2'd0, q0v} + {2'd0, qav} + {2'd0, s1v}) + {2'd0, dmy_n};
`endif
`ifdef RSK
            tz0 <= lk && (dmy_n ? tap_e==7 : tap_e==0);
            tz1 <= lk && (dmy_n ? tap_e==0 : tap_e==1);
`else
            tz0 <= lk && tap_e == 3'd0;   tz1 <= lk && tap_e == 3'd1;
`endif
`else
            tap_e = nC[2:0] - 3'd1 - ({2'd0, fd} + {2'd0, q0v} + {2'd0, qav} + {2'd0, s1v});
`endif
`ifdef RSK
            for (kq=2;kq<8;kq=kq+1) tpo[kq] <= dmy_n ? tap_e==kq-1 : tap_e==kq;
`else
            for (kq = 2; kq < 8; kq = kq + 1) tpo[kq] <= tap_e == kq;
`endif
            if (adv) begin qav <= q0v; s1v <= qav; s2v <= s1v; s3v <= s2v; end
`ifdef CYC_B
            tv0   <= issue && !pfk;
            tv1   <= tv0 && !flush && !pfk && !pmiss;
            tv2   <= tv1 && !flush && !pfk && !pmiss;
            tvx   <= tv2 && !flush && !pfk && !pmiss;
`ifdef CYC_C
            tv3   <= tv2 && !flush && !pfk && !pmiss;
`else
            tv3   <= tvx && !flush && !pfk && !pmiss;
`endif
            if (so[S_DRN] && dn == 4'd6) pfe <= pfa; else if (!so[S_DRN]) pfe <= 1'b0;
            pf1 <= so[S_DRN] && dn == DN && pfe && !`RDO;   pfh_r <= (bqF == bq);
            if (so[S_DRN] && dn == 4'd6 && pfa) iss <= 1'b1;
`else
            tv0   <= issue;
            tv1   <= tv0 && !flush;
            tv2   <= tv1 && !flush;
            tvx   <= tv2 && !flush;
`ifdef CYC_C
            tv3   <= tv2 && !flush;
`else
            tv3   <= tvx && !flush;
`endif
`endif
            if (issue) iss <= iss_i;
            // Load the cached argmin payload at pa. bms_q captured the exact
            // BT commit, and no row-127 candidate arrives at either edge.
`ifdef A14_BT_CHECK
            if ((bt_done && lk_n || bms_q) && gm !== 1'b0) $fatal(1, "BT argmin load collision");
            if (bms_q && pa !== 1'b1) $fatal(1, "BT argmin load outside pa");
`endif
            isw   <= (st == S_IN) && in_v && ic == 3'd7 && il == 3'd4;
            case (st)
                S_IN: begin
                    nseam <= seam_q;
                    if (in_v && ic==7 && il==4 && ir==127) `S3ST <= S_TAIL;
                end
                S_TAIL: if (!isw) `S3ST <= S_ARG;     // row 127's last chunk fired at isw and is at q0 now
                S_PREP: begin           // only before the output pass
`ifdef R370_REM
                    `S3OR <= 8'd0; rbusy <= 1'b0; `R370RT <= 4'd0; rem_hi <= 6'd0;
`else
                    `S3OR <= 8'd0; rbusy <= 1'b0; `R370RT <= 4'd0; rem <= 8'd0;
`endif
                    `S3ST <= S_OUT;
                end
                S_DP: begin
                    t <= slot_end ? 5'd0 : t + 5'd1;
                    if (slot_end) begin
                        si  <= si + 8'd1;
                        if (last_slot) `S3ST <= S_ARG;
                    end
                end
                S_ARG: begin
                    `R370PINS <= wrp ? {PW{1'b0}} : pend;
                    `S3ST <= S_DRN;
                end
                S_DRN: begin
                    if (dn == DN) begin
                        if (`RDO) begin `S3ST <= S_DP; si <= 8'd1; t <= 5'd0; end   // left-skip redo
`ifdef CYC_B
                        else begin `S3ST <= S_BT; iss <= 1'b1; end   // armed: ra 28 / ent 3, a miss is redirected in BT0 (pmiss)
`else
                        else begin `S3ST <= S_BT; iss <= 1'b1; ra <= 5'd31; ent <= 2'd1; end
`endif
                    end
                    if (`RDO) `R370PINS <= pend - 1'b1;
`ifdef LSK_WRP
                    if (`RDO && wrp) begin   // wrp skip redo: compaction is done, so 0 pending seams on width wdp
                        `R370PINS <= {PW{1'b0}};
                        if (dn == DN) begin pend <= {PW{1'b0}}; end
                    end
`endif
                end
                S_BT: begin
`ifdef SCE_DBG
                    if (dec) $display("SEAM p=%0d g=%0d e=%0d bq=%0d bcol=%0d xin=%0d z0=%0d", p, tg3, te3, bq, bcol, xin, z0L | z0R);
`endif
                    if (bt_done) begin
                        pend <= (wrp ? {PW{1'b0}} : pend) + 1'b1;
                        wdp   <= pp_wn;
                        lastj <= pp_wl;
                        nR    <= pp_nR;
                        lastl <= pp_ll[4:0];
                        si <= {7'd0, skp}; t <= 5'd0;

                        `S3ST <= pn1 ? S_PREP : S_DP;         // the first DP cycle does S_PREP's work (pa)
                    end
                end
                S_OUT: begin
                    if (o_iss) begin
                        if (rt == nRm1) begin `R370RT <= 4'd0; `S3OR <= orow + 8'd1; end else `R370RT <= rt + 4'd1;
                    end
                    if (!cur_vld) begin
`ifdef R370_REM
                        if (rowin) begin rem_hi <= wdp[7:2]; end
`else
                        if (rowin) begin rem <= wdp; end
`endif
                    end else if (rg4) begin
`ifdef R370_REM
                        rem_hi <= rem[7:2] - 6'd1;
`else
                        rem <= rem - 8'd4;
`endif
                    end else if (rowin) begin
`ifdef R370_REM
                        rem_hi <= (wdp - 8'd4 + {6'd0, rem[1:0]}) >> 2;
`else
                        rem <= wdp - 8'd4 + {6'd0, rem[1:0]};
`endif
                    end else if (rem == 8'd0 && orow == 8'd128) `S3ST <= S_END;
                end
                default: ;
            endcase
        end
    end

    // ------------------------------------------------------------------ registers with no reset value
    // (kept out of the reset block so i_rst does not gate every one of them)
    always @(posedge i_clk) begin
`ifdef RSK
        rdk_p1 <= rd_k;   rdk_p2 <= rdk_p1;   rdk_d <= rdk_p2;   k7p2 <= (rdk_p1 == hk) && !wx;   hk <= rs ? (rs4 ? 3'd3 : 3'd4) : nR[2:0] - 3'd1;
`else
        rdk_p1 <= rd_k;   rdk_p2 <= rdk_p1;   rdk_d <= rdk_p2;   k7p2 <= (rdk_p1 == hk) && !wx;   hk <= nR[2:0] - 3'd1;
`endif
        if (adv) begin q0k <= fk; q0row <= frw; qak <= q0k; qarow <= q0row; end
        // read at q0 of the chunk firing now: slot s holds entry e iff pc[(s + e) % 7] (pc = P at the q0 cycle); tpo = one-hot tap_n (2..7)
        for (mq = 0; mq < 49; mq = mq + 1) begin
            tpS = 1'b0;
            for (mt = 2; mt < 8; mt = mt + 1) tpS = tpS | (tpo[mt] && pc[(mq % 7 + mt - (mq / 7 == 6 ? 1 : 0)) % 7]);
`ifdef LSK_WRP
            tpP[mq] <= (frw != 7'd1) && (tpS || (tz1 && mq / 7 < 6 && pc[(mq % 7 + 1) % 7]));   // tap 1: FL entry 1 (lanes 0..23)
        end
`ifdef RSK
        skt <= rs ? (frw!=1) : lk && (frw != 7'd1) && tz0;   skt1 <= lk && (frw != 7'd1) && tz1;
`else
        skt <= lk && (frw != 7'd1) && tz0;   skt1 <= lk && (frw != 7'd1) && tz1;
`endif
`else
            tpP[mq] <= (frw != 7'd1) && tpS && !lk;
        end
        if (adv) skt <= lk && (frw != 7'd1);
`endif
        if (adv) begin
            s1k <= qak; s1row <= qarow; s2k <= s1k; s2row <= s1row; s3row <= s2row; s3k <= s2k; s3l <= (s2k == lastk); s3rm <= s2row - 7'd1;
            n9 <= lk && (frw != 7'd1) && tpo[4];   // SCE347 c6: dummy fire, lane 24 = entry 3 (S3)
`ifdef RSK
            n8 <= !rs && (frw != 7'd1) && (lk ? tpo[3] : nC == 4'd8);   n7 <= !rs && (frw != 7'd1) && (lk ? tpo[2] : nC == 4'd7);   // SCE347 c6: lk taps 2 / 3
`else
            n8 <= (frw != 7'd1) && (lk ? tpo[3] : nC == 4'd8);   n7 <= (frw != 7'd1) && (lk ? tpo[2] : nC == 4'd7);   // SCE347 c6: lk taps 2 / 3
`endif
        end
        tg0 <= grp_i; te0 <= te_i; qs0 <= q_i; qs1 <= qs0;
        tg1 <= tg0;  te1 <= te0;
        tg2 <= tg1;  te2 <= te1;
        tgx <= tg2;  tex <= te2;
`ifdef CYC_C
        tg3 <= tg2;  te3 <= te2;
`else
        tg3 <= tgx;  te3 <= tex;
`endif
`ifdef CYC_B
        if (st == S_DRN && !`RDO) begin      // row 127's argmin, stepped to row 126 by its direction (d127)
`else
        if (st == S_DRN && !`RDO) begin      // row 127's argmin, stepped to row 126 by its direction (d127)
            bq   <= (d127 == 2'd1 && l127[0]) ? q127 - 5'd1 : (d127 == 2'd2 && l127[5]) ? q127 + 5'd1 : q127;
`endif
`ifdef R370_XR_C
`ifdef SCE_DBG
            r370_bl_o <= (d127 == 2'd1) ? {l127[0], l127[5:1]} : (d127 == 2'd2) ? {l127[4:0], l127[5]} : l127;
`endif
`else
            bl   <= (d127 == 2'd1) ? {l127[0], l127[5:1]} : (d127 == 2'd2) ? {l127[4:0], l127[5]} : l127;
`endif
`ifdef R370_BTP
            bcol <= r370_bcd;   // SCE370 BTP
`else
            bcol <= (d127 == 2'd1) ? c127 - 8'd1 : (d127 == 2'd2) ? c127 + 8'd1 : c127;
`endif
        end
        if (st == S_BT && dec) begin `ifdef R370_XR_C `ifdef SCE_DBG r370_bl_o <= bl_n; `endif `else bl <= bl_n; `endif bcol <= bcol_n; end
        in_d  <= i_in_data;
`ifdef H365_OD
`ifdef SCE_DBG
        if (st == S_OUT && cur_vld) begin
            if (rg4) od <= ow;
            else if (rowin) od <= mixw;
        end
`endif
`else
        if (st == S_OUT && cur_vld) begin
            if (rg4) od <= ow;
            else if (rowin) od <= mixw;
        end
`endif
        oidx <= ini_s ? 6'd0 : oidx_n;
    end
    wire [1:0] a14_oh = ini_s ? 2'd0 : (st == S_OUT && rowin) ?
        (!cur_vld ? 2'd0 : !rg4 ? 2'd0 - rem[1:0] : oh) : oh;
    logic q_oh0;
    always_ff @(posedge i_clk) q_oh0 <= a14_oh[0];
    assign oh[0] = q_oh0;
    logic q_oh1;
    always_ff @(posedge i_clk) q_oh1 <= a14_oh[1];
    assign oh[1] = q_oh1;

    // ------------------------------------------------------------------ next-state shadow
    // The control block above stays as the reference. This block recomputes its next st / t / si / rowin / cur_vld / rem / rbusy / rt
    // (SCE_DBG checks the two agree) so the wide-fanout selects (prv, idat, T) can be flops instead of decodes of st / t.
    reg  [3:0]  st_n;   reg [4:0] t_n;   reg [7:0] si_n;   reg rw_n, cv_n, rb_n;   reg [7:0] rem_n;   reg [3:0] rt_n;
    reg  [2:0]  ic_n, il_n;   reg [7:0] orow_n;
    wire        o_s01 = !cur_vld && !rowin && rt[3:1] == 3'd0;                  // start: reads 0, 1 of row 0
    assign      o_r3s = !cur_vld && rowin && rt == 4'd2;                        // start: read 2 at the first row's load
    assign      o_r3  = cur_vld && rem != 8'd0 && rem <= 8'd4 && rt == 4'd2;    // read 2 at the row switch
    wire        o_r1  = cur_vld && rem[7:2] == 6'd6 && rt == 4'd0;              // reads 0 / 1 of the next row
    wire        o_r2  = cur_vld && rem[7:2] == 6'd5 && rt == 4'd1;
    wire        o_pc  = rt >= 4'd3 && opg == 3'd5;                              // reads 3.. : one per 6 words
    assign      o_iss = so[S_OUT] && !orow[7] && (o_s01 || o_r3s || o_r3 || o_r1 || o_r2 || o_pc);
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
            S_DRN:  if (dn == DN) begin if (`RDO) begin st_n = S_DP; si_n = 8'd1; t_n = 5'd0; end else st_n = S_BT; end
            S_BT:   if (bt_done) begin st_n = pn1 ? S_PREP : S_DP; si_n = {7'd0, skp}; t_n = 5'd0; end
            S_OUT: begin
                if (o_iss) begin
`ifdef R370_RTQ
                    if (r370_rteq) begin rt_n = 4'd0; orow_n = orow + 8'd1; end else rt_n = rt + 4'd1;   // SCE370 RTQ: == (rt == nRm1)
`else
                    if (rt == nRm1) begin rt_n = 4'd0; orow_n = orow + 8'd1; end else rt_n = rt + 4'd1;
`endif
                end
                if (!cur_vld) begin
                    if (rowin) begin rem_n = wdp; cv_n = 1'b1; rw_n = 1'b0; end
                end else if (rg4) rem_n = rem - 8'd4;
                else if (rowin) begin rem_n = wdp - 8'd4 + {6'd0, rem[1:0]}; rw_n = 1'b0; end
                else if (rem == 8'd0 && orow == 8'd128) st_n = S_END;
                if (fv && c0f) rw_n = 1'b1;
            end
            default: ;
        endcase
    end
    // next-phase flags from the one-hot so and flops (== st_n == S_*, checked under SCE_DBG); pnq = (p == nseam), registered from p's next value
`ifdef R370_REM
    // Subtracting four leaves bits 1:0 unchanged. Only the row handoff
    // accumulates wdp[1:0], or loads the first row. Factor bit 1 as one XOR.
    wire rem_live = !ini_c && st != S_PREP;
    wire rem_first = st == S_OUT && rowin && !cur_vld;
    wire rem_cross = st == S_OUT && rowin && cur_vld && !rg4;
    wire rem_flip0 = rem_cross && wdp[0];
    wire rem_base1 = rem_lo[1] ^ (rem_cross && wdp[1]);
    wire rem_carry0 = rem_lo[0] && rem_flip0;
    wire [1:0] rem_step = {rem_base1 ^ rem_carry0, rem_lo[0] ^ rem_flip0};
    wire [1:0] rem_lo_d = rem_step & {2{rem_live && !rem_first}}
                        | (wdp[1:0] & {2{rem_live && rem_first}});
    logic q_rem_lo0;
    always_ff @(posedge i_clk) q_rem_lo0 <= rem_lo_d[0];
    assign rem_lo[0] = q_rem_lo0;
    logic q_rem_lo1;
    always_ff @(posedge i_clk) q_rem_lo1 <= rem_lo_d[1];
    assign rem_lo[1] = q_rem_lo1;
`endif
    wire a14_phase_clear = ini_c || (rdg && wrp);
    logic q_wrp;
    always_ff @(posedge i_clk) q_wrp <= !a14_phase_clear && (bt_done ? pp_wrn : wrp);
    assign wrp = q_wrp;
    logic q_wx;
    always_ff @(posedge i_clk) q_wx <= !a14_phase_clear && (bt_done ? pp_x : wx);
    assign wx = q_wx;
    logic q_rowin;
    always_ff @(posedge i_clk) q_rowin <= !ini_c && rw_n;
    assign rowin = q_rowin;
    logic q_cur_vld;
    always_ff @(posedge i_clk) q_cur_vld <= !ini_c && cv_n;
    assign cur_vld = q_cur_vld;
    reg        pnq;
    always @(posedge i_clk) pnq <= ({2'd0, p + {5'd0, bt_done}} == nseam);
`ifdef R_INP
    reg  [46:0] inposR;   reg irl;
`ifdef RSK
    wire [46:0] inpos;
    genvar rs_pos;
    generate for (rs_pos=0;rs_pos<47;rs_pos=rs_pos+1) begin : G_RPOS
        assign inpos[rs_pos] = (ic==rs_pos/6) && (il==rs_pos%6);
    end endgenerate
`else
    wire [46:0] inpos = 47'd1 << ({3'd0, ic} * 6 + {3'd0, il});   // SCE360: decoded (only read in S_IN)
`endif
`ifdef SCE_DBG
    always @(posedge i_clk) if (st == S_IN && inpos != inposR) $display("INP MISMATCH @%0t", $time);
`endif
`else
    reg  [46:0] inpos;   reg irl;
`endif
                                            // one-hot ic * 6 + il (ic 7 il 5 is never reached), ir == 127 (registered, set >= 47 cycles before use)
    wire [46:0] inpos_n = in_v ? {inpos[45:0], inpos[46]} : inpos;
    wire       in_end = in_v && inpos[46] && irl;
    assign     ini_d  = so[S_IN] && ({ic, il, ir} == 13'd0) && !in_v && !(i_in_valid && rdy);   // FSM initial state: nothing received yet
    wire       dp_n   = (bt_done && !pn1) || rdg || (so[S_DP] && !(slot_end && last_slot));
    wire       pre_n  = 1'b0;
    wire       prep_n = bt_done && pn1;
    wire       in_n   = so[S_IN] && !in_end;
    // == (st_n == S_OUT), written from the flops (the st_n case pulls t's compares into the tsR / cpR selects)
    wire       os_inc = so[S_OUT] && cur_vld && rg4;                       // oidx_n = oidx + 1
    wire       os_ld3 = so[S_OUT] && cur_vld && !rg4 && rowin && rem[1:0] == 2'd0;   // oidx_n = 3
    wire       os_ld2 = so[S_OUT] && rowin && (!cur_vld || (!rg4 && rem[1:0] != 2'd0));   // oidx_n = 2
    wire       os_hold = !(os_inc || os_ld3 || os_ld2);                              // oidx_n = oidx
    wire       out_n  = so[S_PREP] || (so[S_OUT] && !(cur_vld && !rowin && rem == 8'd0 && orow == 8'd128));
`ifdef R370_RG4
    // SCE371 RG4 (GPT walls7): rem and rg4 are reset together; rg4 == |rem[7:2] after every update. A four-byte step leaves at
    // least four bytes iff rem was at least eight; (wdp + rem[1:0] - 4) mod 256 is below four iff the low-byte sum is 4..7.
    wire r370_rge4 = |rem[7:2], r370_rge8 = |rem[7:3];
    wire r370_rlc = (wdp[1] && rem[1]) || ((wdp[1] || rem[1]) && wdp[0] && rem[0]);
    wire r370_rcx = (|wdp[7:3]) || (wdp[2] == r370_rlc);
    reg  r370_rgn;
    always @* begin
        r370_rgn = r370_rge4;
        case (st)
            S_PREP: r370_rgn = 1'b0;
            S_OUT: if (!cur_vld) begin if (rowin) r370_rgn = |wdp[7:2]; end
                   else r370_rgn = r370_rge8 || (!r370_rge4 && rowin && r370_rcx);
        endcase
    end
    wire r370_rg4d = !ini_c && r370_rgn;
    always @(posedge i_clk) rg4 <= r370_rg4d;
`ifdef SCE_DBG
    always @(posedge i_clk) if (^{rem_n, ini_c} !== 1'bx && r370_rg4d !== (!ini_c && (rem_n >= 8'd4))) $display("R370 MISMATCH rg4 %b rem_n %0d @%0t", r370_rg4d, rem_n, $time);
`endif
`else
    always @(posedge i_clk) rg4 <= !ini_c && (rem_n >= 8'd4);   // rem's writes: ini_c reset (0) and the S_PREP / S_OUT cases mirrored by rem_n
`endif
`ifdef SCE_DBG
    always @(posedge i_clk) if (!ini_c && out_n != (st_n == S_OUT)) $display("OUT_N MISMATCH st %0d @%0t", st, $time);
`endif

    // ------------------------------------------------------------------ one-cycle lookahead of the slot counter
    // tN / siN / dpL are flops holding t_n / si_n / dp_n (the next cycle's t, si, ...); rk / wk are the chunks of the read / write
    // in the next cycle (counted from the slot start). Their own next values are the shadow's next-next state: seN (slot_end in the
    // next cycle) replaces se_r; n_* are stable from t = 4 up to slot_end (a_se >= 6). Checked against the shadow under SCE_DBG.
`ifdef R370_SN
    reg  [4:0] tN_o, tN_d; wire [4:0] tN;   reg [7:0] siN_o, siN_d; wire [7:0] siN;   reg [6:0] siN1, siNm1;   reg dpL_o; wire dpL;   reg [2:0] rk;
`define R370TN tN_o
`define R370SN siN_o
`define R370DP dpL_o
`define R370RL rklast_o
`else
    reg  [4:0] tN, tN_d;   reg [7:0] siN, siN_d;   reg [6:0] siN1, siNm1;   reg dpL;   reg [2:0] rk;
`define R370TN tN
`define R370SN siN
`define R370DP dpL
`define R370RL rklast
`endif
`ifdef R_SI   // siN holds the next si except in the bt_done / rdg cycle (si <= skp / 1 there)
    always @(posedge i_clk) si7 <= !(bt_done || rdg) && siN[7];
`ifdef SCE_DBG
    always @(posedge i_clk) if (dp && si7 != si[7]) $display("SI7 MISMATCH %b %0d @%0t", si7, si, $time);
`endif
`endif
`ifdef R_T     // t < 2, from tN (the next t) except in the bt_done / rdg cycle (t <= 0 there)
    reg        tl2;
    always @(posedge i_clk) tl2 <= bt_done || rdg || (tN < 5'd2);
`ifdef SCE_DBG
    always @(posedge i_clk) if (dp && tl2 != (t < 5'd2)) $display("TL2 MISMATCH %b %0d @%0t", tl2, t, $time);
`endif
`endif
    // Dynamic schedule: a write-back of chunk c of row r is issued in the fire cycle of that chunk (D = cwr in the cycle after), when
    // c >= knx(r) in a write-back pass; a read yields to it. wfm_q / wfl_q are the registered pre-decodes (frm / frl fire next cycle and
    // its chunk is changed by the seam), compared at the p1 stage against tk (thermometer of knx, taken in t = 0..1 from th[0]).
    reg  [7:0]  rot_pre;                     // rotR two cycles ahead, one flop per 2 rotR flops
    wire       seN;
    wire       iswN  = so[S_IN] && in_v && inpos[46];
    wire [4:0] nR5_n = {1'b0, so[S_PREP] ? pp_nR : nR};
    reg        nRC;                         // nR == nC: no stored chunk after the last one
    reg  [6:0] rdr_p1, rdr_p2, rdr_d;       // row of the read in flight (with rdv_p1 / rdv_p2 / rdv_d)
    reg        wfm_q, wfl_q, kl1;           // write at the next cycle: frm / frl fire (c >= knx)
    reg  [9:0] wram_q;                      // {row, chunk} of the frm fire / row of the frl fire (from rdr_d)
    reg  [7:0] tk;                          // tk[j] = (j >= knx)
`ifdef R370_SN
    reg        rklast_o; wire rklast;        // rk == nR - 1
`else
    reg        rklast;                      // rk == nR - 1
`endif
`ifdef CYC_A
    wire       wf_n   = dpL && (wfm_q || (wfl_q && !wfd_q));   // SCE342 (a): a deferred tail write takes no slot
`else
    wire       wf_n   = dpL && (wfm_q || wfl_q);
`endif
    wire       rd_n   = dpL && !siN[7] && !wf_n;
    wire       se128  = dpL && siN[7] && (tN == 5'd4);
    always @* begin
        tN_d = tN;
        if (dpL)         tN_d = seN ? 5'd0 : tN + 5'd1;
        else if (pre_n)  tN_d = (tN == 5'd1) ? 5'd0 : tN + 5'd1;
        else if (bt_done || rdg) tN_d = {4'd0, !pn1 || rdg};
        siN_d = siN;
        if (bt_done || rdg)        siN_d = {7'd0, skp || rdg};
        else if (dpL && seN)       siN_d = siN + 8'd1;
    end
    always @(posedge i_clk) begin
        // ini_k (a sync_set_reset signal), not an inix copy: DC folded inix[6] into tN[4]'s next-state AOI with tN[4] as an input,
        // so the power-up X survived reset in gate sim and hung it
        if (ini_k) begin
            `R370TN <= 5'd0; `R370SN <= 8'd0; siN1 <= 7'd1; siNm1 <= 7'h7F; `R370DP <= 1'b0; rk <= 3'd0; `R370RL <= 1'b0;
        end else begin
            `R370TN  <= tN_d;
            `R370SN <= siN_d;
            if (bt_done || rdg) begin siN1 <= (skp || rdg) ? 7'd2 : 7'd1; siNm1 <= (skp || rdg) ? 7'd0 : 7'h7F; end
            else if (dpL && seN) begin siN1 <= siN1 + 7'd1; siNm1 <= siNm1 + 7'd1; end
            `R370DP <= ld0 || (dpL && !(seN && siN[7]));
            `ifdef LSK_C6
`ifdef CYC_C6D
            rk  <= ld0 ? (lkL ? (cw6 ? aftercut : 3'd4) : 3'd1) : (!dpL || seN) ? (lkA ? 3'd3 : lkC ? cutchunk : 3'd0) : rk + {2'd0, rd_n};
`else
            rk  <= ld0 ? (lkL ? (cw6 ? 3'd2 : 3'd4) : 3'd1) : (!dpL || seN) ? (lkA ? 3'd3 : lkC ? 3'd1 : 3'd0) : rk + {2'd0, rd_n};
`endif
`else
            rk  <= ld0 ? (lkL ? 3'd4 : 3'd1) : (!dpL || seN) ? (lk ? 3'd3 : 3'd0) : rk + {2'd0, rd_n};
`endif             // ld0: slot 0 chunk 0 is read from bt_done
            `R370RL <= ld0 ? (!rdg && pp_nR == 4'd2 && !lkL) : (!dpL || seN) ? (nRm1 == 4'd0 && !lk) : rd_n ? ({1'b0, rk} == nRm2) : rklast;
        end
    end
    always @(posedge i_clk) begin
        nRm1 <= (bt_done ? pp_nR : nR) - 4'd1;   // nR loads pp_nR at bt_done: DP t0 needs nRm2 already
`ifdef RSK
        nRm2 <= rs && !rdg ? ((rs4 && siN!=1) ? 4'd2 : 4'd3) : (bt_done ? pp_nR : nR) - 4'd2;
`else
        nRm2 <= (bt_done ? pp_nR : nR) - 4'd2;
`endif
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
`ifdef CYC_A
    wire   wf2   = wfm_d || (kl1 && !kd);
`else
    wire   wf2   = wfm_d || kl1;
`endif
    `ifdef LSK_C6
`ifdef CYC_C6D
    wire [2:0] rdk_n = dpL ? rk : (ld0 && lkL) ? (cw6 ? cutchunk : 3'd3) : rt[2:0];
`else
    wire [2:0] rdk_n = dpL ? rk : (ld0 && lkL) ? (cw6 ? 3'd1 : 3'd3) : rt[2:0];
`endif
`else
    wire [2:0] rdk_n = dpL ? rk : (ld0 && lkL) ? 3'd3 : rt_n[2:0];
`endif
    wire [6:0] rdr_n = dpL ? siN[6:0] : {orow[6:1], orow[0] | (ld0 && (skp || rdg))};   // s0n: the first read is row 1
    wire       ord_n = o_iss;
    integer    k0, kf, kg;
    always @(posedge i_clk) inix <= {8{ini_d}};
    // fire lookahead (see stream chunk): the fire of the next cycle from the read pipeline / input position flops
`ifdef RSK
    wire       frm_n = frm_r;
`else
    wire       frm_n = rdv_p2 && (rdk_p2 != 3'd0) && !`DMK(rdk_p2);                 // stored chunk rdk_p2 lands: chunk rdk_p2 - 1 fires
`endif
    wire       frl_n = frl_q;                                      // the last chunk landed with nothing after it
    // fim_q: a word 6 kf is next in S_IN (in_end only ever precedes word 0); the fire itself waits for i_in_valid, but the chunk
    // selects (fk / rpz / tsR / c0f) take fic_n from fim_q alone so the 1 ns input delay only reaches the enables
    // in_v picks between the encodings of inpos (no shift) and inpos rotated by one (inpos_n[i] = inpos[i - 1]), so in_v is the last
    // level of the fk / tsR selects instead of the first
    reg        fim_q, fim_n;   reg [2:0] fic_n;   reg [5:0] ilg_n;
    reg        fimA, fimB;     reg [2:0] ficA, ficB;
    always @* begin
`ifdef RSK
        // S_IN uses the existing chunk and word registers. Word 5 of
        // chunk 7 is never issued because the row ends after 47 words.
        fimA = il==0 && ic!=0;
        fimB = il==5;
        ficA = ic - 3'd1;
        ficB = ic;
`else
        fimA = 1'b0; ficA = 3'd0; fimB = 1'b0; ficB = 3'd0;
        for (kf = 1; kf < 8; kf = kf + 1) begin
            if (inpos[6*kf])     begin fimA = 1'b1; ficA = kf - 1; end
            if (inpos[6*kf - 1]) begin fimB = 1'b1; ficB = kf - 1; end
        end
`endif
        fim_q = (in_v ? fimB : fimA) && so[S_IN];
        fic_n = in_v ? ficB : ficA;
        fim_n = fim_q && i_in_valid;
`ifdef RSK
        ilg_n = 6'b1 << il_n;
`else
        for (kg = 0; kg < 6; kg = kg + 1) begin
            ilg_n[kg] = 1'b0;
            for (kf = 0; kf < 8; kf = kf + 1) if (6*kf + kg < 47) ilg_n[kg] = ilg_n[kg] | inpos_n[6*kf + kg];
        end
`endif
    end
    wire       fire_n = frm_n || frl_n || fim_n || iswN;
`ifdef RSK
    DFFHQX4 u_pd_u365_fq (.Q(pd_fv),.D(fire_n && !inix[4]),.CK(i_clk));
`endif
`ifdef RSK
    wire [2:0] fk_n   = frm_n ? rdk_p2 - 3'd1 : (fim_q && !frl_n) ? fic_n : lastk_e;
`else
    wire [2:0] fk_n   = frm_n ? rdk_p2 - 3'd1 : (fim_q && !frl_n) ? fic_n : lastk;
`endif
`ifdef LSK_WRP
`ifdef RSK
    assign dmy_n = (lkA && frm_oh[3]) || (lkC && frm_oh[1]);
`else
    assign     dmy_n  = `DMK(fk_n);
`endif
`endif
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
`ifdef R370_SOD
    wire        r370_btn = (so[S_DRN] && dn == DN && !`RDO) || (so[S_BT] && !bt_done);
    // registers reset directly by i_rst: FSM state, input handshake
    integer rs0;
    // synopsys sync_set_reset "i_rst"
    always @(posedge i_clk)
        if (i_rst) begin
            so <= 10'd1 << S_IN; in_v <= 1'b0; ldA <= 6'd0; inqR <= 6'd0;
        end else begin
            so <= 10'd1 << st_n;
            so[S_BT] <= r370_btn;   // SCE370: direct decode (== st_n == S_BT)
            in_v <= i_in_valid && rdy;   // TA A120-2: a word is taken only when i_in_valid and o_in_ready are both high (rdy == o_in_ready == S_IN except right after reset)
            for (rs0 = 0; rs0 < 6; rs0 = rs0 + 1) ldA[rs0] <= rdv_p2 || (i_in_valid && rdy && in_n && ilg_n[rs0]);
            inqR <= {6{i_in_valid && rdy && in_n}};
        end
`ifdef SCE_DBG
    always @(posedge i_clk) if (!inix[0] && r370_btn !== (st_n == S_BT)) $display("R370 MISMATCH sod %b st_n %0d @%0t", r370_btn, st_n, $time);
`endif
`endif
    always @(posedge i_clk) begin
        if (inix[0]) begin
            se_r <= 1'b0; finR <= 7'h7F; frd <= 1'b0; fwr <= 1'b0; rdA <= 10'd0;
        end else begin
`ifdef R370_SOD
`endif
            se_r  <= seN;
            finR  <= {7{in_n}};
            frd   <= ld0 || rd_n || ord_n;   // ld0: slot 0 chunk 0 (rdA = {orow_n, rt_n} = 0 outside S_OUT)
            fwr   <= wf_n;
            rdA   <= {rdr_n, rdk_n};
        end
`ifdef CYC_A
        wra <= (wfl_q && !wfd_q) ? {rdr_d, lastk} : wram_q;
`else
        wra <= wfl_q ? {rdr_d, lastk} : wram_q;
`endif
        wram_q <= {rdr_p1, rdk_p1 - 3'd1};
        if (inix[0]) begin wfm_q <= 1'b0; wfl_q <= 1'b0; kl1 <= 1'b0; end
        else begin wfm_q <= wfm_d; kl1 <= kl1_d; wfl_q <= kl1; end
`ifdef M_T
        if (inix[1]) begin tupG <= 0; end
        else begin tupG <= {`NT{(so[S_DRN] && dn == DN) || (dec && lo)}}; end
`else
        if (inix[1]) begin tupR <= 16'd0; end
        else begin tupR <= {16{dec && !xin}}; end
`endif
        // rot_pre = rotR of the next cycle: DP the slot end of slots 0..127 (t_n + 1 == a_se without a slot end), or S_OUT rt == nR after a burst
        if (inix[2]) begin rot_pre <= 8'd0; rotR <= 16'd0; end
        else begin
            rot_pre <= {8{(pa && dpL && !wrp) || (dpL && !seN && !siN[7] && !wf2 && (rd_n ? ({1'b0, rk} == nRm2) : rklast)) || (so[S_OUT] && cur_vld && rem[7:2] == 6'd8)}};
            for (k0 = 0; k0 < 16; k0 = k0 + 1) rotR[k0] <= rot_pre[k0 / 2];
        end
        ivR <= i_in_valid;
`ifdef M_CP
        if (inix[3]) begin cpAg <= 8'd0; cpBg <= 8'd0; end
        else for (k0 = 0; k0 < 8; k0 = k0 + 1) begin
            cpAg[k0] <= (frm_n || frl_n || iswN) && (in_v ? fkoB[k0] : fkoA[k0]);
            cpBg[k0] <= in_v ? (fim_qB && fkoB[k0]) : (fim_qA && fkoA[k0]);
        end
`else
        if (inix[3]) begin cpA <= 24'd0; cpB <= 24'd0; end
        else for (k0 = 0; k0 < 24; k0 = k0 + 1) begin   // in_v selects last: fk_n per in_v value (fk_nA / fk_nB)
            cpA[k0] <= (frm_n || frl_n || iswN) && (in_v ? fkoB[k0 / 3] : fkoA[k0 / 3]);
            cpB[k0] <= in_v ? (fim_qB && fkoB[k0 / 3]) : (fim_qA && fkoA[k0 / 3]);
        end
`endif
        if (inix[4]) begin
`ifdef R_INP
            inposR <= 47'd1;
`else
            inpos <= 47'd1;
`endif
            irl <= 1'b0; fv <= 1'b0; fd <= 1'b0; fxe <= 1'b0;
        end else begin
`ifdef R_INP
            if (so[S_IN]) inposR <= in_v ? {inposR[45:0], inposR[46]} : inposR;
`else
            if (so[S_IN]) inpos <= inpos_n;
`endif
            irl <= (ir == 7'd127);
            fv  <= fire_n;
`ifdef RSK
            fd  <= fire_n && !out_n && (frw_n != 7'd0) && !dmy_n;
`else
            fd  <= fire_n && !out_n && (frw_n != 7'd0) && !`DMK(fk_n);
`endif
            fxe <= frm_n;
        end
        lastk1 <= lastk + 3'd1;
        fk  <= fk_n;   frw <= frw_n;   c0f <= (fk_n == 3'd0);
        rdr_p1 <= rdA[9:3];   rdr_p2 <= rdr_p1;   rdr_d <= rdr_p2;
        nRC <= (nR == nC);
        pc  <= inix[5] ? 7'd1 : pc_n;
        fe  <= inix[5] ? 7'd0 : {7{s1v}} & pc_n;
        if (inix[5]) lwR <= 12'd0;
        else lwR <= {12{s2v}};
        // oidx_n == c without the incrementer: oidx + 1 == c is oidx == c - 1 (the selects come from rem / rowin / cur_vld flops, one AND-OR level)
        if (inix[4]) ws <= 6'd1;
        else ws <= os_inc ? {ws[4:0], ws[5]} : os_ld3 ? 6'b001000 : os_ld2 ? 6'b000100 : ws;
`ifdef CYC_C6D
        utx <= lkA ? lastk - 3'd3 : lkC ? (deep ? 3'd4 : 3'd5) : lastk;        // fires per row - 1 (chunks 3.. / 1.. / 0.. lastk)
`else
`ifdef RSK
        utx <= lkA ? lastk - 3'd3 : lkC ? lastk - 3'd1 : lastk_e;        // fires per row - 1 (chunks 3.. / 1.. / 0.. lastk)
`else
        utx <= lkA ? lastk - 3'd3 : lkC ? lastk - 3'd1 : lastk;        // fires per row - 1 (chunks 3.. / 1.. / 0.. lastk)
`endif
`endif
        for (k0 = 0; k0 < 30; k0 = k0 + 1) utR[k0] <= (utx == (k0 % 5) + 3);
        rpzf <= fkl_n;
        if (adv) begin s1lf <= (qak == lastk); s2lf <= s1lf; end
        if (adv) begin aL0 <= (qak != 3'd0); p0x <= qav && (qak == 3'd0) && (qarow == 7'd127); end
    end
    always @(posedge i_clk) begin
        seam_q <= i_seam_num;
`ifdef H365_RDY
`ifdef SCE_DBG
        rdy_ref <= i_rst ? 1'b0 : in_n;
`endif
`else
        rdy    <= ini_s ? 1'b1 : in_n;
`endif
    end
`ifdef SCE_DBG
    reg [3:0] st_c; reg [4:0] t_c; reg [7:0] si_c; reg rw_c, cv_c, rb_c; reg [7:0] rem_c; reg [3:0] rt_c; reg chk_on;
    always @(posedge i_clk) begin
        st_c <= st_n; t_c <= t_n; si_c <= si_n; rw_c <= rw_n; cv_c <= cv_n; rb_c <= rb_n; rem_c <= rem_n; rt_c <= rt_n; chk_on <= !ini_c;
        if (chk_on && !ini_c && (rdy != (st == S_IN) || st != st_c || t != t_c || si != si_c || rowin != rw_c || cur_vld != cv_c || rbusy != rb_c || rem != rem_c || rt != rt_c))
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
    always @(posedge i_clk) if (chk_on && !ini_c) begin
        cbad = 1'b0;
        if (so != (10'd1 << st) || se_r != (r_dp && t >= a_se) || frd != r_rd || fwr != r_wr || finR != {7{st == S_IN}}) cbad = 1'b1;
        if (r_rd && rdA != r_ra) cbad = 1'b1;
        if (frl_q != (rdv_d && rdk_d == lastk && nRC)) cbad = 1'b1;
        if (fkoA != (1 << fk_nA) || fkoB != (1 << fk_nB)) cbad = 1'b1;
        if (r_wr && (wra != {si[6:0] - 7'd1, r_wk[2:0]})) cbad = 1'b1;
        if ((in_v && st == S_IN) && rdv_d) cbad = 1'b1;
        if (rdv_d && (rdr_d != rdA_d3[9:3] || rdk_d != rdA_d3[2:0])) cbad = 1'b1;
        if (bt_done && (pp_wn != pp_w - pp_pe || pp_wl != pp_wn - 8'd1 || pp_nR != nck(pp_w + 8'd4) - {3'd0, pp_x} || pp_nC != nck(pp_wn) ||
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
        if (!bt_done && !rdg && (tN != t_n || siN != si_n || dpL != dp_n)) cbad = 1'b1;   // bt_done is combinational: ld0 loads DP t0 directly
        if (dp_n != (st_n == S_DP) || pre_n != (st_n == S_PRE) || prep_n != (st_n == S_PREP) || in_n != (st_n == S_IN)) cbad = 1'b1;
        if (cbad) $display("CTL MISMATCH st %0d t %0d si %0d @%0t", st, t, si, $time);
    end
`endif
`ifdef SCE_DBG
    // cR: line tags. ltg[m] = {row, chunk} of stage m (0 = cwr); a computed fire must find the chunk above at the U tap, a write its
    // chunk in cwr, and the gearbox its chunk in cwr
    reg [10:0] ltg [0:7];   reg [7:0] grow;   reg [5:0] gwd;   integer kt;
    always @(posedge i_clk) begin
        if (fv) begin
            ltg[0] <= {1'b0, frw, fk};
            for (kt = 1; kt < 8; kt = kt + 1) ltg[kt] <= ltg[kt - 1];
            if (fd && !(frw == 7'd1 && !wrp) && ltg[utx] !== {1'b0, frw - 7'd1, fk}) $display("LINE HAZARD U row %0d chunk %0d tap %0d has %0d/%0d @%0t", frw, fk, utx, ltg[utx][9:3], ltg[utx][2:0], $time);
        end
        if (ini_s || pa) begin grow <= 8'hFF; gwd <= 6'd0; end
        else if (st == S_OUT) begin
            if (!cur_vld) begin if (rowin) begin grow <= grow + 8'd1; gwd <= 6'd2; end end
            else if (rg4) begin
                gwd <= gwd + 6'd1;
                if (4 * gwd < wdp && ltg[0][2:0] !== gwd / 6) $display("LINE HAZARD gearbox row %0d word %0d has %0d/%0d @%0t", grow, gwd, ltg[0][9:3], ltg[0][2:0], $time);
            end else if (rowin) begin
                grow <= grow + 8'd1; gwd <= (rem[1:0] == 2'd0) ? 6'd3 : 6'd2;
                if (ltg[0] !== {1'b0, grow[6:0] + 7'd1, 3'd0}) $display("LINE HAZARD gearbox switch to row %0d has %0d/%0d @%0t", grow + 8'd1, ltg[0][9:3], ltg[0][2:0], $time);
            end
            if (cur_vld && !rg4 && !rowin && !(rem == 8'd0 && orow == 8'd128)) $display("LINE HAZARD gearbox stall rem %0d @%0t", rem, $time);
        end
    end
`endif

    // ------------------------------------------------------------------ slot constants (see slot control)
    integer tki;
    always @(posedge i_clk) begin
        if (ini_k) tk <= 8'd0;
`ifdef R_T
        else if (dp && tl2) for (tki = 0; tki < 8; tki = tki + 1)
`else
        else if (dp && t < 5'd2) for (tki = 0; tki < 8; tki = tki + 1)
`endif
            // pa: thl[7:0] <= K without the tinm compare (thl[7:0] = pend == 0 || pmg[0] ? 255 : min(pmk[0] ? th[0] : 255, bcol))
            tk[tki] <= pa ? (pend != 0 && !pmg[0] && ((pmk[0] && th[0] <= 24 * tki + 23) || bcol <= 24 * tki + 23)) : (th[0] <= 24 * tki + 23);
    end

    // ------------------------------------------------------------------ datapath registers
`ifdef A14_CHECK
    reg [47:0] a14_dir_ref;
    integer dcheck;
    always @(posedge i_clk) begin
        if (old_push) a14_dir_ref <= dirq;
        if (bvp[0]) for (dcheck=0;dcheck<6;dcheck=dcheck+1)
            if (w4dn[dcheck] !== a14_dir_ref[2*w4in[dcheck]+:2])
                $fatal(1,"argmin direction %d",dcheck);
    end
`endif
    integer j0, j1, jpair;
    reg  [1:0]     tdd [0:3];               // step of row 4g + e of the group g being pushed: 1 = lft, 2 = rgt
    reg            ini_t, prep_d, xr;
`ifdef RSK
    always @(posedge i_clk) begin
        if (pa) rs_th1 <= thl[15:8];
    end
    wire a14_first_d = !thfx && !ini_t && (pa ||
        (rs_first1 && (prep_d || (rotR[0] ? xr : !(so[S_DRN] && `RDO)))));
    logic q_rs_first1;
    always_ff @(posedge i_clk) q_rs_first1 <= a14_first_d;
    assign rs_first1 = q_rs_first1;
`endif
    // thfx declared with pa1.   // SCE331: skip pass, rotate right after xr came before the th sort pipeline settled -> reload th one cycle later
    reg  [1:0]     tsd [0:NL-1];
    // SCE339 T planes. Plane k = the steps of pending slot k, 32 words x 8 bits (word w = rows 4w..4w+3, row 4w+e at bits 2e +: 2;
    // 1 = col+1, 2 = col-1 going down). A backtrace pushes one group per decode (groups 31 down to 0, 32 pushes): only plane pins
    // shifts (word 0 takes {tdd[3..0]}, word w takes word w-1), so after the backtrace word g holds group g; the other planes hold.
    // This is the old T (rotated by 4 per push / by 1 per row, base-3 re-encode of the other slots) in absolute row order:
    // T[j] = row ar + j, so T[1] = row ar + 1 (gsel / rsel) and, at pa, T[124] (row 0's entry before the last push) = row 0.
    // Each plane is clocked through 16 hand ICGs (TLATNCAX12, 16 flops each) with the shared enable pps[k], no hold mux.
`ifdef SCE353_TRING
    reg  [4*NL-1:0] pps4;                   // SCE353: ring r of plane k is pushed at the next edge (bit 4k + r: tupR, pins == k, tg3 % 4 == r)
`else
    reg  [NL-1:0]  pps;                     // plane k shifts at the next edge (tupR with pins == k), registered with tupR
`endif
    reg  [NL-1:0]  pact;                    // slot k < pend, registered: masks reads of planes not yet written (power-up X)
`ifdef SCE353_TRING
    reg  [4:0]     gx;                      // SCE353: (ar + 1) / 4, the group of the row whose step the next rotate applies
`else
    reg  [31:0]    gsel;                    // one-hot (ar + 1) / 4: group of the row whose step the next rotate applies
`endif
    wire [3:0]     rsel;                    // one-hot (ar + 1) % 4
    wire [255:0]   pv [0:NL-1];             // plane k, row r at bits 2r +: 2
    wire [7:0]     pw0 = {tdd[3], tdd[2], tdd[1], tdd[0]};
    // tdd is consumed only at the edge after a decode (push / pa), both in S_BT: clock it from a TLATNCAX12 with E = bt so it
    // launches with the same CK->ECK delay as the plane flops that capture it (DC-SDF hold; SCE347 ff4 pattern)
    wire           gtd; `ifdef R370_NOICG wire gtd_en; `endif
    `ifdef R370_NOICG assign gtd_en = (bt); `else TLATNCAX12 u_tdcg (.ECK(gtd), .E(bt), .CK(i_clk)); `endif
    `ifdef R370_NOICG always @(posedge i_clk) if (gtd_en) `else always @(posedge gtd) `endif begin
        tdd[3] <= (te3 == 2'd3) ? stp3 : tsv3;
        tdd[2] <= te3[1]        ? stp2 : tsv2;
        tdd[1] <= (te3 != 2'd0) ? stp1 : tsv1;
        tdd[0] <= stp0;
    end
`ifdef SCE353_TRING
    // SCE353 T rings. Plane k = 4 rings of 8 words (word = 4 rows x 2 bits, row 4g + e at bits 2e +: 2); ring r holds groups
    // r, r + 4, .., r + 28. Push (backtrace, groups 31 down to 0, one per decode): ring tg3 % 4 of plane pins shifts up
    // (W[0] <= tdd, W[i + 1] <= W[i]), so after the 32 pushes W[i] of ring r = group r + 4i. Read: group g at W[0] of ring
    // g % 4 (no 32:1 mux). Ring r of every plane rotates up (W[0] <= W[7]) while trp[r] (up-rotations mod 8) differs from
    // ttg[r] = -(index of the first group of ring r at or after gx) mod 8: a passed group's ring moves on (7 rotations, >= 12
    // rows ahead of its use) and every ring is home (trp 0) whenever gx = 0 (pa, redo, backtrace).
    reg  [2:0]     trp [0:3];
    wire [2:0]     ttg [0:3];
    reg  [3:0]     trq;                     // ring r rotates at the next edge (SCE393 R2: registered one cycle early)
    wire [3:0]     a14_trq_d;
    wire [3:0]     trq_c;                   // the original combinational form (check only)
    wire [7:0]     tw0 [0:4*NL-1];          // W[0] of ring r of plane k at 4k + r
    genvar gk, grr, grc;
    generate for (grr = 0; grr < 4; grr = grr + 1) begin : G_TT
        assign ttg[grr] = 3'd0 - (gx[4:2] + {2'd0, (gx[1:0] > grr)});
        assign trq_c[grr] = trp[grr] != ttg[grr];
        always @(posedge i_clk) trp[grr] <= ini_t ? 3'd0 : trp[grr] + {2'd0, trq[grr]};
        // next-state: gx_n mirrors the gx writes of the always block (ini_t / pa clear, rotate on rsel[3])
        wire [2:0] trp_n = trp[grr] + {2'd0, trq[grr]};
        wire [4:0] gx_n  = (ini_t || pa) ? 5'd0 : (!prep_d && rotR[0] && rsel[3]) ? gx + 5'd1 : gx;
        wire [2:0] ttg_n = 3'd0 - (gx_n[4:2] + {2'd0, (gx_n[1:0] > grr)});
        wire       trq_d = (trp_n != ttg_n);
        wire       trq_z; wire r393_nrt = !ini_t;
        AND2X1 u393_trq (.A(trq_d), .B(r393_nrt), .Y(trq_z));
        assign a14_trq_d[grr] = trq_z;
        always @(posedge i_clk) trq[grr] <= trq_z;
`ifdef R393_CHK
        always @(posedge i_clk) if (!ini_t && trq[grr] !== trq_c[grr]) $display("R393 TRQ MISMATCH r=%0d t=%0t", grr, $time);
`endif
    end endgenerate
`ifdef RSK
    // T[0] remains directly readable on pa. In the other three trits
    // 11 escapes a right step in the last position. When both
    // earlier steps are right, the otherwise unused 11,11 code suffices.
    wire [4:0] rs_pack = !pw0[7] ? pw0[6:2] :
        !pw0[3] ? {pw0[2],pw0[5:4],2'b11} :
        !pw0[5] ? {pw0[4],2'b11,2'b00} : 5'b01111;
    function [7:0] rs_unpack;
        input [6:0] x;
        begin
            if (&x[5:2]) rs_unpack = {6'b101010,x[1:0]};
            else if (&x[3:2]) rs_unpack = {2'b10,x[5:4],1'b0,x[6],x[1:0]};
            else if (&x[5:4]) rs_unpack = {3'b100,x[6],2'b10,x[1:0]};
            else rs_unpack = {1'b0,x};
        end
    endfunction
    generate for (gk=0;gk<NL;gk=gk+1) begin : G_PL
        for (grr=0;grr<4;grr=grr+1) begin : r
            wire psh = pps4[4*gk + grr];
            reg [55:0] w;
            wire ren;
            if (4*gk+grr==14 || 4*gk+grr==7 || 4*gk+grr==6) begin : early
                wire psh_d = !inix[1] && dec && !xin && pins==gk && tg3[1:0]==grr;
                logic q_ren;
                always_ff @(posedge i_clk) q_ren <= psh_d || a14_trq_d[grr];
                assign ren = q_ren;
            end else assign ren = psh || trq[grr];
`ifdef A14_CHECK
            always @(posedge i_clk) if (!ini_t && ren !== (psh || trq[grr]))
                $fatal(1,"ring enable %d %d",gk,grr);
`endif
            always @(posedge i_clk) if (ren)
                w <= {w[48:0],psh ? {rs_pack,pw0[1:0]} : w[55:49]};
            assign tw0[4*gk+grr] = {1'b0,w[6:0]};
        end
    end endgenerate
`else
    generate for (gk = 0; gk < NL; gk = gk + 1) begin : G_PL
        for (grr = 0; grr < 4; grr = grr + 1) begin : r
            wire        psh = pps4[4*gk + grr];
            wire        ren = psh | trq[grr];
            wire [63:0] w;                  // W[i] at 8i +: 8
`ifdef R_RING
            for (grc = 0; grc < 2; grc = grc + 1) begin : c   // SCE360: 32 / 32 flops per TLATNCAX12
                wire gck; `ifdef R370_NOICG wire gck_en; `endif
                `ifdef R370_NOICG assign gck_en = (ren); `else TLATNCAX12 u_rcg (.ECK(gck), .E(ren), .CK(i_clk)); `endif
                reg [31:0] q;
                if (grc == 0) begin : w0
                    `ifdef R370_NOICG always @(posedge i_clk) if (gck_en) `else always @(posedge gck) `endif q <= {w[23:0], psh ? pw0 : w[63:56]};
                end else begin : w4
                    `ifdef R370_NOICG always @(posedge i_clk) if (gck_en) `else always @(posedge gck) `endif q <= w[55:24];
                end
                assign w[32*grc +: 32] = q;
            end
`else
            for (grc = 0; grc < 3; grc = grc + 1) begin : c   // 24 / 24 / 16 flops per TLATNCAX12
                wire gck; `ifdef R370_NOICG wire gck_en; `endif
                `ifdef R370_NOICG assign gck_en = (ren); `else TLATNCAX12 u_rcg (.ECK(gck), .E(ren), .CK(i_clk)); `endif
                if (grc == 0) begin : w0
                    reg [23:0] q;
                    `ifdef R370_NOICG always @(posedge i_clk) if (gck_en) `else always @(posedge gck) `endif q <= {w[15:0], psh ? pw0 : w[63:56]};
                    assign w[23:0] = q;
                end else if (grc == 1) begin : w3
                    reg [23:0] q;
                    `ifdef R370_NOICG always @(posedge i_clk) if (gck_en) `else always @(posedge gck) `endif q <= w[39:16];
                    assign w[47:24] = q;
                end else begin : w6
                    reg [15:0] q;
                    `ifdef R370_NOICG always @(posedge i_clk) if (gck_en) `else always @(posedge gck) `endif q <= w[55:40];
                    assign w[63:48] = q;
                end
            end
`endif
            assign tw0[4*gk + grr] = w[7:0];
        end
    end endgenerate
`endif
    wire [1:0]     prd [0:NL-1];            // plane k at row ar1 / row 0, masked
    wire [1:0]     pr0 [0:NL-1];
    wire [3:0]     gxr = {gx[1:0] == 2'd3, gx[1:0] == 2'd2, gx[1:0] == 2'd1, gx[1:0] == 2'd0};
    generate for (gk = 0; gk < NL; gk = gk + 1) begin : G_PR

`ifdef RSK
        wire [7:0] packed_t = ({8{gxr[0]}} & tw0[4*gk]) | ({8{gxr[1]}} & tw0[4*gk + 1]) | ({8{gxr[2]}} & tw0[4*gk + 2]) | ({8{gxr[3]}} & tw0[4*gk + 3]);
        wire [7:0] sw = rs_unpack(packed_t[6:0]);
`else
        wire [7:0] sw = ({8{gxr[0]}} & tw0[4*gk]) | ({8{gxr[1]}} & tw0[4*gk + 1]) | ({8{gxr[2]}} & tw0[4*gk + 2]) | ({8{gxr[3]}} & tw0[4*gk + 3]);
`endif
        assign prd[gk] = {2{pact[gk]}} & (({2{rsel[0]}} & sw[1:0]) | ({2{rsel[1]}} & sw[3:2]) | ({2{rsel[2]}} & sw[5:4]) | ({2{rsel[3]}} & sw[7:6]));
        assign pr0[gk] = {2{pact[gk]}} & tw0[4*gk][1:0];
    end endgenerate
`ifdef SCE_DBG
    reg trdy_d; integer trk;
    always @(posedge i_clk) begin
        trdy_d <= !trq[gx[1:0]];
        if (!ini_t && (|pps4) && (trp[0] != 3'd0 || trp[1] != 3'd0 || trp[2] != 3'd0 || trp[3] != 3'd0 || (|trq)))
            $display("TRING PUSH NOT HOME t=%0t trp=%0d%0d%0d%0d", $time, trp[3], trp[2], trp[1], trp[0]);
        if (!ini_t && pa && (trp[0] != 3'd0 || (|trq)))
            $display("TRING PA NOT HOME t=%0t gx=%0d trp0=%0d", $time, gx, trp[0]);
        if (!ini_t && !pa && !prep_d && rotR[0] && !trdy_d)
            $display("TRING TAP NOT READY t=%0t ar=%0d gx=%0d", $time, ar, gx);
    end
`endif
`else
    genvar gk, gpc;
    generate for (gk = 0; gk < NL; gk = gk + 1) begin : G_PL
        for (gpc = 0; gpc < 16; gpc = gpc + 1) begin : c
            wire gck; `ifdef R370_NOICG wire gck_en; `endif
            `ifdef R370_NOICG assign gck_en = (pps[gk]); `else TLATNCAX12 u_pcg (.ECK(gck), .E(pps[gk]), .CK(i_clk)); `endif
            reg [15:0] q;
            if (gpc == 0) begin : w0
                `ifdef R370_NOICG always @(posedge i_clk) if (gck_en) `else always @(posedge gck) `endif q <= {pv[gk][7:0], pw0};
            end else begin : wn
                `ifdef R370_NOICG always @(posedge i_clk) if (gck_en) `else always @(posedge gck) `endif q <= pv[gk][16*gpc - 8 +: 16];
            end
            assign pv[gk][16*gpc +: 16] = q;
        end
    end endgenerate
    wire [1:0]     prd [0:NL-1];            // plane k at row ar1 / row 0, masked
    wire [1:0]     pr0 [0:NL-1];
    generate for (gk = 0; gk < NL; gk = gk + 1) begin : G_PR
        reg [7:0] sw; integer w;
        always @* begin sw = 8'd0; for (w = 0; w < 32; w = w + 1) sw = sw | ({8{gsel[w]}} & pv[gk][8*w +: 8]); end
        assign prd[gk] = {2{pact[gk]}} & (({2{rsel[0]}} & sw[1:0]) | ({2{rsel[1]}} & sw[3:2]) | ({2{rsel[2]}} & sw[5:4]) | ({2{rsel[3]}} & sw[7:6]));
        assign pr0[gk] = {2{pact[gk]}} & pv[gk][1:0];
    end endgenerate
`endif
    integer        g1;
    integer        k1;
    reg  [7:0]     plq_n;   reg [7:0] plq;              // the row's last pixel (lane lastl = cw[lastl + 1] at the fire), registered with Lr for q0
    integer        kp;
    always @* begin
        plq_n = 8'd0;
        for (kp = 0; kp < 24; kp = kp + 1) if (lm_eq[kp]) plq_n = plq_n | cw[kp + 1];
    end
    reg  [14:0]    c0s;                     // c0v + cz, registered (both settle long before the final merge)
    // SCE331: the th write chain below (ini_t / pa / rotate without xr / redo) writes th this cycle; thfx reloads th only where it does not
    wire           th_w = ini_t || pa || (!prep_d && rotR[0] && !xr) || (!prep_d && !rotR[0] && so[S_DRN] && `RDO);

    wire [7:0]  cwr_n [0:25];                 // SCE347: next cwr (shared D net of cwr and the prv FFs)
    genvar      gjn;
    generate for (gjn = 0; gjn < 26; gjn = gjn + 1) begin : G_CWRN
        if (gjn >= 2) begin : a assign cwr_n[gjn] = rpz[(gjn + 22) % 24] ? p0r : cw[gjn]; end
        else begin : b assign cwr_n[gjn] = cw[gjn]; end
    end endgenerate
    // Check p0r to cwr hold on routed clocks after moving p0r to data enables.
`ifdef R370_P0R
`ifdef LSK_C6
`ifndef CYC_C6D
    // rdv_d/rdk_d and the two skip modes all update on this edge. Form
    // their next p0rd together so p0r's D and enable use a registered select.
    reg         p0rd;
    always @(posedge i_clk) begin
        if (ini_c) p0rd <= 1'b0;
        else if (bt_done)
            p0rd <= rdv_p2 && lkL &&
                    ((!cw6 && rdk_p2 == 3'd3) || (cw6 && rdk_p2 == 3'd1));
        else if (rdg) p0rd <= 1'b0;
        else p0rd <= rdv_p2 && `DMK(rdk_p2);
    end
`else
    wire        p0rd = rdv_d && `DMK(rdk_d);
`endif
`else
    wire        p0rd = rdv_d && `DMK(rdk_d);
`endif
`else
    wire        p0rd = rdv_d && `DMK(rdk_d);
`endif
    always @(posedge i_clk) begin
        old_push <= push;
        if (inix[5] || pa) late_v <= 1'b0;
        else if (pop_arg) late_v <= push && s3row == 7'd127;
        if (a14_push) late_k <= s3k;
        // Pair comparisons and dirq refer to the same ML word. Keep
        // only the winning two-bit direction of each adjacent pair.
        if (old_push) for (jpair=0; jpair<6; jpair=jpair+1) begin
            late_dir[4*jpair+:2] <= pair_01[jpair] ? dirq[8*jpair+2+:2] : dirq[8*jpair+:2];
            late_dir[4*jpair+2+:2] <= pair_23[jpair] ? dirq[8*jpair+6+:2] : dirq[8*jpair+4+:2];
        end
    end
    always @(posedge i_clk) begin
        // SCE347 fl3: the DP datapath registers (cwr .. bs2, dirr, mwr, czm, plq, msave) are in g_dp, clocked by hand ICGs (E = adv)
        // argmin stages (see argmin)
        for (j0 = 0; j0 < 6; j0 = j0 + 1) begin
            if (a14_push) begin
                pair_01[j0] <= bs2[4*j0 + 1] < bs2[4*j0];
                pair_23[j0] <= bs2[4*j0 + 3] < bs2[4*j0 + 2];
            end
            f4[j0][0] <= pair_01[j0];
            f4[j0][5] <= pair_23[j0];
            f4[j0][4:1] <= {4{(pair_23[j0] ? ML[4*j0+3] : ML[4*j0+2]) < (pair_01[j0] ? ML[4*j0+1] : ML[4*j0])}};
            w4[j0] <= w4n[j0]; w4i[j0] <= w4in[j0][1:0]; w4d[j0] <= w4dn[j0];
        end
        for (j0 = 0; j0 < 3; j0 = j0 + 1) begin
            if (w4[2*j0+1] < w4[2*j0]) begin
               w6[j0] <= w4[2*j0+1]; w6i[j0] <= {1'b1,w4i[2*j0+1]}; w6d[j0] <= w4d[2*j0+1];
            end else begin
               w6[j0] <= w4[2*j0]; w6i[j0] <= {1'b0,w4i[2*j0]}; w6d[j0] <= w4d[2*j0];
            end
`ifdef RSK
            if (rs && bkp[1]==3) begin w6[j0] <= j0==0 ? sbm : 15'h7fff; w6d[j0] <= sbd; end
`endif
        end
`ifndef R370_XR_A
        yv <= yvn;
`endif
        yi <= yin; yd <= ydn;
        // bvp / gm reset: gm must be 0 when ini_c releases bm (the first argmin follows S_TAIL, not S_PRE)
        bvp <= inix[5] ? 4'd0 : {bvp[2:0], late_v && pop_arg}; bkp[0] <= late_k; for (j0 = 1; j0 < 4; j0 = j0 + 1) bkp[j0] <= bkp[j0 - 1];
`ifndef R370_XR_A
        ycv <= yv;
`endif
        yci <= yi; ycd <= yd; yck <= bkp[3]; ycc <= {bkp[3], 4'd0} + {1'b0, bkp[3], 3'd0} + {3'd0, yi};
`ifdef RSK
        if (rs) begin
            if (bkp[3]==3) begin yck <= sbk; yci <= sbi; ycc <= sbc - {6'd0,rs_off}; end
            else if (yi >= rs_lane) begin yck <= bkp[3]+3'd1; yci <= yi-rs_lane; end
            else yci <= yi+{3'd0,rs_off};
        end
`endif
        gm <= !inix[5] && bvp[3];
`ifdef RSK
        // No pointer write is needed after row 127. Use the same flops
        // then for logical bottom directions entering the argmin tree.
        if (adv) begin
            p0xd <= p0x;
            dirq <= (s3v && s3row==127) ? dirr : rs_aligned;
        end
`else
        if (adv) p0xd <= p0x;   dirq <= dirr;
`endif
        if (p0xd) begin c0v <= cs0; c0d <= ltrr[0] ? 2'd2 : ltlr[0] ? 2'd1 : 2'd0; end
        c0s  <= c0v + {7'd0, cz};
        c0l  <= upd ? (c0s <= ycv) : (c0s <= bm);
        if (adv) czq <= fd && (fk == 3'd0) && (frw != 7'd1);
        // a firing chunk replaces the row above in prv (after the DP read it as U); the stream chunk loads as chunks land
        if (fv) lpv <= cw[24];
        if (fv && c0f) p1r <= sq[1];
`ifdef SCE353_TRING
        for (k1 = 0; k1 < NL; k1 = k1 + 1) pps4[4*k1 +: 4] <= {4{!inix[1] && dec && !xin && pins == k1}} & (4'd1 << tg3[1:0]);   // SCE353: = tupR, plane pins, ring tg3 % 4
`else
        pps <= inix[1] ? {NL{1'b0}} : ({NL{dec && !xin}} & ({{(NL-1){1'b0}}, 1'b1} << pins));   // = tupR, for plane pins only
`endif
        for (k1 = 0; k1 < NL; k1 = k1 + 1) pact[k1] <= (k1 < pend);
        // seam trajectories: the push of row r (cycle after its dec) stores col(r) - col(r + 1) as a trit; row 127 stores 0.
        // S_DRN preloads {row 128 (0), row 127 (d127)}; a decode pushes the four rows of its group; steps of rows above the decode's
        // entry come from tsv (saved when an earlier decode of the group left the quarter)
        if (st == S_DRN) begin tsv3 <= 2'd0; tsv2 <= d127; end
        else if (dec) begin
            if (te3 == 2'd3) tsv3 <= stp3;
            if (te3[1])      tsv2 <= stp2;
            if (te3 != 2'd0) tsv1 <= stp1;
        end
        // tanc[k] is read (masked by k < pend) before seam k writes it: cleared at reset
        if (ini_s) for (k1 = 0; k1 < NL; k1 = k1 + 1) tanc[k1] <= 8'd0;
        else if (pa) for (k1 = 0; k1 < NL; k1 = k1 + 1) if (pins == k1) tanc[k1] <= bcol;   // bcol = row 0 of the new seam
        ini_t <= ini_d;
        pa     <= !ini_t && (bt_done || rdg);
        prep_d <= !ini_t && pa;
        xr     <= prep_d && dpL && !wrp;
        `ifdef LSK_C6
`ifdef CYC_C6D
        thfx   <= !ini_t && !pa && !prep_d && rotR[0] && !xr && (lkA || (lkC && deep)) && ar == 7'd1 && !wrp;
`else
`ifdef RSK
        thfx   <= !ini_t && !pa && !prep_d && rotR[0] && !xr && (lkA || rs) && ar == 7'd1 && !wrp;
`else
        thfx   <= !ini_t && !pa && !prep_d && rotR[0] && !xr && lkA && ar == 7'd1 && !wrp;
`endif
`endif
`else
        thfx   <= !ini_t && !pa && !prep_d && rotR[0] && !xr && lk && ar == 7'd1 && !wrp;
`endif   // s0n: the replayed slot-0 rotate (rotR at pa + 2)
`ifdef RSK
        if (rs4) thfx <= !ini_t && !pa && !prep_d && rotR[0] && !xr && ar==1;
`endif
        // decoded steps for the next tc update: in S_PREP those of row 0's entry being pushed (tdd[0]), else those of T[1]
        // (stable for >= 7 cycles before a rotate, and row 1's entry from the first S_PRE cycle on)
        for (k1 = 0; k1 < NL; k1 = k1 + 1)
            if (!pa        )             tsd[k1] <= prd[k1];
            else if (rdp)                tsd[k1] <= pr0[k1];   // redo: row 0
            else if (pins == k1)         tsd[k1] <= tdd[0];    // row 0 of plane pins is pushed at this edge
            else if (pins < k1)          tsd[k1] <= 2'd0;
            else                         tsd[k1] <= pr0[k1];
        hs[1] <= h1n;
        for (k1 = 2; k1 <= NL - 2; k1 = k1 + 1) hs[k1] <= tins(hs[k1 - 1], tc[k1], k1);
        // tc: next row's columns. S_PREP: row 0, then + step(T[0]) = row 1 (first S_PRE cycle, before any rotate); rotate: + step(T[1]); rows 128 / 129 wrap to rows 0 / 1
`ifdef SCE353_TRING
        if (ini_t) begin
            gx <= 5'd0;
`else
        if (ini_t) begin
            gsel <= 32'd1;
`endif
`ifdef RSK
            for (k1 = 0; k1 < NL; k1 = k1 + 1) begin `S3TC[k1] <= 8'd255; end
`else
            for (k1 = 0; k1 < NL; k1 = k1 + 1) begin `S3TC[k1] <= 8'd255; th[k1] <= 8'd255; end
`endif
`ifdef SCE353_TRING
        end else if (pa) begin
            gx <= 5'd0;
`else
        end else if (pa) begin
            gsel <= 32'd1;
`endif
            for (k1 = 0; k1 < NL; k1 = k1 + 1) begin
`ifdef RSK
`else
                th[k1] <= thl[8*k1 +: 8];
`endif
                `S3TC[k1] <= (k1 >= pend) ? 8'd255 : (pins == k1) ? bcol : tanc[k1];   // row 0; stepped to row 1 next cycle (row 0's entry is pushed at this edge)
            end
        end else if (prep_d) begin
            for (k1 = 0; k1 < NL; k1 = k1 + 1) if (k1 < pend) `S3TC[k1] <= tstep(tc[k1], tsd[k1]);
        end else if (rotR[0]) begin
`ifdef SCE353_TRING
            if (rsel[3]) gx <= gx + 5'd1;
`else
            if (rsel[3]) gsel <= {gsel[30:0], gsel[31]};
`endif
            for (k1 = 0; k1 < NL; k1 = k1 + 1) begin
`ifdef RSK
`else
                if (!xr) th[k1] <= thn[8*k1 +: 8];   // xr: th = thl is already row 1's (row 0's entry steps nothing)
`endif
                if (k1 < pend)
                    `S3TC[k1] <= a126 ? tanc[k1] : tstep(a127 ? tanc[k1] : tc[k1], tsd[k1]);
            end
        end else if (so[S_DRN] && `RDO) begin
`ifdef RSK
`else
            for (k1 = 0; k1 < NL; k1 = k1 + 1) th[k1] <= thS[k1];   // redo: th as the skip pass's pa found it
`endif
        end
`ifdef RSK
`else
        if (thfx) for (k1 = 0; k1 < NL; k1 = k1 + 1) th[k1] <= thn[8*k1 +: 8];   // SCE331 fix: reload row 2's thresholds (now settled); thfx never coincides with another th writer (TH HAZARD THFX CONFLICT)
`endif
    end
    // Mirror the rotation, correction and prepare flags one cycle early.
    // Lane 1 uses rs_th1 on pa and only updates its holding FF on other writes.
    wire a14_pa_d = !ini_t && (bt_done || rdg);
    wire a14_prep_d = !ini_t && pa;
    wire a14_rot_d = !inix[2] && rot_pre[0];
    wire a14_xr_d = prep_d && dpL && !wrp;
    wire a14_fix_d = !ini_t && !pa && !prep_d && rotR[0] && !xr && ar==1 &&
                     (rs4 || ((lkA || rs) && !wrp));
    wire a14_drn_d = !inix[0] && (so[S_ARG] || (so[S_DRN] && dn!=DN));
    wire a14_replay;
    wire a14_restore_d = !a14_pa_d && !a14_prep_d && !a14_rot_d && a14_drn_d && a14_replay;
    wire a14_common_d = ini_d || a14_fix_d ||
                         (!a14_pa_d && !a14_prep_d && a14_rot_d && !a14_xr_d) || a14_restore_d;
    wire a14_th0, a14_th1;
    logic q_a14_th0;
    always_ff @(posedge i_clk) q_a14_th0 <= a14_common_d || a14_pa_d;
    assign a14_th0 = q_a14_th0;
    logic q_a14_th1;
    always_ff @(posedge i_clk) q_a14_th1 <= a14_common_d;
    assign a14_th1 = q_a14_th1;
    genvar at;
    generate for (at=0; at<NL; at=at+1) begin : G_A14_TH
        wire en = (at==1) ? a14_th1 : a14_th0;
        always @(posedge i_clk) if (en) begin
            if (thfx) th_hold[at] <= thn[8*at +: 8];
            else if (ini_t) th_hold[at] <= 8'd255;
            else if (pa) th_hold[at] <= thl[8*at +: 8];
            else if (rotR[0]) th_hold[at] <= thn[8*at +: 8];
            else th_hold[at] <= thS[at];
        end
`ifdef A14_CHECK
        wire orig = thfx || ini_t || (pa ? at!=1 :
                    !prep_d && (rotR[0] ? !xr : so[S_DRN] && `RDO));
        always @(posedge i_clk) if (!ini_t && en !== orig)
            $fatal(1,"threshold enable %d",at);
`endif
    end endgenerate
    // ------------------------------------------------------------------ left-skip (Fable F3 V2)
    // A pass whose new seam stays at columns >= 98 (and off the last column) leaves M and the pointers of columns 0..95 unchanged
    // as long as M(i, 95) is unchanged in every row. Capture pass: {M(i,95), dir R, overflow bits of chunks 0..3} per row go to
    // banks 16..19 of the row's chunk-7 word. Skip pass: each row reads chunks 3..7 (chunk 3 is a dummy fire: pixel context and
    // the R candidate of column 95 from the new M(i-1, 96)), checks it against the checkpoint and restores msave / oacc from it.
    // A failed check or a seam left of column 98 sets rdo: the pass is redone in full from S_DRN.
    // previous seam on the last column (model 'lastcol'): the skip pass would redo, so do not speculate
`ifdef LSK_TQ
    // bcol_n == lastj without the bcol_n adder/select: bcol_n is cq0 - 1 (xL), cq0 + 6 (xR) or cq0 + ck of lane cp's one-hot
    // cB0[cp] (cq0 = 6 bq), and lastj = 6 ljq + ljr (registered once lastj settles), so every term is register-only
    reg  [4:0] ljq;  reg [5:0] ljro;  reg ljr0, ljr5;  integer kbh;
`ifdef R370_BHQ
    // SCE370 BHQ: r370_bh == {bq == ljq, bq == ljq + 1, bq + 1 == ljq} every cycle
    function [2:0] r370_bhf(input [4:0] b, input [4:0] l); r370_bhf = {b == l, b == l + 5'd1, b + 5'd1 == l}; endfunction
    reg  [2:0] r370_bh;
`ifdef R370_LJ6
    wire [4:0] r370_ljqn = r370_ljd6;   // SCE370 LJ6: registered lastj / 6 (no divider in the bq/ljq loop)
`ifdef SCE_DBG
    always @(posedge i_clk) if (^lastj !== 1'bx && r370_ljd6 !== lastj / 8'd6) $display("R370 MISMATCH lj6 %0d lastj %0d @%0t", r370_ljd6, lastj, $time);
`endif
`else
    wire [4:0] r370_ljqn = lastj / 8'd6;
`endif
    always @(posedge i_clk) begin
        r370_bh <= r370_bhf(bq, r370_ljqn);
        if (st == S_DRN && !`RDO && !(pfe && (dn == 4'd7 || dn == 4'd8))) r370_bh <= r370_bhf(bqF, r370_ljqn);
        if (st == S_BT && dec) r370_bh <= xL ? r370_bhf(bqm1, r370_ljqn) : xR ? r370_bhf(bqp1, r370_ljqn) : r370_bhf(bq, r370_ljqn);
        if (ini_s) r370_bh <= r370_bhf(5'd0, r370_ljqn);
    end
`ifdef SCE_DBG
    always @(posedge i_clk) if (^{bq, ljq} !== 1'bx && r370_bh !== r370_bhf(bq, ljq)) $display("R370 MISMATCH bhq %b bq %0d ljq %0d @%0t", r370_bh, bq, ljq, $time);
`endif
`endif
    always @(posedge i_clk) begin
        ljq <= lastj / 8'd6;   ljr0 <= (lastj % 8'd6) == 8'd0;   ljr5 <= (lastj % 8'd6) == 8'd5;
        for (kbh = 0; kbh < 6; kbh = kbh + 1) ljro[kbh] <= (lastj % 8'd6) == kbh;
    end
    reg    bhit;
    always @* begin
        bhit = 1'b0;
        for (kbh = 0; kbh < 6; kbh = kbh + 1) bhit = bhit | (bl[kbh] && |(cB0[kbh] & ljro));
`ifdef R370_BHQ
        bhit = (bhit && r370_bh[2]) || (xL && ljr5 && r370_bh[1]) || (xR && ljr0 && r370_bh[0]);   // SCE370 BHQ
`else
        bhit = (bhit && bq == ljq) || (xL && ljr5 && bq == ljq + 5'd1) || (xR && ljr0 && bq + 5'd1 == ljq);
`endif
    end
    wire   bclN   = bcl || (so[S_BT] && (bcol == lastj || (dec && bhit)));
`else
    wire   bclN   = bcl || (so[S_BT] && (bcol == lastj || (dec && bcol_n == lastj)));
`endif
    wire   lkN    = lk_n && !bclN;
    assign lkL    = bt_done && lkN;
    assign rdg    = so[S_DRN] && (dn == DN) && `RDO;
`ifdef RSK
    // The source column remains 72 in the write-back grid. A replay
    // restores thS and emits all ordinary chunks before the next BT.
    // BT always spans at least 32 groups. Capture the pass eligibility
    // in advance. The last sampled column can still veto it. A left
    // skip needs bq >= 20 (>= 12 in C6), excluded by the column guard.
    reg rs_ready, rs_slot;
    always @(posedge i_clk) rs_slot <= (p==11 || p==19);
    always @(posedge i_clk)
        rs_ready <= !ini_c && (rs_seed || rs) && !rs_bad &&
                    !pp_wrn && !pn1 && !rs_miss[1];
    wire rs_take = rs_ready && !rs_hi && !rs_zero;
    // rdg also asserts pa but clears both skip flags.
    wire a14_ths;
    logic q_a14_ths;
    always_ff @(posedge i_clk) q_a14_ths <= !ini_t && !ini_c && bt_done && (lkN || rs_take);
    assign a14_ths = q_a14_ths;
`ifdef A14_CHECK
    always @(posedge i_clk) if (!ini_c && a14_ths !== (pa && (lk || rs)))
        $fatal(1,"threshold backup enable");
`endif
`ifdef RSK
    // Compare yv a cycle in advance. If the last winner replaced sbm,
    // use ylt_y (against that winner) instead of the stale ylt_s.
    // Chunk 3 initializes each suffix, including after replay.
    reg rs_bypass;
    wire rs_min_load = rs_seed && gm && yck>=3 && (yck==3 || (rs_bypass ? ylt_y : ylt_s));
    always @(posedge i_clk) rs_bypass <= rs_min_load;
    wire a14_sbe;
`ifdef SCE_DBG
    always @(posedge i_clk) if (!ini_c && rs_seed && gm && yck>3 &&
        rs_min_load !== (ycv<sbm)) $fatal(1,"suffix min mismatch k=%d",yck);
`endif
`endif
    assign rs_cap = rs_seed && push && s3l && s3row!=0;
    assign rs_grant = rs_have && ((img_rd && rd_k==7) || (!img_rd && dp_wr && wra[2:0]==7) || so[S_DRN] || so[S_ARG]);
    reg rs_test;
    wire [14:0] rs_left = nR95;
    wire rs_fail = rs_test && (ckR[31:30]==1 ? rs_left!={5'd0,ckR[29:20]} :
                              ckR[31:30]==2 ? rs_left<={5'd0,ckR[29:20]} :
                                                 rs_left<{5'd0,ckR[29:20]});
    always @(posedge i_clk) begin
        if (rs && rdv_d && rdk_d==3) rs_plast <= w_img==176 ? iqr[63:56] : iqr[191:184];
        rs_test <= !ini_c && rs && s1v && s1k==2;
        if (ini_c) begin
            rs_have<=0; rs_bad<=0; rs_hi<=0; rs_zero<=0;
        end else begin
            if (rs_cap) rs_have <= 1; else if (rs_grant) rs_have <= 0;
            if (rs_seed && push && s3k==3 && s3row!=0 && |bs2[0][14:10]) rs_bad <= 1;
            if (rs_cap && rs_have && !rs_grant) rs_bad <= 1;
            if (so[S_BT]) begin
                if (bcol>=56) rs_hi<=1;
                if (bcol==0) rs_zero<=1;
            end
            if (so[S_DRN]) begin rs_hi<=0; rs_zero<=0; end
            if (rs && so[S_DP] && !pa && (`S3TP==0 || `S3TP>=56)) rs_bad<=1;
            if (bt_done) begin
                rs_bad <= 0;
                rs_have <= 0;
            end else if (rdg) begin
                rs_have <= 0;
            end
        end
    end
`endif
`ifdef LSK_CUTA
    // cut (a): pass 4 (write-back) seeds the checkpoint. Its chunk-7 image read carries real pixels in lanes 16..19 (width 188),
    // so it cannot be stolen; instead the next row's tail write lends banks 16..19 (cols 184..187, past width 184, garbage)
    // to the pending checkpoint row ckrw (the DP lags the read by one row); the last row goes out in S_DRN as usual.
    assign ckg    = ckhv && ((!wrp && img_rd && `R370K7) || so[S_DRN]);
`ifdef CYC_A   // SCE342 (a): in pass 16 the tail read (banks 0..7 only) carries the checkpoint instead of the deferred tail write
`ifdef RSK
    assign ckt = rs_grant || (wrp && ckhv && ((dp_wr && !img_rd && (wra[2:0] == 3'd7)) || (pm && img_rd && `R370K7)));
`else
    assign ckt    = wrp && ckhv && ((dp_wr && !img_rd && (wra[2:0] == 3'd7)) || (pm && img_rd && `R370K7));
`endif
`else
    assign ckt    = wrp && ckhv && dp_wr && !img_rd && (wra[2:0] == 3'd7);
`endif
`else
    assign ckg    = ckhv && ((img_rd && `R370K7) || so[S_DRN]);
    assign ckt    = 1'b0;
`endif
`ifdef RSK
    assign ckmask = (ckv || rs_seed) && dp_wr && !img_rd && wra[2:0]==7;
`else
    assign ckmask = ckv && dp_wr && !img_rd && (wra[2:0] == 3'd7);
`endif
    assign ckw    = {bs2[23], dirr[47:46] == 2'd2, oaccm[27:24], oaccm[19:16], oaccm[11:8], oaccm[3:0]};
`ifdef LSK_CUTB   // cut (b): pass 22 (width 168) seeds the checkpoint through its dummy chunk-7 read (lanes 16..19 = cols 184..187), pass 23 may skip
    wire   lkwin  = ((pp_w >= 8'd172) && (pp_w <= 8'd184)) || (p == 6'd22);   // p = upcoming pass - 1 at bt_done
    wire   ckwin  = ((pp_w >= 8'd172) && (pp_w <= 8'd184)) || (p == 6'd21);
`else
    wire   lkwin  = (pp_w >= 8'd172) && (pp_w <= 8'd184);
    wire   ckwin  = lkwin;
`endif
`ifdef CYC_C6D
    reg prefix_chunk;
    always @(posedge i_clk) prefix_chunk <= bkp[3] == (c6m ? cutchunk : 3'd3);
`endif
`ifdef R370_FB_R95
    // SCE371 FB_R95 (GPT fb200 release): independent 4/5/6-bit slices of nR95 vs ckR[31:17]; the highest unequal slice orders the words
    wire r370_r95elo = nR95[3:0] == ckR[20:17], r370_r95emi = nR95[8:4] == ckR[25:21], r370_r95ehi = nR95[14:9] == ckR[31:26];
    wire r370_r95llo = nR95[3:0] <  ckR[20:17], r370_r95lmi = nR95[8:4] <  ckR[25:21], r370_r95lhi = nR95[14:9] <  ckR[31:26];
    wire r370_r95lt  = (r370_r95llo & r370_r95emi & r370_r95ehi) | (r370_r95lmi & r370_r95ehi) | r370_r95lhi;
    wire r370_r95ne  = ~(r370_r95elo & r370_r95emi & r370_r95ehi);
`ifdef SCE_DBG
    always @(posedge i_clk) if (^{nR95, ckR[31:17]} !== 1'bx && {r370_r95lt, r370_r95ne} !== {nR95 < ckR[31:17], nR95 != ckR[31:17]})
        $display("R370 MISMATCH r95 lt %b ne %b nR95 %0d ck %0d @%0t", r370_r95lt, r370_r95ne, nR95, ckR[31:17], $time);
`endif
`endif
    // When the next state is DRN, rdoT cannot set and rdg is low.
    assign a14_replay = !ini_c && (`RDO || rs_fail ||
        (dmC && (ckR[16] ? r370_r95ne : r370_r95lt)));
    wire a14_ckrow = (og_k3 && (ckpe || (wrp && ckv))) || c6cap || rs_cap;
    always @(posedge i_clk) if (a14_ckrow) ckrw <= s3row;
    integer k9;
    always @(posedge i_clk) begin
        // data (no reset)
        if (og_ck_en) ckR <= (og_read7 || (rs && og_read3)) ? iqr[159:128] : pqr;
        if (og_read7) ckRr <= rdr_d;
`ifdef LSK_C6
        else if (c6q3) ckRr <= c6r - 7'd1;
`endif
        if (og_nr_en) begin
            if (rs && og_s12)
                nR95 <= (({11{rs_shift[1]}} & {|sL_r[23][14:10],sL_r[23][9:0]}) |
                     ({11{rs_shift[2]}} & {|sL_r[22][14:10],sL_r[22][9:0]}) |
                     ({11{rs_shift[3]}} & {|sL_r[21][14:10],sL_r[21][9:0]})) +
                    {7'd0,({8{rs_shift[1]}} & cuA[23]) | ({8{rs_shift[2]}} & cuA[22]) | ({8{rs_shift[3]}} & cuA[21])};
            else if (og_seed3) nR95 <= {3'd0,dirr[1:0],bs2[0][9:0]};
            else nR95 <= sR_r[23] + {7'd0, cuA[23]};
        end
`ifdef RSK
        if (a14_ths) for (k9 = 0; k9 < NL; k9 = k9 + 1) thS[k9] <= th[k9];
`else
        if (pa && lk) for (k9 = 0; k9 < NL; k9 = k9 + 1) thS[k9] <= th[k9];
`endif
        if (a14_sbe) begin
            if (ini_c) begin sbi <= 0; sbk <= 0; sbc <= 0; sbd <= 0; end
            else if (rs_min_load || upd) begin
                sbi <= yci; sbk <= yck; sbc <= ycc; sbd <= ycd;
            end else begin
                sbi <= im; sbk <= km; sbc <= cmn; sbd <= dm;
            end
        end
        if (ini_c) begin
`ifdef LSK_WRP
            hw <= 1'b0; hwD <= 1'b0; dmW <= 1'b0;
`endif
            `ifdef LSK_C6
            c6m <= 1'b0; c6pe <= 1'b0; hv6 <= 1'b0; ck6v <= 1'b0; c6lost <= 1'b0; bqlo6 <= 1'b0;
`endif
            lk_n <= 1'b0; dmQ <= 1'b0; dmA <= 1'b0; dmS <= 1'b0; dmC <= 1'b0; dmM <= 1'b0;
            ckhv <= 1'b0; ckv <= 1'b0; ckc <= 1'b0; ckbad <= 1'b0; rdo <= 1'b0; rdp <= 1'b0;
            hl <= 1'b0; hlD <= 1'b0; bqmin <= 5'd31; bcl <= 1'b0;
`ifdef RDO_THR
            rdn <= 2'd0;
`endif
`ifdef LSK_TQ
            bqlo <= 1'b0; rdoT <= 1'b0; rdoM <= 1'b0;
`endif
        end else begin
`ifdef LSK_WRP
            dmQ <= fv && `DMK(fk) && (frw != 7'd0);   dmA <= dmQ;   dmS <= dmA;   dmM <= dmC;
`ifdef R_DM
            dmRq <= frw;   dmRa <= dmRq;   dmRs <= dmRa;
`else
            dmRq <= frw;   dmRa <= dmRq;   dmRs <= dmRa;   if (dmS) dmRw <= dmRs;
`endif
            // compare when ckR holds the same row's checkpoint word (fixed timing without write stalls)
`ifdef R_DM
            if (dmS) dmRw <= s1row;
`ifdef CYC_C6D
            dmC <= !pa && ((lkC && deep && dmS) || ((dmS || dmW) && (((rdv_d && rdk_d == 3'd7) ? rdr_d : ckRr) == (dmS ? s1row : dmRw))));
            dmW <= !pa && !(lkC && deep) && (dmS || dmW) && (((rdv_d && rdk_d == 3'd7) ? rdr_d : ckRr) != (dmS ? s1row : dmRw));
`else
            dmC <= !pa && (dmS || dmW) && (((rdv_d && rdk_d == 3'd7) ? rdr_d : ckRr) == (dmS ? s1row : dmRw));
            dmW <= !pa && (dmS || dmW) && (((rdv_d && rdk_d == 3'd7) ? rdr_d : ckRr) != (dmS ? s1row : dmRw));
`endif
`else
`ifdef CYC_C6D
            dmC <= !pa && ((lkC && deep && dmS) || ((dmS || dmW) && (((rdv_d && rdk_d == 3'd7) ? rdr_d : ckRr) == (dmS ? dmRs : dmRw))));
            dmW <= !pa && !(lkC && deep) && (dmS || dmW) && (((rdv_d && rdk_d == 3'd7) ? rdr_d : ckRr) != (dmS ? dmRs : dmRw));
`else
            dmC <= !pa && (dmS || dmW) && (((rdv_d && rdk_d == 3'd7) ? rdr_d : ckRr) == (dmS ? dmRs : dmRw));
            dmW <= !pa && (dmS || dmW) && (((rdv_d && rdk_d == 3'd7) ? rdr_d : ckRr) != (dmS ? dmRs : dmRw));
`endif
`endif
`else
            dmQ <= fv && lk && (fk == 3'd3);   dmA <= dmQ;   dmS <= dmA;   dmC <= dmS;   dmM <= dmC;
`endif
            rdp <= rdg;
`ifdef RDO_THR
            if (rdg && !rdp && !rdn[1]) rdn <= rdn + 2'd1;   // SCE354 redo throttle: count redos (2-bit saturating at 2)
`endif
`ifdef LSK_WRP
`define LKW (pp_wrn ? !(hw || hwD) : 1'b1)
            if (!wrp && so[S_DP] && !pa && tc[pins] < 8'd97) hwD <= 1'b1;   // wrp skip: the group's pending seams stay at cols >= 97
`ifdef LSK_FORCE_WRP_MISS
            if (dmC && wrp && dmRw == 7'd64) rdo <= 1'b1;
`endif
`else
`define LKW !pp_wrn
`endif
`ifdef LSK_TQ
            `ifdef LSK_C6
`ifdef RDO_THR
`ifdef CYC_C6D
            lk_n <= !rdn[1] && ((ckv && `LKW && lkwin && !(hl || hlD) && !bqlo && !pn1) || (ck6v && !pp_wrn && cw6 && !(hl || hlD) && !(deep ? low71 : bqlo6) && !pn1));   // SCE354: no speculation after 2 redos
`else
            lk_n <= !rdn[1] && ((ckv && `LKW && lkwin && !(hl || hlD) && !bqlo && !pn1) || (ck6v && !pp_wrn && cw6 && !(hl || hlD) && !bqlo6 && !pn1));   // SCE354: no speculation after 2 redos
`endif
`else
`ifdef CYC_C6D
            lk_n <= (ckv && `LKW && lkwin && !(hl || hlD) && !bqlo && !pn1) || (ck6v && !pp_wrn && cw6 && !(hl || hlD) && !(deep ? low71 : bqlo6) && !pn1);
`else
            lk_n <= (ckv && `LKW && lkwin && !(hl || hlD) && !bqlo && !pn1) || (ck6v && !pp_wrn && cw6 && !(hl || hlD) && !bqlo6 && !pn1);
`endif
`endif
            if (so[S_DRN]) bqlo6 <= 1'b0; else if (so[S_BT] && bq < 5'd11) bqlo6 <= 1'b1;   // C6: some quarter < 11 (col < 66)
`else
            lk_n <= ckv && `LKW && lkwin && !(hl || hlD) && !bqlo && !pn1;   // SCE331: hlD = this pass's older-hole flag (as LKW's hwD)
`endif
            if (so[S_DRN]) bqlo <= 1'b0; else if (so[S_BT] && (!bq[4] || !(bq[3] | bq[2]))) bqlo <= 1'b1;   // some bq < 20
`else
            lk_n <= ckv && `LKW && lkwin && !hl && (bqmin >= 5'd20) && !pn1;
            if (so[S_DRN]) bqmin <= 5'd31; else if (so[S_BT] && bq < bqmin) bqmin <= bq;
`endif
            if (so[S_DRN]) bcl <= 1'b0; else bcl <= bclN;
            // checkpoint capture (non-skip capture pass) / write-out
            if (push && s3k == 3'd3 && ckpe) ckhv <= 1'b1; else if (ckg || ckt) ckhv <= 1'b0;
            // V2: a write-back pass verifies the checkpoint row by row
            if (wrp && ckv && push && s3k == 3'd3 && s3row != 7'd0) ckc <= 1'b1; else if (ckc && ckRr == ckrw) ckc <= 1'b0;
            if (ckc && ckRr == ckrw && ckq != ckR) ckbad <= 1'b1;
`ifdef RSK
            if (bt_done && pp_wrn && !lkN && !rs_hi && rs_slot) ckv <= 0;
            else if (so[S_ARG]) ckv <= rs ? 1'b0 : ckpe ? 1'b1 : lk ? ckv : (wrp && ckv) ? !ckbad : 1'b0;
`else
            if (so[S_ARG]) ckv <= ckpe ? 1'b1 : lk ? ckv : (wrp && ckv) ? !ckbad : 1'b0;
`endif
`ifdef LSK_C6
            else if (bt_done && cs6) ckv <= 1'b0;   // the seed pass is not a regime-A V2 pass (its capture uses ckq)
            if (so[S_ARG]) ck6v <= c6pe ? !c6lost : lk ? ck6v : 1'b0;
            hv6 <= c6cap ? 1'b1 : c6w ? 1'b0 : hv6;
            if (bt_done) c6lost <= 1'b0; else if (c6cap && hv6 && !c6w) c6lost <= 1'b1;
`endif
            // speculation checks
`ifdef LSK_TQ   // the two set conditions land in pulse flops; RDO = rdo | rdoT | rdoM is the old flop, cycle for cycle
            `ifdef LSK_C6
`ifdef RSK
            rdoT <= (rs && so[S_DP] && !pa && (`S3TP==0 || `S3TP>=56)) || lk && so[S_DP] && !pa && ((lkC ? `S3TP < 8'd50 : `S3TP < 8'd98) || `S3TP == lj1) && !rdg;
`else
            rdoT <= lk && so[S_DP] && !pa && ((lkC ? `S3TP < 8'd50 : `S3TP < 8'd98) || `S3TP == lj1) && !rdg;
`endif
`else
            rdoT <= lk && so[S_DP] && !pa && (`S3TP < 8'd98 || `S3TP == lj1) && !rdg;
`endif
`ifdef R370_FB_R95
`ifdef RSK
            rdoM <= rs_fail || dmC && !rdg && (ckR[16] ? r370_r95ne : r370_r95lt);   // SCE371 FB_R95 (GPT fb200 release)
`else
            rdoM <= dmC && !rdg && (ckR[16] ? r370_r95ne : r370_r95lt);   // SCE371 FB_R95 (GPT fb200 release)
`endif
`else
            rdoM <= dmC && (ckR[16] ? (nR95 != ckR[31:17]) : (nR95 < ckR[31:17])) && !rdg;
`endif
`ifdef CYC_C6D
            if (rdoT || rdoM || (pa && lkC && deep && low71)) rdo <= 1'b1;
`else
            if (rdoT || rdoM) rdo <= 1'b1;
`endif
            lj1 <= lastj + 8'd1;
`else
            if (lk && so[S_DP] && !pa && (tc[pins] < 8'd98 || tc[pins] == lastj + 8'd1)) rdo <= 1'b1;
            if (dmC && (ckR[16] ? (nR95 != ckR[31:17]) : (nR95 < ckR[31:17]))) rdo <= 1'b1;
`endif
`ifdef LSK_HL4   // hold rule of the replay (lsk.py: older pending holes not in stored cols 0..3) instead of cols 0..95
            if (!wrp && so[S_DP] && !pa && tc[pins] < 8'd4) hlD <= 1'b1;
`else
            if (!wrp && so[S_DP] && !pa && tc[pins] < 8'd96) hlD <= 1'b1;
`endif
            if (bt_done) begin
`ifdef LSK_C6
                c6m <= cw6 || cs6;   c6pe <= cs6 && !pn1;
`endif
`ifdef LSK_CUTA   // cut (a): seed the checkpoint in pass 4 (p == 3 here), so pass 5 (width 184) can skip
`ifdef LSK_V3   // V3: the pass-16 write-back (p == 15 here) also seeds via the lent tail write, so pass 17 can skip
`ifdef RSK
`else
                ckpe <= !lkN && !pn1 && (pp_wrn ? (p == 6'd3 || p == 6'd15) : ckwin);
`endif
`else
                ckpe <= !lkN && !pn1 && (pp_wrn ? (p == 6'd3) : ckwin);
`endif
`else
                ckpe <= !lkN && !pp_wrn && ckwin && !pn1;
`endif
                hl <= wrp ? 1'b0 : (hl | hlD);   hlD <= 1'b0;
`ifdef LSK_WRP
                hw <= wrp ? 1'b0 : (hw | hwD);   hwD <= 1'b0;
`endif
                ckbad <= 1'b0;
            end else if (rdg) begin
`ifdef LSK_C6
`ifdef RSK
                rdo <= 1'b0;
`else
                lk <= 1'b0; rdo <= 1'b0; ckpe <= !lkC; lkA <= 1'b0; lkC <= 1'b0;
`endif
`else
                lk <= 1'b0; rdo <= 1'b0; ckpe <= 1'b1;
`endif
            end
        end
    end
`ifdef LSK_C6
`ifdef CYC_C6D
    always @(posedge i_clk) begin
        if (ini_c) deep <= 1'b0;
        else if (bt_done && cs6) deep <= !bqlo6;
        if (so[S_DRN]) low71 <= 1'b0;
        else if (so[S_BT] && bq < 5'd13) low71 <= 1'b1;
    end
    `ifdef SCE_DBG
    always @(posedge i_clk) if (lkC && deep && !low71 && so[S_DP] && !pa && `S3TP < 8'd74)
        $display("RESEARCH BOUND FAIL %0d",`S3TP);
    `endif
    assign c6cap = c6pe && push && (s3k == cutchunk);           // seed pass: row s3row's checkpoint is complete at s3 of chunk 1
`else
    assign c6cap = c6pe && s3v && (s3k == 3'd1);           // seed pass: row s3row's checkpoint is complete at s3 of chunk 1
`endif
    `ifdef CYC_B
    assign c6w   = hv6 && !pwr && !btp;                       // (merge: never during the S_DRN BT prefetch)
`else
    assign c6w   = hv6 && !pwr && !bt;
`endif
    //                        // seed pass: free pointer cycle writes it
    assign c6rd  = lkC && (pa || c6y);                        // skip pass: read row c6r's word (pa: row 1; dummy s3: next row)
`ifdef CYC_C6D
    `ifdef SCE_DBG
    always @(posedge i_clk) if (lkC && dmC && ckRr !== dmRw)
        $display("RESEARCH TAG FAIL %0d %0d",ckRr,dmRw);
    `endif
`endif
    assign c6a   = hv6 ? ckrw : c6r;
    always @(posedge i_clk) begin
        cw6 <= (pp_w >= 8'd160) && (pp_w <= 8'd164);           // next pass stores 164 / 160 (C6 window)
        cs6 <= pp_wrn && (pp_w >= 8'd164) && (pp_w <= 8'd168); // next pass writes back into 164 / 160 (seed)
        c6x <= lkC && dmS;   c6y <= c6x;                      // dummy at s2 / s3 (no pointer write in that cycle)
        c6q1 <= c6rd;   c6q2 <= c6q1;   c6q3 <= c6q2;          // read issued / SRAM / pq / pqr
        if (ini_c) c6r <= 7'd0; else if (bt_done) c6r <= 7'd1; else if (c6rd) c6r <= c6r + 7'd1;
    end
`ifdef SCE_DBG
    always @(posedge i_clk) if (!ini_c) begin
        if (c6rd && pwr) $display("C6 PTR CONFLICT @%0t", $time);
        if (c6rd && hv6) $display("C6 RD WHILE HV @%0t", $time);
        if (c6cap && hv6 && !c6w) $display("C6 CK LOST row %0d @%0t", ckrw, $time);
        if (bt && hv6) $display("C6 HV IN BT @%0t", $time);
`ifdef CYC_C6D
        if (lkL && cw6) $display("C6 deep=%b",deep);
`endif
        if (lkL && cw6) $display("C6 skip p=%0d w=%0d @%0t", p, pp_w, $time);
`ifdef CYC_C6D
        if (c6q3 && dmS && (!deep || (c6r - 7'd1) !== s1row)) $display("C6 CK LATE @%0t", $time);
`else
        if (c6q3 && dmS) $display("C6 CK LATE @%0t", $time);
`endif
    end
`endif
`endif
`ifdef SCE_DBG
    always @(posedge i_clk) begin
        if (s3v && s3k == 3'd3 && ckpe && ckg) $display("LSK CK RACE @%0t", $time);
        if (wrp && ckhv && !ckt && s3v && s3k == 3'd3) $display("LSK CK LOST row %0d @%0t", ckrw, $time);   // a new capture before the old one went out
        if (lkL) $display("LSK skip p=%0d w=%0d @%0t", p, pp_w, $time);
`ifdef LSK_TQ
        if (dec && bhit != (bcol_n == lastj)) $display("LSK BHIT MISMATCH bcol_n=%0d lastj=%0d @%0t", bcol_n, lastj, $time);
        if (skt && |tpP) $display("LSK SKT TPP @%0t", $time);
`ifdef LSK_WRP
        if (skt1 && |tpP[48:42]) $display("LSK SKT TPP @%0t", $time);
`endif
`endif
        if (rdg) $display("LSK REDO p=%0d wrp=%0d @%0t", p, wrp, $time);
`ifdef LSK_WRP
        if (lkL && pp_wrn) $display("LSK WRP skip p=%0d w=%0d @%0t", p, pp_w, $time);
        if (lk && wrp && so[S_DP] && !pa && (tc[0] < 8'd97 || tc[1] < 8'd97 || tc[2] < 8'd97 || tc[3] < 8'd97 || th[0] < 8'd97))
            $display("LSK WRP HOLE tc %0d %0d %0d %0d th0 %0d @%0t", tc[0], tc[1], tc[2], tc[3], th[0], $time);
        if (dmS && dmW) $display("LSK DM OVERRUN row %0d @%0t", dmRs, $time);
`ifdef R_DM
        if (dmS && s1row != dmRs) $display("DMR MISMATCH %0d %0d @%0t", s1row, dmRs, $time);
`endif
        if (dmW && !wrp) $display("LSK DM LATE row %0d @%0t", dmRw, $time);   // only write stalls may delay the witness
        if (dmW && rdv_d && rdk_d == 3'd7 && rdr_d > dmRw) $display("LSK DM SKIPPED row %0d @%0t", dmRw, $time);
`endif
        if (ckc && ckRr == ckrw && ckq != ckR) $display("LSK CKBAD row %0d @%0t", ckrw, $time);
        if (dmC && (ckR[16] ? (nR95 != ckR[31:17]) : (nR95 < ckR[31:17]))) $display("LSK MISS row %0d @%0t", ckRr, $time);
    end
`endif

`ifdef SCE_DBG
    // the threshold pipeline must have settled from tc when th loads it at a rotate
    reg [8*NL-1:0] thref; integer tq0;
    always @* begin thref = {8*NL{1'b1}}; for (tq0 = 0; tq0 < NL; tq0 = tq0 + 1) thref = tins(thref, tc[tq0], tq0); end
`ifdef CYC_C6D
    always @(posedge i_clk) if (!ini_t && rotR[0] && !pa && !prep_d && !xr && !((lkA || (lkC && deep)) && ar == 7'd1 && !wrp) && thn != thref) $display("TH HAZARD ar %0d @%0t", ar, $time);   // SCE331: lk && ar 1 is reloaded by thfx
`else
    always @(posedge i_clk) if (!ini_t && rotR[0] && !pa && !prep_d && !xr && !(`DMK(3'd3) && ar == 7'd1 && !wrp) && thn != thref) $display("TH HAZARD ar %0d @%0t", ar, $time);   // SCE331: lk && ar 1 is reloaded by thfx
`endif
    reg [8*NL-1:0] thref_d;  always @(posedge i_clk) thref_d <= thref;   // thfx reloads what th should have taken at the rotate (tc has stepped since)
    always @(posedge i_clk) if (thfx && thn != thref_d) $display("TH HAZARD thfx still unsettled @%0t", $time);
    always @(posedge i_clk) if (thfx && th_w) $display("TH HAZARD THFX CONFLICT @%0t", $time);
    reg [8*NL-1:0] thcur; integer tq1;
    always @* for (tq1 = 0; tq1 < NL; tq1 = tq1 + 1) thcur[8*tq1 +: 8] = th[tq1];
    always @(posedge i_clk) if (xr && thcur != thref) $display("XR TH HAZARD @%0t", $time);
`endif

`ifdef SCE_DBG
    // M loop check: every read must see the previous row's chunk k at the tap (and chunk k+1 next to it); the line carries row/chunk tags.
    // Argmin check: every row-127 chunk has been reduced (and none is still in flight) when S_DRN registers the result.
    reg [6:0] lrow [0:7]; reg [2:0] lchk [0:7]; integer mk, tp, ntp, tlk;
    reg [41:0] tpR;   // logical one-hot tap (the tpP before the slot mapping)
    always @(posedge i_clk) for (mk = 0; mk < 42; mk = mk + 1) tpR[mk] <= (frw != 7'd1) && (tap_n == mk % 6 + 2);
    // shadow shift line: mwn must equal the tpR-selected entries of a plain 8-entry shift register
    reg [MW-1:0] shd [0:191]; reg [MW-1:0] shx; integer sk, sj;
    always @(posedge i_clk) if (push) begin
        for (sk = 191; sk >= 24; sk = sk - 1) shd[sk] <= shd[sk - 24];
        for (sk = 0; sk < 24; sk = sk + 1) shd[sk] <= bs2[sk];
    end
    always @(posedge i_clk) if (q0v && adv && !lk) begin   // fl3: mwr samples mwn at adv; entry nC - 5 (lane 24: nC - 6), 0 in row 1
        for (sk = 0; sk < 25; sk = sk + 1) begin
            shx = (q0row == 7'd1) ? {MW{1'b0}} : (sk < 24 ? shd[24*(nC - 5) + sk] : shd[24*(nC - 6)]);
            if (shx !== mwn[sk]) $display("M LATCH MISMATCH lane %0d @%0t", sk, $time);
        end
    end
    reg [14:0] bs2_d [0:23];
    always @(posedge i_clk) for (mk = 0; mk < 24; mk = mk + 1) bs2_d[mk] <= bs2[mk];
    always @(posedge i_clk) begin
        if (push) begin
            for (mk = 7; mk > 0; mk = mk - 1) begin lrow[mk] <= lrow[mk - 1]; lchk[mk] <= lchk[mk - 1]; end
            lrow[0] <= s3row; lchk[0] <= s3k;
        end
        tp = 0; ntp = 0;
        for (mk = 0; mk < 6; mk = mk + 1) begin if (tpR[mk]) tp = tp | (mk + 2); if (tpR[36 + mk]) ntp = ntp | (mk + 1); end
        tp = nC - 5;
        if (q0v && adv && !lk && q0row >= 7'd2 && (!(qav && s1v && s2v && s3v) || lrow[tp] != q0row - 7'd1 || lchk[tp] != q0k ||
            (q0k < lastk && (lrow[tp - 1] != q0row - 7'd1 || lchk[tp - 1] != q0k + 3'd1))))
            $display("M HAZARD row %0d chunk %0d @%0t", q0row, q0k, $time);
`ifdef LSK_WRP
        // lk: entry tL = lastk - 4 - in flight holds the previous row's chunk q0k, lane 24 = chunk q0k + 1 (entry tL - 1, or bs2 at s3)
        if (q0v && lk && q0row >= 7'd2) begin
`ifdef LSK_C6
`ifdef CYC_C6D
            tlk = lastk - (lkC ? (deep ? 3 : 2) : 4) - qav - s1v - s2v - s3v;
`else
            tlk = lastk - (lkC ? 2 : 4) - qav - s1v - s2v - s3v;
`endif
            if (!wrp && !lkC && tlk != 0) $display("LSK M TAP %0d non-wrp @%0t", tlk, $time);
`else
            tlk = lastk - 4 - qav - s1v - s2v - s3v;
            if (!wrp && tlk != 0) $display("LSK M TAP %0d non-wrp @%0t", tlk, $time);
`endif
            if (tlk < 0 || lrow[tlk] != q0row - 7'd1 || lchk[tlk] != q0k || (tlk == 0) != skt || (tlk == 1) != skt1 ||
                (q0k < lastk && (tlk == 0 ? (!s3v || s3row != q0row - 7'd1 || s3k != q0k + 3'd1) : (lrow[tlk - 1] != q0row - 7'd1 || lchk[tlk - 1] != q0k + 3'd1))))
                $display("LSK M HAZARD tap %0d row %0d chunk %0d @%0t", tlk, q0row, q0k, $time);
            for (sk = 0; sk < 24; sk = sk + 1) if (mwn[sk] !== shd[24*tlk + sk]) $display("LSK M MISMATCH lane %0d tap %0d @%0t", sk, tlk, $time);
            if (q0k < lastk && mwn[24] !== (tlk == 0 ? bs2[0] : shd[24*(tlk - 1)])) $display("LSK M MISMATCH lane 24 tap %0d @%0t", tlk, $time);
        end
        // dummy chunk 3 (dmQ = its q0 slot): lane 24 = previous row's chunk 4, at s3 (bs2) or entry lastk - 4 - in flight
        if (dmQ && q0row >= 7'd2) begin   // row 1 reads the boundary row 0
`ifdef LSK_C6
`ifdef CYC_C6D
            tlk = lastk - (lkC ? (deep ? 3 : 2) : 4) - qav - s1v - s2v - s3v;
            if (tlk < 0 ? (!s3v || s3row != q0row - 7'd1 || s3k != (lkC ? aftercut : 3'd4) || mwn[24] !== bs2[0])
                        : (lrow[tlk] != q0row - 7'd1 || lchk[tlk] != (lkC ? aftercut : 3'd4) || mwn[24] !== shd[24*tlk]))
`else
            tlk = lastk - (lkC ? 2 : 4) - qav - s1v - s2v - s3v;
            if (tlk < 0 ? (!s3v || s3row != q0row - 7'd1 || s3k != (lkC ? 3'd2 : 3'd4) || mwn[24] !== bs2[0])
                        : (lrow[tlk] != q0row - 7'd1 || lchk[tlk] != (lkC ? 3'd2 : 3'd4) || mwn[24] !== shd[24*tlk]))
`endif
                $display("LSK M DUMMY tap %0d row %0d @%0t", tlk, q0row, $time);
            if (!wrp && !lkC && tlk >= 0) $display("LSK M DUMMY TAP %0d non-wrp @%0t", tlk, $time);
`else
            tlk = lastk - 4 - qav - s1v - s2v - s3v;
            if (tlk < 0 ? (!s3v || s3row != q0row - 7'd1 || s3k != 3'd4 || mwn[24] !== bs2[0])
                        : (lrow[tlk] != q0row - 7'd1 || lchk[tlk] != 3'd4 || mwn[24] !== shd[24*tlk]))
                $display("LSK M DUMMY tap %0d row %0d @%0t", tlk, q0row, $time);
            if (!wrp && tlk >= 0) $display("LSK M DUMMY TAP %0d non-wrp @%0t", tlk, $time);
`endif
        end
`endif
        // bm / c0l must be final in DN (both registered from the last update one cycle earlier)
        if (st == S_DRN && dn >= DN && (bvp != 4'd0 || gm || q0v || qav || s1v || s2v || s3v)) $display("M HAZARD argmin @%0t", $time);
        if (late_v && (ML[0] != bs2_d[0] || ML[23] != bs2_d[23])) $display("M HAZARD v1 @%0t", $time);
    end
    integer nbot;
    always @(posedge i_clk) begin
        if (ini_c || bt_done || rdg) nbot = 0;   // (row 127 streams in during S_IN in the input pass)
        if (gm) nbot = nbot + 1;
        if (st == S_DRN && dn == DN && !lk && nbot != nC) $display("M HAZARD argmin count %0d @%0t", nbot, $time);
    end
    integer dq;
    always @(posedge i_clk) begin
        if (push && s3row == 7'd1 && p == 6'd0) begin
            $write("M1K%0d", s3k); for (dq = 0; dq < 24; dq = dq + 1) $write(" %0d/%0d", bs2[dq], dirr[2*dq +: 2]); $write("\n");
        end
    end
`endif
`ifdef SCE_DBG
    // pointer shadow: every lane-pair direction the stage-3 composite sees equals what the s3 write stored for that row / column
    reg [1:0] psd [0:128*192-1]; reg [4:0] qsd; integer shc, shl, shn; initial shn = 0;
    always @(posedge i_clk) begin
        qsd <= qs1;
        if (pwr && shn < 2 && s3row > 120) $display("PWR row %0d k %0d dirr %h @%0t", s3row, s3k, dirr, $time);
        if (pwr) for (shl = 0; shl < 24; shl = shl + 1) psd[s3row*192 + 24*s3k + shl] = dirr[2*shl +: 2];
        if (bt && tv2 && shn < 30) for (shc = 0; shc < 4; shc = shc + 1) if (enj[shc]) for (shl = 0; shl < 6; shl = shl + 1)
            if ({rRj[shc][shl], rLj[shc][shl]} !== psd[(4*tg2 + 1 + shc)*192 + 6*qsd + shl]) begin
                shn = shn + 1;
                $display("PSH p=%0d g=%0d j=%0d q=%0d l=%0d got=%0d want=%0d by=%h ro=%b ks=%b pqr=%h pqo=%h @%0t", p, tg2, shc, qsd, shl,
                         {rRj[shc][shl], rLj[shc][shl]}, psd[(4*tg2 + 1 + shc)*192 + 6*qsd + shl], by, ro, ks, pqr, pqo, $time);
            end
    end
    integer wi;
    always @(posedge i_clk) if (!ini_c) begin
        if (bt && s3v) $display("PW WRITE IN BT @%0t", $time);
        if (q_push && !q_pop && orv && orv2) $display("PW OVF DROP row %0d @%0t", s3row, $time);
        if (bt && (orv || orv2)) $display("PW OVF UNDRAINED @%0t", $time);
        if (bt && (orv || img_rd || dp_wr || finR[6])) $display("PW IMG BUSY IN BT @%0t", $time);
        for (wi = 0; wi < 12; wi = wi + 1) if (s3v && dirr[4*wi +: 2] == 2'd2 && dirr[4*wi + 2 +: 2] == 2'd1) $display("PW RL pair row %0d chunk %0d lane %0d @%0t", s3row, s3k, 2*wi, $time);
    end
`endif

    // SCE347 fl3: drain mode from the last fire of row 127 (S_IN or a DP pass) until pa
`ifdef RSK
    always @(posedge i_clk) if (ini_c || pa) tail <= 1'b0; else if (fv && frw == 7'd127 && fk == lastk_e) tail <= 1'b1;
    // Mirror the original reset priorities. A completed backtrace installs
    // the next pass mode, a replay clears both skips, and pa ends drain.
    wire adv_tail_d = !pa && (tail || (fv && frw==7'd127 && fk==lastk_e));
    wire adv_skip_d = bt_done ? (lkN || rs_take) : (!rdg && (lk || rs));
    wire adv_d = (!inix[4] && fire_n) || (!ini_c && (adv_skip_d || adv_tail_d));
    DFFHQX4 u_adv_u365_fq (.CK(i_clk), .D(adv_d), .Q(adv));
`else
    always @(posedge i_clk) if (ini_c || pa) tail <= 1'b0; else if (fv && frw == 7'd127 && fk == lastk) tail <= 1'b1;
`endif

    // Issue tags advance with their payload or repeat on a stall.
    // A change of pass (bt_done or rdg) has no valid s3 payload.
    wire og_step_n = (!inix[4] && fire_n) || (!ini_c && (lk || rs || adv_tail_d));
    wire og_valid_n = !ini_c && (adv ? s2v : s3v);
    wire [2:0] og_k_n = adv ? s2k : s3k;
    wire [6:0] og_row_n = adv ? s2row : s3row;
    wire og_last_n = adv ? s2k==lastk : s3l;
    wire og_push_n = og_valid_n && og_step_n;
    wire og_ptr_n = og_push_n && og_row_n!=127 && !(rs && og_k_n==3);
    wire og_k3_n = og_push_n && og_k_n==3;
    wire og_capture_n = (og_k3_n && (ckpe || (wrp && ckv))) ||
                        (og_valid_n && c6pe && og_k_n==1) ||
                        (og_push_n && rs_seed && og_last_n && og_row_n!=0);
    wire og_out_n = (st_n==S_OUT) && (rw_n || (cv_n && r370_rg4d));
    wire og_or_n = ini_d || og_out_n || (st_n!=S_OUT && og_capture_n);
    wire og_oc_n = ini_d || og_out_n || (st_n!=S_OUT && wfl_q && wfd_q);
    logic q_og_oc;
    always_ff @(posedge i_clk) q_og_oc <= og_oc_n;
    assign og_oc = q_og_oc;
    logic q_og_or;
    always_ff @(posedge i_clk) q_og_or <= og_or_n;
    assign og_or = q_og_or;
    logic q_og_line;
    always_ff @(posedge i_clk) q_og_line <= og_ptr_n && (rs ? og_k_n==2 : og_last_n);
    assign og_line = q_og_line;
    logic q_og_pwr;
    always_ff @(posedge i_clk) q_og_pwr <= og_ptr_n;
    assign og_pwr = q_og_pwr;
    logic q_og_k3;
    always_ff @(posedge i_clk) q_og_k3 <= og_k3_n;
    assign og_k3 = q_og_k3;
    logic q_og_restore;
    always_ff @(posedge i_clk) q_og_restore <= og_push_n && rs && og_k_n==1;
    assign og_restore = q_og_restore;
    assign og_seed3 = og_k3 && rs_seed;
    logic q_og_lo;
    always_ff @(posedge i_clk) q_og_lo <= og_ptr_n || (!ini_c && dmC);
    assign og_lo = q_og_lo;
    logic q_og_hi;
    always_ff @(posedge i_clk) q_og_hi <= og_ptr_n || (og_push_n && rs && og_k_n==1);
    assign og_hi = q_og_hi;
`ifdef A14_CHECK
    always @(posedge i_clk) if (!ini_c && {og_lo,og_hi} !== {dmM || pwr,og_restore || pwr})
        $fatal(1,"oacc select");
`endif
    logic q_og_read3;
    always_ff @(posedge i_clk) q_og_read3 <= !ini_c && rdv_p2 && rdk_p2==3;
    assign og_read3 = q_og_read3;
    logic q_og_read7;
    always_ff @(posedge i_clk) q_og_read7 <= !ini_c && rdv_p2 && rdk_p2==7;
    assign og_read7 = q_og_read7;
    wire og_s12_n = !ini_c && (adv ? qav && qak==2 : s1v && s1k==2);
    logic q_og_s12;
    always_ff @(posedge i_clk) q_og_s12 <= og_s12_n;
    assign og_s12 = q_og_s12;
    logic q_og_nr_en;
    always_ff @(posedge i_clk) q_og_nr_en <= (!ini_c && dmA) || (rs_seed && og_k3_n) || (rs && og_s12_n);
    assign og_nr_en = q_og_nr_en;
    logic q_og_ck_en;
    always_ff @(posedge i_clk) q_og_ck_en <= c6q2 || (!ini_c && rdv_p2 && (rdk_p2==7 || (rs && rdk_p2==3)));
    assign og_ck_en = q_og_ck_en;
    wire og_prev_en = (rs && q0v && q0k==2) || pa || dmM;
    wire [14:0] og_prev_d = (rs && q0v && q0k==2) ? {5'd0,ckR[29:20]} :
                            pa ? 15'd0 : ckR[31:17];
    always @(posedge i_clk) if (og_prev_en) mprev <= og_prev_d;
    integer og_x;
    integer og_y;
    always @(posedge i_clk) if (og_oc) begin
        if (ini_s) {oC[3],oC[2],oC[1],oC[0]} <= 32'd0;
        else if (st!=S_OUT) {oC[3],oC[2],oC[1],oC[0]} <= {cw[4],cw[3],cw[2],cw[1]};
        else for (og_y=0; og_y<4; og_y=og_y+1)
            if (cur_vld && rg4) oC[og_y] <= oR[og_y];
            else if (cur_vld && rem[1:0]==0) oC[og_y] <= cwr[5+og_y];
            else oC[og_y] <= cwr[1+og_y];
    end
    always @(posedge i_clk) if (og_or) begin
        if (ini_s) {oR[3],oR[2],oR[1],oR[0]} <= 32'd0;
        else begin
            if (st!=S_OUT) begin
                if (rs_cap) {oR[3],oR[2],oR[1],oR[0]} <=
                    {nR95[11:0],oaccm[31:27],oaccm[23:19],oaccm[15:11],oaccm[7:3]};
                else {oR[3],oR[2],oR[1],oR[0]} <= ckw;
            end else for (og_x=0;og_x<4;og_x=og_x+1)
                if (cur_vld && rg4) oR[og_x] <= oP[og_x];
                else if (cur_vld && rem[1:0]==0) oR[og_x] <= cwr[9+og_x];
                else oR[og_x] <= cwr[5+og_x];
        end
    end
`ifdef A14_CHECK
    wire og_orig_or = st==S_OUT ? rowin || (cur_vld && rg4) :
        (push && s3k==3 && (ckpe || (wrp && ckv))) || c6cap || rs_cap;
    always @(posedge i_clk) if (!ini_c && !ini_s) begin
        if (og_oc !== (st==S_OUT ? rowin || (cur_vld && rg4) : dfr1))
            $fatal(1,"a14 output C mismatch %t",$time);
        if ({og_or,og_line,og_pwr,og_k3,og_restore,og_read3,og_read7,og_s12} !==
            {og_orig_or,orl,pwr,(push && s3k==3),(rs && push && s3k==1),
             (rdv_d && rdk_d==3),(rdv_d && rdk_d==7),(s1v && s1k==2)})
            $fatal(1,"a14 overflow / checkpoint tag mismatch %t",$time);
        if (og_nr_en !== (dmS || (rs_seed && push && s3k==3) || (rs && s1v && s1k==2)))
            $fatal(1,"a14 nR95 mismatch %t",$time);
        if (og_ck_en !== (c6q3 || (rdv_d && (rdk_d==7 || (rs && rdk_d==3)))))
            $fatal(1,"a14 ckR mismatch %t",$time);
        if (og_line && orv2 && !q_pop) $fatal(1,"a14 overflow drop %t",$time);
    end
`endif

    // A held tag cannot retire until push. On a pass change the
    // s3 pipeline and the retiring queue have already drained.
    wire a14_retire_d = !inix[5] && !pa && push && s3row==7'd127 && s3k==lastk_e;
    logic q_a14_push;
    always_ff @(posedge i_clk) q_a14_push <= og_push_n;
    assign a14_push = q_a14_push;
    logic q_a14_pop;
    always_ff @(posedge i_clk) q_a14_pop <= og_push_n || a14_retire_d;
    assign a14_pop = q_a14_pop;
`ifdef A14_CHECK
    always @(posedge i_clk) if (!ini_c && !inix[5]) begin
        if ({a14_push,a14_pop} !== {push,pop_arg}) $fatal(1,"push/pop mismatch at %t",$time);
        if ((rdg || bt_done) && (og_valid_n || late_v || push)) $fatal(1,"undrained at %t",$time);
    end
`endif

    localparam SD_ML = 0, SD_PRV = 0;   // 0: inferred enable flops, clock-gated by DC (-gate_clock)
    genvar sg, sb;
`ifdef RSK
`endif
    generate
        // SCE347 fl3: M line = ML (entry 0) -> S1 -> S2 -> S3 (FL[0..71]), shifted on push; hand ICG per stage and 2 lanes (30 flops)
        for (sg = 0; sg < 12; sg = sg + 1) begin : g_ML
            wire gm; `ifdef R370_NOICG wire gm_en; `endif `ifdef R370_NOICG assign gm_en = a14_push; `else TLATNCAX12 u_mcg (.ECK(gm), .E(push), .CK(i_clk)); `endif
            reg [MW-1:0] r0, r1; `ifdef R370_NOICG always @(posedge i_clk) if (gm_en) `else always @(posedge gm) `endif begin r0 <= bs2[2*sg]; r1 <= bs2[2*sg + 1]; end
            assign ML[2*sg] = r0; assign ML[2*sg + 1] = r1; assign MLn[2*sg] = bs2[2*sg]; assign MLn[2*sg + 1] = bs2[2*sg + 1];
        end
        for (sg = 0; sg < 3; sg = sg + 1) begin : g_FL
            for (sb = 0; sb < 12; sb = sb + 1) begin : g
                wire gc; `ifdef R370_NOICG wire gc_en; `endif
                `ifdef R370_NOICG assign gc_en = (sg==0) ? a14_pop : a14_push; `else TLATNCAX12 u_fcg (.ECK(gc), .E(push), .CK(i_clk)); `endif
                reg [MW-1:0] la, lb;
                if (sg == 0) begin : s0 `ifdef R370_NOICG always @(posedge i_clk) if (gc_en) `else always @(posedge gc) `endif begin la <= ML[2*sb]; lb <= ML[2*sb + 1]; end end
                else begin : sn `ifdef R370_NOICG always @(posedge i_clk) if (gc_en) `else always @(posedge gc) `endif begin la <= FL[24*(sg - 1) + 2*sb]; lb <= FL[24*(sg - 1) + 2*sb + 1]; end end
                assign FL[24*sg + 2*sb]     = la;
                assign FL[24*sg + 2*sb + 1] = lb;
            end
        end
        // SCE347 fl3: DP datapath registers, advance on adv; hand ICG (TLATNCAX12, E = adv) per <= 31 flops of one lane
        for (sg = 0; sg < 24; sg = sg + 1) begin : g_dp
`ifdef SCE353_PH3B
            wire c0, c1, c2, c3, c4, c6; `ifdef R370_NOICG wire c0_en, c1_en, c2_en, c3_en, c4_en, c6_en; `endif
`else
            wire c0, c1, c2, c3, c4, c5, c6; `ifdef R370_NOICG wire c0_en, c1_en, c2_en, c3_en, c4_en, c5_en, c6_en; `endif
`endif
            `ifdef R370_NOICG assign c0_en = (fv); `else TLATNCAX12 u_d0 (.ECK(c0), .E(fv), .CK(i_clk)); `endif    // cR: cwr / Ur load on a fire only (cwr is the line's stage 0)
            `ifdef R370_NOICG assign c1_en = (adv); `else TLATNCAX12 u_d1 (.ECK(c1), .E(adv), .CK(i_clk)); `endif
            `ifdef R370_NOICG assign c2_en = (adv); `else TLATNCAX12 u_d2 (.ECK(c2), .E(adv), .CK(i_clk)); `endif
            `ifdef R370_NOICG assign c3_en = (adv); `else TLATNCAX12 u_d3 (.ECK(c3), .E(adv), .CK(i_clk)); `endif
            `ifdef R370_NOICG assign c4_en = (adv); `else TLATNCAX12 u_d4 (.ECK(c4), .E(adv), .CK(i_clk)); `endif
`ifdef SCE353_PH3B
// (removed)
`else
            `ifdef R370_NOICG assign c5_en = (adv); `else TLATNCAX12 u_d5 (.ECK(c5), .E(adv), .CK(i_clk)); `endif
`endif
`ifdef SCE353_ICG
`ifdef SCE353_PH3B
            if (sg == 23) begin : d6 `ifdef R370_NOICG assign c6_en = (adv); `else TLATNCAX12 u_d6 (.ECK(c6), .E(adv), .CK(i_clk)); `endif end   // lane 23 c6 also holds phuR23
            else begin : d6 assign c6 = c0; `ifdef R370_NOICG assign c6_en = c0_en; `endif end   // SCE353 ICG: bs2 (15) shares the cwr / Ur ICG (16)
`else
            assign c6 = c0; `ifdef R370_NOICG assign c6_en = c0_en; `endif   // SCE353 ICG: bs2 (15) shares the cwr / Ur ICG (16)
`endif
`else
`ifdef R_DP6
            assign c6 = c5; `ifdef R370_NOICG assign c6_en = c5_en; `endif   // SCE360: bs2 shares the winbase ICG (both E = adv)
`else
            `ifdef R370_NOICG assign c6_en = (adv); `else TLATNCAX12 u_d6 (.ECK(c6), .E(adv), .CK(i_clk)); `endif
`endif
`endif
            reg       r_qcs, r_qls, r_qrs, r_ltl, r_ltr;   reg [1:0] r_dir;
            assign qcs[sg] = r_qcs; assign qls[sg] = r_qls; assign qrs[sg] = r_qrs; assign ltlr[sg] = r_ltl; assign ltrr[sg] = r_ltr;
            assign dirr[2*sg +: 2] = r_dir;
`ifdef RSK
            assign rs_dn[2*sg +: 2] = dir_n[sg];
`endif
`ifdef RSK
            wire rs_cu7;
            if (sg==19) begin : cu19
                reg lo;
                always @(posedge i_clk) if (fv) lo <= cwr_n[21][3:0] < cwr_n[19][3:0];
                wire borrow = {Rr[19][6:4],1'b0} < {Lr[19][6:4],lo};
                assign rs_cu7 = (Rr[19][7]^Lr[19][7]) & (Rr[19][7]^borrow);
            end
`endif
`ifdef RSK
            wire rs_top;
            if (sg==11 || sg==15) begin : qdl_split
                reg lo;
                always @(posedge i_clk) if (fv) lo <= Un[sg][3:0] < cwr_n[sg][3:0];
                wire carry = {Ur[sg][6:4],1'b0} < {Lr[sg][6:4],lo};
                assign rs_top = (Ur[sg][7]^Lr[sg][7]) & (Ur[sg][7]^carry);
            end
`endif
            `ifdef R370_NOICG always @(posedge i_clk) if (c0_en) `else always @(posedge c0) `endif begin cwr[sg + 1] <= cwr_n[sg + 1]; Ur[sg] <= Un[sg]; end                                   // q0: 16
            `ifdef R370_NOICG always @(posedge i_clk) if (c1_en) `else always @(posedge c1) `endif begin                                                                                          // qa: 27
                {r_qcs, qcu[sg]} <= sgx({1'b0, Rr[sg]} - {1'b0, Lr[sg]});
`ifdef RSK
                if (sg==19) qcu[sg][7] <= rs_cu7;
`endif
                {r_qls, qdl[sg]} <= sgx({1'b0, Ur[sg]} - {1'b0, Lr[sg]});
`ifdef RSK
                if (sg==11 || sg==15) qdl[sg][7] <= rs_top;
`endif
                {r_qrs, qdr[sg]} <= sgx({1'b0, Ur[sg]} - {1'b0, Rr[sg]});
            end
            `ifdef R370_NOICG always @(posedge i_clk) if (c2_en) `else always @(posedge c2) `endif begin mwr[sg] <= mwn[sg]; cuA[sg] <= qcu[sg] + {7'd0, qcs[sg]}; cuB[sg] <= cuA[sg]; end       // 31
`ifdef SCE353_PH3B
            wire [14:0] m0c  = mwr[0] + {7'd0, czd};
            wire [14:0] bUl  = (sg == 1) ? m0c : mwr[(sg + 23) % 24];
            wire [14:0] sL0f = msave + {7'd0, qdl[sg]} + {14'd0, qls[sg]};          // lane 0 only
            wire [14:0] sR23f = mwr[sg + 1] + {7'd0, qdr[sg]} + {14'd0, qrs[sg]};    // lane 23 only
            `ifdef R370_NOICG always @(posedge i_clk) if (c3_en) `else always @(posedge c3) `endif begin                                                                                          // s1: 25
                sU_r[sg] <= (sg == 0) ? m0c : mwr[sg];
                phxL[sg]   <= (sg == 0) ? {1'b0, sL0f[8:0]} : {1'b0, bUl[8:0]} + {2'd0, qdl[sg]} + {9'd0, qls[sg]};
            end
            `ifdef R370_NOICG always @(posedge i_clk) if (c4_en) `else always @(posedge c4) `endif begin                                                                                          // 30
                phxR[sg]   <= (sg == 23) ? {1'b0, sR23f[8:0]} : {1'b0, mwr[sg + 1][8:0]} + {2'd0, qdr[sg]} + {9'd0, qrs[sg]};
                r_ltl <= ltl_n[sg];  r_ltr <= ltr_n[sg];  r_dir <= dir_n[sg];
                phW[sg] <= phWn[sg];  phc[sg] <= phcn[sg];  phl[sg] <= phln[sg];
            end
            wire [5:0] nWc = (sg == 0) ? m0c[14:9] : mwr[sg][14:9];                 // upper bits sU_r[sg] takes
            wire [5:0] nWl = (sg == 0) ? sL0f[14:9] : (sg == 1) ? m0c[14:9] : mwr[(sg + 23) % 24][14:9];
            wire [5:0] nWr = (sg == 23) ? sR23f[14:9] : mwr[sg + 1][14:9];
            if (sg >= 2) begin : hkA `ifdef R370_NOICG always @(posedge i_clk) if (c3_en) `else always @(posedge c3) `endif phkA[sg] <= phkc(nWc, nWl); end
            if (sg >= 2 && sg <= 22) begin : hkS `ifdef R370_NOICG always @(posedge i_clk) if (c3_en) `else always @(posedge c3) `endif phkS[sg] <= phkc(nWl, nWr); end
            if (sg == 0)  begin : hl0  `ifdef R370_NOICG always @(posedge i_clk) if (c3_en) `else always @(posedge c3) `endif phuL0  <= sL0f[14:9];  end
            if (sg == 23) begin : hr23 `ifdef R370_NOICG always @(posedge i_clk) if (c6_en) `else always @(posedge c6) `endif phuR23 <= sR23f[14:9]; end
`else
`ifdef R370_LTP
            wire [14:0] r370_nU = (sg == 0) ? mwr[0] + {7'd0, czd} : mwr[sg];
            wire [14:0] r370_nL = ((sg == 0) ? msave : (sg == 1) ? mwr[0] + {7'd0, czd} : mwr[(sg + 23) % 24]) + {7'd0, qdl[sg]} + {14'd0, qls[sg]};
            wire [14:0] r370_nR = mwr[sg + 1] + {7'd0, qdr[sg]} + {14'd0, qrs[sg]};
            reg r370_qLU, r370_qRU, r370_qRL;
            assign r370_lLU[sg] = r370_qLU; assign r370_lRU[sg] = r370_qRU; assign r370_lRL[sg] = r370_qRL;
`ifdef SCE_DBG
            always @(posedge i_clk) if (^{sU_r[sg], sL_r[sg], sR_r[sg]} !== 1'bx && {r370_qLU, r370_qRU, r370_qRL} !== {sL_r[sg] < sU_r[sg], sR_r[sg] < sU_r[sg], sR_r[sg] < sL_r[sg]})
                $display("R370 MISMATCH ltp lane %0d @%0t", sg, $time);
`endif
            `ifdef R370_NOICG always @(posedge i_clk) if (c3_en) `else always @(posedge c3) `endif begin                                                                                          // s1: 30 + 1
                sU_r[sg] <= r370_nU;
                sL_r[sg] <= r370_nL;
                r370_qLU <= r370_nL < r370_nU;
            end
            `ifdef R370_NOICG always @(posedge i_clk) if (c4_en) `else always @(posedge c4) `endif begin                                                                                          // 25 + 2
                sR_r[sg] <= r370_nR;
                r370_qRU <= r370_nR < r370_nU;  r370_qRL <= r370_nR < r370_nL;
`else
            `ifdef R370_NOICG always @(posedge i_clk) if (c3_en) `else always @(posedge c3) `endif begin                                                                                          // s1: 30
                sU_r[sg] <= (sg == 0) ? mwr[0] + {7'd0, czd} : mwr[sg];
                sL_r[sg] <= ((sg == 0) ? msave : (sg == 1) ? mwr[0] + {7'd0, czd} : mwr[(sg + 23) % 24]) + {7'd0, qdl[sg]} + {14'd0, qls[sg]};
            end
            `ifdef R370_NOICG always @(posedge i_clk) if (c4_en) `else always @(posedge c4) `endif begin                                                                                          // 25
                sR_r[sg] <= mwr[sg + 1] + {7'd0, qdr[sg]} + {14'd0, qrs[sg]};
`endif
                r_ltl <= ltl_n[sg];  r_ltr <= ltr_n[sg];  r_dir <= dir_n[sg];
            end
            if (LATE_LANE[sg]) begin : ret
                reg [14:0] u, l, r, w;
                reg [7:0] cu;
                reg pad;
                always @(posedge i_clk) if (adv) begin
                    u <= sU_r[sg]; l <= sL_r[sg]; r <= sR_r[sg];
                    w <= r_ltr ? r : r_ltl ? l : u;
                    cu <= cuB[sg];
                    pad <= padm[sg];
                end
                assign late_value[sg] = (w + {7'd0, cu}) | {15{pad}};
            end else `ifdef R370_NOICG always @(posedge i_clk) if (c5_en) `else always @(posedge c5) `endif begin                                                                                          // s2: 30
                winbase[sg] <= ltr_n[sg] ? sR_r[sg] : ltl_n[sg] ? sL_r[sg] : sU_r[sg];
            end
`endif
            if (LATE_LANE[sg]) always @* bs2[sg] = late_value[sg]; else `ifdef R370_NOICG always @(posedge i_clk) if (c6_en) `else always @(posedge c6) `endif bs2[sg] <= sel[sg] | {15{padm[sg] || (sg == 0 && p0xd)}};                                    // s3: 15
        end
        if (1) begin : g_dpx
`ifdef SCE353_PH3B
            wire x0, x2; `ifdef R370_NOICG wire x0_en, x2_en; `endif
`else
            wire x0, x1, x2; `ifdef R370_NOICG wire x0_en, x2_en; `endif
`endif
            `ifdef R370_NOICG assign x0_en = (adv); `else TLATNCAX12 u_x0 (.ECK(x0), .E(adv), .CK(i_clk)); `endif
`ifdef SCE353_PH3B
// (removed)
`else

`endif
`ifdef SCE353_ICGX
            assign x2 = x0; `ifdef R370_NOICG assign x2_en = x0_en; `endif   // SCE353 ICGX: msave (15) shares the mwr[24] ICG (15)
`else
            `ifdef R370_NOICG assign x2_en = (adv); `else TLATNCAX12 u_x2 (.ECK(x2), .E(adv), .CK(i_clk)); `endif
`endif
            `ifdef R370_NOICG always @(posedge i_clk) if (x0_en) `else always @(posedge x0) `endif mwr[24] <= mwn[24];                                                                           // 15
`ifdef SCE353_PH3B
// (removed)
`else

`endif
            always @(posedge i_clk) if (adv) plq <= plq_n;   // SCE347 fl3e hold: plq_n comes from iqr (i_clk)
            DLY1X1 u_czd [7:0] (.Y(czd), .A(czm));                        // 20
            // DC-SDF hold: these take D straight from ungated flops (lpv, rpz, cz), so they stay on i_clk with an adv mux
            always @(posedge i_clk) if (fv) begin cwr[0] <= cwr_n[0]; cwr[25] <= cwr_n[25]; end
            always @(posedge i_clk) if (adv) begin
                czm <= czq ? cz : 8'd0; end   // M(i-1, 0) was stored without its |R-L| (cz of row i-1): czm is added in s1
            `ifdef R370_NOICG always @(posedge i_clk) if (x2_en) `else always @(posedge x2) `endif begin if (qav) msave <= mwr[23]; else if (dmA) msave <= mprev; end   // left-skip: M(i-1, 95) for chunk 4
        end
        // prv latch file: one hand ICG per 4 bytes (E = cpR of its 8-byte group); the latch opens in the high phase of the
        // cycle after the fire and takes cwr (cw registered at the fire edge). Lane lastl + 1 of chunk lastk holds p0r (rpz):
        // a pad lane (padm) in every later read. #0.2: RTL sim only (same as g_FL).
        for (sg = 0; sg < 42; sg = sg + 1) begin : g_prv     // cR: stage sg / 6 + 1, lanes 4 (sg % 6)..; one hand ICG per 4 bytes, E = fv
            wire gc; `ifdef R370_NOICG wire gc_en; `endif
            `ifdef R370_NOICG assign gc_en = (fv); `else TLATNCAX12 u_fcg (.ECK(gc), .E(fv), .CK(i_clk)); `endif
            for (sb = 0; sb < 4; sb = sb + 1) begin : b
                reg [7:0] l;
                if (sg < 6) begin : s1 `ifdef R370_NOICG always @(posedge i_clk) if (gc_en) `else always @(posedge gc) `endif l <= cwr[4*sg + sb + 1]; end
                else        begin : sn `ifdef R370_NOICG always @(posedge i_clk) if (gc_en) `else always @(posedge gc) `endif l <= pl[4*(sg - 6) + sb]; end
                assign pl[4*sg + sb] = l;
            end
        end
        for (sg = 0; sg < 24; sg = sg + 1) begin : g_sq
            assign sq[sg] = sqr[sg];
        end
        for (sg = 0; sg < 6; sg = sg + 1) begin : g_sqc
            wire gq; `ifdef R370_NOICG wire gq_en; `endif
            `ifdef R370_NOICG assign gq_en = (ldA[sg]); `else TLATNCAX12 u_qcg (.ECK(gq), .E(ldA[sg]), .CK(i_clk)); `endif
            `ifdef R370_NOICG always @(posedge i_clk) if (gq_en) `else always @(posedge gq) `endif begin sqr[4*sg] <= cq[4*sg]; sqr[4*sg + 1] <= cq[4*sg + 1]; sqr[4*sg + 2] <= cq[4*sg + 2]; sqr[4*sg + 3] <= cq[4*sg + 3]; end
        end
    endgenerate
`ifdef CYC_A
    assign       prq = pm && hv && img_rd && rd_k == 3'd7 && !finR[6];                  // pair: write hb with this chunk-7 read
    assign       rlw = pm && dp_wr && !img_rd && !finR[6] && wra[2:0] == 3'd7;         // relocated tail write (row 127): banks 12..15 only
    always @(posedge i_clk) begin
        pm <= wrp && (w_img == 8'd176);   f7 <= (w_img == 8'd172);
        // with kl1 / wfl_q: this tail write is deferred. Only when banks 20..23 are quiet (no orec pending, no row end in s3..qa = orl in
        // the next 4 cycles): otherwise the plain tail write (C4) grants the pending orec before this row's own orl (C9), as in bfix7h
`ifdef CYC_WB16
        kd <= pm && (rdr_p1 != 7'd127) && !orv && !(s2v && s2k == lastk) && !(s1v && s1k == lastk) && !(qav && qak == lastk);
`else
        kd <= pm && (rdr_p1 != 7'd127) && !orv && !orl && !(s2v && s2k == lastk) && !(s1v && s1k == lastk) && !(qav && qak == lastk);
`endif
        wfd_q <= kd;
        dfr1 <= wfl_q && wfd_q;   dfr2 <= dfr1;                                         // fire cycle / cwr holds the chunk
        if (wfl_q && wfd_q) hrow <= rdr_d;
        // hb shares oC during the DP phase.    // fire cycle: a skip pass (5 reads / row) may pair it in the very next cycle
        hv  <= (ini_s || pa) ? 1'b0 : dfr1 ? 1'b1 : prq ? 1'b0 : hv;
        prw <= prq;   rlw_r <= rlw;
        rm7 <= (rdk_p1 == 3'd7) && f7;   rm7d <= rm7;
    end
`ifdef SCE_DBG
    always @(posedge i_clk) begin
        if (dfr1 && hv && !prq) $display("CYCA HB OVERWRITE row %0d @%0t", hrow, $time);
        if (dfr1 && prq) $display("CYCA HB RACE @%0t", $time);
        if (dfr1 && !(fv && fk == lastk)) $display("CYCA CAPTURE NOT AT FIRE @%0t", $time);
        if (pa && hv) $display("CYCA HV LEFT row %0d @%0t", hrow, $time);
        if (prq && ckg) $display("CYCA CKG ON PAIR @%0t", $time);
        if (pm && wfl_q && wfm_q) $display("CYCA WFL WFM @%0t", $time);
        if (pm && orl && orv && !ovf_go) $display("CYCA OVF DROP @%0t", $time);
    end
`endif
`endif
`ifdef CYC_B
`ifdef SCE_DBG
    always @(posedge i_clk) begin
        if (pfw && (pwr || orv || orl || ovf_go)) $display("CYCB PF BUSY @%0t", $time);
        if (so[S_DRN] && dn == DN && pfe) $display("CYCB %s p=%0d g=%0d bqF=%0d rdo=%0d @%0t", pfh ? "HIT" : "MISS", p, bq, bqF, `RDO, $time);
        if (so[S_BT] && pfe && !pfk && tv3 && !dec) $display("CYCB TV3 OUTSIDE BT @%0t", $time);
    end
`endif
`endif
`ifdef SCE_DBG
    always @(posedge i_clk) if (fv && lk && (frw != 7'd1) && |tpo[7:5]) $display("LSK M TAP FL3 DEEP %b @%0t", tpo, $time);
`endif
    // ------------------------------------------------------------------ SCE365 hand-instantiated output block
`ifdef H365_OD
    // h_os == so[S_OUT] (D identical to so[S_OUT]'s D: inix[0] ? 0 : st_n == S_OUT), h_r4 == rg4: own copies per 8 od bits
    // (dont_touch: no register merging), so the od select starts at a flop with fanout 8 instead of st's 4-bit decode.
    // hold = !(st == S_OUT && cur_vld && (rg4 || rowin)); od' = hold ? od : rg4 ? ow : mixw; stored inverted (h_qn = ~od).
    wire        h_osd = !i_rst && (st_n == S_OUT);
`ifdef R370_RG4
    wire        h_r4d = r370_rg4d;   // SCE371 RG4
`else
    wire        h_r4d = !ini_c && (rem_n >= 8'd4);
`endif
`ifdef R393_OH
    reg  [1:0] soh;
    reg  [3:0] ohd;
    always @* begin
        soh = oh;
        if (ini_s) soh = 2'd0;
        else if (st == S_OUT) begin
            if (!cur_vld) begin if (rowin) soh = 2'd0; end
            else if (rg4) soh = oh;
            else if (rowin) soh = 2'd0 - rem[1:0];
        end
        ohd = 4'b0001 << soh;
    end
    genvar go;
    generate for (go = 0; go < 4; go = go + 1) begin : G393O
        DFFHQX4 u393_oa (.Q(ohqa[go]), .D(ohd[go]), .CK(i_clk));
        DFFHQX4 u393_ob (.Q(ohqb[go]), .D(ohd[go]), .CK(i_clk));
    end endgenerate
`ifdef SCE_DBG
    always @(negedge i_clk) if (!ini_c && ^oh !== 1'bx && (ohqa !== (4'b0001 << oh) || ohqb !== (4'b0001 << oh))) $display("R393 OH MISMATCH %b %b %0d @%0t", ohqa, ohqb, oh, $time);
`endif
`endif
    wire [3:0]  h_os, h_r4, h_ro, h_hd;
    wire [31:0] h_qn, h_dn;
    genvar gh;
    generate for (gh = 0; gh < 4; gh = gh + 1) begin : G365S
        DFFHQX2 u365_os (.Q(h_os[gh]), .D(h_osd), .CK(i_clk));
        DFFHQX2 u365_r4 (.Q(h_r4[gh]), .D(h_r4d), .CK(i_clk));
`ifdef R370_IQP
        // rw_n mirrors all rowin writes. This local copy avoids the central DFFTRX4 launch.
        wire row_ready;
        DFFHQX2 u_row_u365_os (.Q(row_ready), .D(!ini_c && rw_n), .CK(i_clk));
        OR2X2   u365_ro (.Y(h_ro[gh]), .A(h_r4[gh]), .B(row_ready));
`else
        OR2X2   u365_ro (.Y(h_ro[gh]), .A(h_r4[gh]), .B(rowin));
`endif
        NAND3X2 u365_hd (.Y(h_hd[gh]), .A(h_os[gh]), .B(cur_vld), .C(h_ro[gh]));
    end
    for (gh = 0; gh < 32; gh = gh + 1) begin : G365B
`ifdef H365_FULL
        wire h_sn;
        MXI2X2  u365_sn (.Y(h_sn), .A(mixw[gh]), .B(ow[gh]), .S0(h_r4[gh / 8]));
        MX2X2   u365_dn (.Y(h_dn[gh]), .A(h_sn), .B(h_qn[gh]), .S0(h_hd[gh / 8]));
`else
        assign h_dn[gh] = h_hd[gh / 8] ? h_qn[gh] : !(h_r4[gh / 8] ? ow[gh] : mixw[gh]);
`endif
        DFFHQX4   u365_fq (.Q(h_qn[gh]), .D(h_dn[gh]), .CK(i_clk));
        CLKINVX20 u365_po (.Y(o_out_data[gh]), .A(h_qn[gh]));
    end endgenerate
`ifdef SCE_DBG
    always @(posedge i_clk) if (!ini_c && (h_os != {4{so[S_OUT]}} || h_r4 != {4{rg4}}))
        $display("H365 MISMATCH sel os %b/%b r4 %b/%b @%0t", h_os, so[S_OUT], h_r4, rg4, $time);
    always @(negedge i_clk) if (!ini_c && ^od !== 1'bx && o_out_data !== od)
        $display("H365 MISMATCH od %h/%h @%0t", o_out_data, od, $time);
`endif
`endif
`ifdef H365_RDY
    // TA A105: o_in_ready is low from the first i_clk rise with i_rst high; next ready = !i_rst && in_n.
    wire h_rd, h_rq, h_rstn;
    INVX2     u365_rdn (.Y(h_rstn), .A(i_rst));
    NAND2X4   u365_rdd (.Y(h_rd), .A(in_n), .B(h_rstn));
    DFFHQX4   u365_rdq (.Q(h_rq), .D(h_rd), .CK(i_clk));
    CLKINVX20 u365_rdo (.Y(o_in_ready), .A(h_rq));
    assign rdy = !h_rq;
`ifdef SCE_DBG
    always @(negedge i_clk) if (rdy_ref !== o_in_ready && !ini_c) $display("H365 MISMATCH rdy %b/%b @%0t", o_in_ready, rdy_ref, $time);
`endif
`endif
    // ------------------------------------------------------------------ SCE365 S3 hand-instantiated flops
`ifdef S3_TR
    // st / orow: D = the shadow next state (st_n / orow_n mirror every control-block write; SCE_DBG checks st_n) with ini_c folded in
    wire [3:0]  s3_std = i_rst ? S_IN : st_n;
    wire [7:0]  s3_ord = ini_c ? 8'd0 : orow_n;
    genvar gs3;
    generate for (gs3 = 0; gs3 < 4; gs3 = gs3 + 1) begin : G3ST
        DFFHQX4 u3_st (.Q(st[gs3]), .D(s3_std[gs3]), .CK(i_clk));
    end
    for (gs3 = 0; gs3 < 8; gs3 = gs3 + 1) begin : G3OR
        DFFHQX2 u3_or (.Q(orow[gs3]), .D(s3_ord[gs3]), .CK(i_clk));
    end endgenerate
`ifdef SCE_DBG
    always @(posedge i_clk) if (chk_on && !ini_c && (st !== st_o || orow !== orow_o))
        $display("S3 MISMATCH st %0d/%0d orow %0d/%0d @%0t", st, st_o, orow, orow_o, $time);
`endif
`endif
`ifdef S3_TCP
`define S3TN
`endif
`ifdef S3_TCQ
`define S3TN
`endif
`ifdef S3TN
    // next tc lanes (the tc writes of the T block, ini_t folded in)
    reg  [7:0] s3_tn [0:NL-1];   integer s3tk;
    always @* for (s3tk = 0; s3tk < NL; s3tk = s3tk + 1) begin
        s3_tn[s3tk] = tc[s3tk];
        if (ini_t) s3_tn[s3tk] = 8'd255;
        else if (pa) s3_tn[s3tk] = (s3tk >= pend) ? 8'd255 : (pins == s3tk) ? bcol : tanc[s3tk];
        else if (prep_d) begin if (s3tk < pend) s3_tn[s3tk] = tstep(tc[s3tk], tsd[s3tk]); end
        else if (rotR[0]) begin if (s3tk < pend) s3_tn[s3tk] = a126 ? tanc[s3tk] : tstep(a127 ? tanc[s3tk] : tc[s3tk], tsd[s3tk]); end
    end
`endif
`ifdef S3_TCQ
    wire [8*NL-1:0] s3_tq;
    genvar gq3, gb3;
    generate for (gq3 = 0; gq3 < NL; gq3 = gq3 + 1) begin : G3TQ
        for (gb3 = 0; gb3 < 8; gb3 = gb3 + 1) begin : B
            DFFHQX2 u3_tq (.Q(s3_tq[8*gq3 + gb3]), .D(s3_tn[gq3][gb3]), .CK(i_clk));
        end
        assign tc[gq3] = s3_tq[8*gq3 +: 8];
    end endgenerate
`ifdef SCE_DBG
    integer s3tj;
    always @(posedge i_clk) if (chk_on && !ini_c) for (s3tj = 0; s3tj < NL; s3tj = s3tj + 1)
        if (tc[s3tj] !== tc_o[s3tj]) $display("S3 MISMATCH tc[%0d] %0d/%0d @%0t", s3tj, tc[s3tj], tc_o[s3tj], $time);
`endif
`endif
`ifdef S3_TCP
    // tcP == tc[pins] every cycle: D = next tc lane (the tc writes of the T block) at the next pins (the control block's pins writes)
    reg  [PW-1:0] s3_pn;
    always @* begin
        s3_pn = pins;
        if (ini_c) s3_pn = {PW{1'b0}};
        else case (st)
            S_ARG: s3_pn = wrp ? {PW{1'b0}} : pend;
            S_DRN: begin
                if (`RDO) s3_pn = pend - 1'b1;
`ifdef LSK_WRP
                if (`RDO && wrp) s3_pn = {PW{1'b0}};
`endif
            end
            default: ;
        endcase
    end
    wire [7:0]  s3_tpd = s3_tn[s3_pn];
    genvar gt3;
    generate for (gt3 = 0; gt3 < 8; gt3 = gt3 + 1) begin : G3TP
        DFFHQX2 u3_tp (.Q(tcP[gt3]), .D(s3_tpd[gt3]), .CK(i_clk));
    end endgenerate
`ifdef SCE_DBG
    always @(posedge i_clk) if (chk_on && !ini_c && tcP !== tc[pins]) $display("S3 MISMATCH tcP %0d/%0d pins %0d @%0t", tcP, tc[pins], pins, $time);
`endif
`endif
`ifdef S3_PSEL
    // psel == one-hot(pins) every cycle: D = next pins (the control block's pins writes; st decoded from the so[] one-hot)
    reg  [PW-1:0] s3_pp;
    always @* begin
        s3_pp = pins;
        if (ini_c) s3_pp = {PW{1'b0}};
        else if (so[S_ARG]) s3_pp = wrp ? {PW{1'b0}} : pend;
        else if (so[S_DRN]) begin
            if (`RDO) s3_pp = pend - 1'b1;
`ifdef LSK_WRP
            if (`RDO && wrp) s3_pp = {PW{1'b0}};
`endif
        end
    end
    wire [NL-1:0] psel;
    reg  [7:0]    s3_ts;   integer s3pk;
    genvar gp3;
    generate for (gp3 = 0; gp3 < NL; gp3 = gp3 + 1) begin : G3PS
        DFFHQX2 u3_ps (.Q(psel[gp3]), .D(s3_pp == gp3), .CK(i_clk));
    end endgenerate
    always @* begin s3_ts = 8'd0; for (s3pk = 0; s3pk < NL; s3pk = s3pk + 1) s3_ts = s3_ts | ({8{psel[s3pk]}} & tc[s3pk]); end
    assign tcS = s3_ts;
`ifdef SCE_DBG
    always @(posedge i_clk) if (chk_on && !ini_c && pins < NL && psel != ({{NL-1{1'b0}}, 1'b1} << pins))
        $display("S3 MISMATCH psel %b pins %0d @%0t", psel, pins, $time);
    always @(posedge i_clk) if (chk_on && !ini_c && lk && so[S_DP] && !pa && pins >= NL) $display("S3 MISMATCH pins %0d >= NL at rdoT @%0t", pins, $time);
`endif
`endif
`ifdef S3_ICEN
    // one CEN flop per image macro: D = icenG's D for its group (banks 4g..4g+3; group 5 = banks 20..23 = o_cen[0])
`ifdef CYC_A
    wire [5:0]  s3_igd = {o_cen[0], (icen_c[16] || ckmask || rlw) && !(ckg || ckt), icen_c[12], icen_c[8] || rlw, icen_c[4] || rlw, icen_c[0] || rlw};
`else
    wire [5:0]  s3_igd = {o_cen[0], (icen_c[16] || ckmask) && !(ckg || ckt), icen_c[12], icen_c[8], icen_c[4], icen_c[0]};
`endif
    genvar gi3;
    generate for (gi3 = 0; gi3 < 24; gi3 = gi3 + 1) begin : G3IC
        DFFHQX2 u3_ic (.Q(icen[gi3]), .D(s3_igd[gi3 / 4]), .CK(i_clk));
    end endgenerate
`ifdef SCE_DBG
    always @(posedge i_clk) if (chk_on && !ini_c && icen !== {{4{icenG[5]}}, {4{icenG[4]}}, {4{icenG[3]}}, {4{icenG[2]}}, {4{icenG[1]}}, {4{icenG[0]}}})
        $display("S3 MISMATCH icen %h/%h @%0t", icen, icenG, $time);
`endif
`endif
`ifdef R370_SN
    // ------------------------------------------------------------------ SCE370: slot-counter lookahead flops, reset folded into D
    // SCE393 S10r: tN reset zero as hand AND2 (DC cannot fold it into an x/~x consensus; S8b tN[2] X-hang)
    wire [4:0]  r370_tnd;   wire r393_nrk = !ini_k;
    genvar g393z;
    generate for (g393z = 0; g393z < 5; g393z = g393z + 1) begin : G393TZ
        AND2X1 u393_tz (.A(tN_d[g393z]), .B(r393_nrk), .Y(r370_tnd[g393z]));
    end endgenerate
`ifdef R370_SN7
    // SCE371 SN7 (GPT walls7): bit 7 with the slot-end event specialized for each current MSB
    wire [7:0]  r370_snd;
    assign r370_snd[6:0] = ini_k ? 7'd0 : siN_d[6:0];
    wire r370_snl = !(ini_k || bt_done || rdg);
    wire r370_snc = dpL && (&siN[6:0]);
    wire r370_sne = r370_snl && r370_snc && !wf_n && rklast;
    wire r370_sns = r370_snl && !(r370_snc && tN == 5'd4);
    MX2X1 u370_sn7 (.A(r370_sne), .B(r370_sns), .S0(siN[7]), .Y(r370_snd[7]));
`ifdef SCE_DBG
    always @(posedge i_clk) if (^{ini_k, siN_d[7]} !== 1'bx && r370_snd[7] !== (ini_k ? 1'b0 : siN_d[7])) $display("R370 MISMATCH sn7 %b/%b @%0t", r370_snd[7], ini_k ? 1'b0 : siN_d[7], $time);
`endif
`else
    wire [7:0]  r370_snd = ini_k ? 8'd0 : siN_d;
`endif
    wire        r370_dpd = !ini_k && (ld0 || (dpL && !(seN && siN[7])));
    wire        r370_rkd = !ini_k && (ld0 ? (!rdg && pp_nR == 4'd2 && !lkL) : (!dpL || seN) ? (nRm1 == 4'd0 && !lk) : rd_n ? ({1'b0, rk} == nRm2) : rklast);
    genvar g370s;
    generate for (g370s = 0; g370s < 5; g370s = g370s + 1) begin : G370T
        DFFHQX4 u370_tn (.Q(tN[g370s]), .D(r370_tnd[g370s]), .CK(i_clk));
    end
    for (g370s = 0; g370s < 8; g370s = g370s + 1) begin : G370S
        DFFHQX4 u370_sn (.Q(siN[g370s]), .D(r370_snd[g370s]), .CK(i_clk));
    end endgenerate
    DFFHQX4 u370_dp (.Q(dpL), .D(r370_dpd), .CK(i_clk));
    DFFHQX2 u370_rl (.Q(rklast), .D(r370_rkd), .CK(i_clk));
`ifdef SCE_DBG
    always @(posedge i_clk) if (chk_on && !ini_k && (tN !== tN_o || siN !== siN_o || dpL !== dpL_o || rklast !== rklast_o))
        $display("R370 MISMATCH tN %0d/%0d siN %0d/%0d dpL %b/%b rklast %b/%b @%0t", tN, tN_o, siN, siN_o, dpL, dpL_o, rklast, rklast_o, $time);
`endif
`endif
`ifdef R370_RT
    // ------------------------------------------------------------------ SCE370: rt counter, reset folded into D (no DFFTR)
`ifdef R370_RTP
    // nck yields 5..8, hence each row issues phases 0..nRm1 (4..7).
    wire [7:0] phase, advance, keep_phase, wrap_phase;
    wire       clear_phase = ini_c || st == S_PREP;
    wire       issue_window = (st == S_OUT) && so[S_OUT] && !orow[7];
    wire [7:0] can_issue;
    assign can_issue[0] = issue_window && ((!cur_vld && !rowin) || (cur_vld && rem[7:2] == 6'd6));
    assign can_issue[1] = issue_window && ((!cur_vld && !rowin) || (cur_vld && rem[7:2] == 6'd5));
    assign can_issue[2] = issue_window && ((!cur_vld && rowin) || (cur_vld && rem != 0 && rem <= 8'd4));
    assign can_issue[7:3] = {5{issue_window && opg == 3'd5}};
    // Qualifiers independent of phase Q. Keep self-loops on a single AND-OR.
    assign keep_phase = phase & ~can_issue;
`else
    wire [3:0]  r370_rtd = ini_c ? 4'd0 : rt_n;
`endif
    genvar g370r;
`ifdef R370_RTP
    generate for (g370r = 0; g370r < 8; g370r = g370r + 1) begin : G370R
        wire terminal = (g370r >= 4) && r370_rteq;
        assign advance[g370r] = phase[g370r] && (can_issue[g370r] && !terminal);
        assign wrap_phase[g370r] = phase[g370r] && (can_issue[g370r] && terminal);
        wire d;
        if (g370r == 0) assign d = clear_phase || keep_phase[0] || (|wrap_phase);
        else assign d = !clear_phase && (keep_phase[g370r] || advance[g370r-1]);
        DFFHQX4 u370_rt (.Q(phase[g370r]), .D(d), .CK(i_clk));
`else
    generate for (g370r = 0; g370r < 4; g370r = g370r + 1) begin : G370R
        DFFHQX4 u370_rt (.Q(rt[g370r]), .D(r370_rtd[g370r]), .CK(i_clk));
`endif
    end endgenerate
`ifdef R370_RTP
    assign rt = {1'b0, |phase[7:4], |(phase & 8'hcc), |(phase & 8'haa)};
`endif
`ifdef SCE_DBG
    always @(posedge i_clk) if (chk_on && !ini_c && rt !== rt_o) $display("R370 MISMATCH rt %0d/%0d @%0t", rt, rt_o, $time);
`endif
`endif
`ifdef R370_RTQ
    // ------------------------------------------------------------------ SCE370 RTQ (MAIN 12/03, SCE368 1.64 arcs nRm1_reg_3_ -> orow -88..-123 ps):
    // r370_rteq == (rt == nRm1) every cycle. nRm1 <= nRs - 1 (nRs = bt_done ? pp_nR : nR, every cycle); rt <= ini_c ? 0 : rt_n with
    // rt_n = 0 (S_PREP; S_OUT issue at rt == nRm1), rt + 1 (S_OUT issue otherwise), rt (else). So (rt' == nRm1') is selected from
    // three flop-only compares against nRs: 0 == nRs - 1, rt + 1 == nRs - 1, rt == nRs - 1 (4-bit wrap). The rt_n / orow_n shadow
    // uses the flag; the control-block reference rt_o / orow_o keeps the original compare (SCE_DBG MISMATCH checks stay independent).
    wire [3:0]  r370_nRs = bt_done ? pp_nR : nR;
    wire        r370_eq0 = r370_nRs == 4'd1, r370_eq1 = rt + 4'd2 == r370_nRs, r370_eqh = rt + 4'd1 == r370_nRs;
    always @(posedge i_clk)
        r370_rteq <= (ini_c || st == S_PREP) ? r370_eq0 : (st == S_OUT && o_iss) ? (r370_rteq ? r370_eq0 : r370_eq1) : r370_eqh;
`ifdef SCE_DBG
    always @(posedge i_clk) if (^{rt, nRm1} !== 1'bx && r370_rteq !== (rt == nRm1)) $display("R370 MISMATCH rteq %b rt %0d nRm1 %0d @%0t", r370_rteq, rt, nRm1, $time);
`endif
`endif
`ifdef R370_K7
    // ------------------------------------------------------------------ SCE370 K7 (MAIN 12/03, SCE368 1.64 arc rdA_reg_1_ -> ia16_r_reg_6_ -64 ps):
    // the checkpoint-steal selects ckg / ckt test rd_k == 7 (rd_k = rdA[2:0]); r370_k7 is that compare registered with rdA's own
    // load (inix[0]: rdA <= 0; else rdA <= {rdr_n, rdk_n}), so the ia16_r / iwen16_r / icenG select starts at a flop.
    always @(posedge i_clk) r370_k7 <= inix[0] ? 1'b0 : (rdk_n == 3'd7);
`ifdef SCE_DBG
    always @(posedge i_clk) if (^rdA[2:0] !== 1'bx && r370_k7 !== (rd_k == 3'd7)) $display("R370 MISMATCH k7 %b rd_k %0d @%0t", r370_k7, rd_k, $time);
`endif
`endif
`ifdef R370_BTP
`ifdef SCE_DBG
    // reference: the original row-127 step expressions
    always @(posedge i_clk) if (!ini_c && ^{c0l, d127, im, km, cmn} !== 1'bx && (r370_bld !== ((d127 == 2'd1) ? {l127[0], l127[5:1]} : (d127 == 2'd2) ? {l127[4:0], l127[5]} : l127) ||
        r370_bqd !== ((d127 == 2'd1 && l127[0]) ? q127 - 5'd1 : (d127 == 2'd2 && l127[5]) ? q127 + 5'd1 : q127) ||
        r370_bcd !== ((d127 == 2'd1) ? c127 - 8'd1 : (d127 == 2'd2) ? c127 + 8'd1 : c127)))
        $display("R370 MISMATCH btp bl %b bq %0d bc %0d @%0t", r370_bld, r370_bqd, r370_bcd, $time);
`endif
`endif
`ifdef R370_PPS
`ifndef S3_PSEL
    R370_PPS_needs_S3_PSEL u_err ();
`endif
    // ------------------------------------------------------------------ SCE370 PPS: pins <= s3_pp (one-hot so[] decode, same writes)
    always @(posedge i_clk) pins <= s3_pp;
`ifdef SCE_DBG
    always @(posedge i_clk) if (!ini_c && ^r370_pins_o !== 1'bx && pins !== r370_pins_o) $display("R370 MISMATCH pins %0d/%0d @%0t", pins, r370_pins_o, $time);
`endif
`endif
`ifdef R370_XRQ
    // SCE370 XRQ: yv / ycv / sbm / bl (51 bits) are cleared by the initial-state flag ini_x, a decode of the FSM state.
    reg         ini_x;
`ifdef R370_XRS
    always @(posedge i_clk) ini_x <= ini_d;
    // synopsys sync_set_reset "ini_x"
`else
    always @(posedge i_clk) ini_x <= ini_d;
`endif
`define R370XRR ini_x
`else
`define R370XRR i_rst
`endif
`ifdef R370_XR_A
    // ------------------------------------------------------------------ SCE370 XR_A: X-free yv / ycv / sbm (async reset 0, DFFRHQ)
    // Original: no reset (X until the first load); never consumed before it (RTL sims pass with X, SEQ map_uninit proves it).
`ifdef R370_XRS
    always @(posedge i_clk) yv <= yvn & {15{!ini_x}};   // SCE370 XRS: D-side gate
    always @(posedge i_clk) if (ini_x) ycv <= 15'd0; else ycv <= yv;   // SCE370 XRS: DFFTR
`else
    always @(posedge i_clk or posedge `R370XRR)
        if (`R370XRR) begin yv <= 15'd0; ycv <= 15'd0; end
        else begin yv <= yvn; ycv <= yv; end
`endif
`ifdef LSK_C6
`ifdef CYC_C6D
    wire        r370_sbe = gm && prefix_chunk && !lk;   // SCE370: copied from the base sbm load condition
`else
    wire        r370_sbe = gm && yck == (c6m ? 3'd1 : 3'd3) && !lk;   // SCE370: copied from the base sbm load condition
`endif
`else
    wire        r370_sbe = gm && yck == 3'd3 && !lk;   // SCE370: copied from the base sbm load condition
`endif
`ifdef R370_XRS
    always @(posedge i_clk)   // SCE370 XRS: DFFTR
`ifdef RSK
        if (a14_sbe) begin
            if (ini_x) sbm <= 15'd0;
            else sbm <= (rs_min_load || upd) ? ycv : bm;
        end
`else
        if (ini_x) sbm <= 15'd0; else if (r370_sbe) sbm <= upd ? ycv : bm;
`endif
`else
    always @(posedge i_clk or posedge `R370XRR)
        if (`R370XRR) sbm <= 15'd0; else if (r370_sbe) sbm <= upd ? ycv : bm;
`endif
`ifdef SCE_DBG
    always @(posedge i_clk) if (!ini_c && ^r370_sbm_o !== 1'bx && sbm !== r370_sbm_o) $display("R370 MISMATCH sbm %h/%h @%0t", sbm, r370_sbm_o, $time);
`endif
`endif
`ifdef R370_XPROBE
    // sim only: when does address 0 of each IMG get its first write, and how many no-op edges (original CEN = 1) come before it
    genvar g370x;
    generate for (g370x = 0; g370x < 24; g370x = g370x + 1) begin : G370XP
        reg w0 = 1'b0; integer nb = 0;
        always @(posedge i_clk) if (!ini_c) begin
            if (!w0 && G_IMG[g370x].u_img.CEN === 1'b0 && G_IMG[g370x].u_img.WEN === 1'b0 && G_IMG[g370x].u_img.A === 10'd0) begin
                w0 <= 1'b1; $display("R370 XP A0W img %0d noop_before %0d @%0t", g370x, nb, $time);
            end
            if (!w0 && icenG[g370x / 4] === 1'b1) nb = nb + 1;
        end
    end endgenerate
`endif
`ifdef R370_XR_C
    // ------------------------------------------------------------------ SCE370 XR_C: X-free bl (async reset 0, DFFRHQ); same two loads
`ifdef R370_BLR
`ifdef R370_XRS
    wire [3:0] a14_bl_lo = {4{!ini_x}} & ((st == S_BT && dec) ? {bl_n[5], bl_n[2:0]} :
                                             (st == S_DRN && !`RDO) ? {r370_bld[5], r370_bld[2:0]} : {bl[5], bl[2:0]});
`else
    always @(posedge i_clk or posedge `R370XRR)
        if (`R370XRR) {bl[5], bl[2:0]} <= 4'd0;
        else if (st == S_BT && dec) {bl[5], bl[2:0]} <= {bl_n[5], bl_n[2:0]};
        else if (st == S_DRN && !`RDO) {bl[5], bl[2:0]} <= {r370_bld[5], r370_bld[2:0]};
`endif
    // SCE371 BLR (GPT walls160): bl[4:3] with rdoM as the last select
    wire [4:3] r370_blnr = (st == S_BT && dec) ? bl_n[4:3] : (st == S_DRN && !(rdo || rdoT)) ? r370_bld[4:3] : bl[4:3];
    wire [4:3] r370_blrd = (st == S_BT && dec) ? bl_n[4:3] : bl[4:3];
    wire [4:3] r370_blx;
    MX2X1 u370_bl3 (.A(r370_blrd[3]), .B(r370_blnr[3]), .S0(!rdoM), .Y(r370_blx[3]));
    MX2X1 u370_bl4 (.A(r370_blrd[4]), .B(r370_blnr[4]), .S0(!rdoM), .Y(r370_blx[4]));
`ifdef R370_XRS
    wire [5:0] a14_bl = {a14_bl_lo[3],r370_blx & {2{!ini_x}},a14_bl_lo[2:0]};
    generate for (og_b=0;og_b<6;og_b=og_b+1) begin : G_A14_BL
        logic q_bl;
        always_ff @(posedge i_clk) q_bl <= a14_bl[og_b];
        assign bl[og_b] = q_bl;
    end endgenerate
`else
    always @(posedge i_clk or posedge `R370XRR)
        if (`R370XRR) bl[4:3] <= 2'b0; else bl[4:3] <= r370_blx;
`endif
`ifdef SCE_DBG
    reg [5:0] r370_blr_o;   // local reference: the original bl update
`ifdef R370_XRS
    always @(posedge i_clk)
        if (ini_x) r370_blr_o <= 6'd0;
`else
    always @(posedge i_clk or posedge `R370XRR)
        if (`R370XRR) r370_blr_o <= 6'd0;
`endif
        else if (st == S_BT && dec) r370_blr_o <= bl_n;
        else if (st == S_DRN && !`RDO) r370_blr_o <= r370_bld;
        else r370_blr_o <= bl;
    always @(posedge i_clk) if (^r370_blr_o !== 1'bx && bl !== r370_blr_o) $display("R370 MISMATCH blr %b/%b @%0t", bl, r370_blr_o, $time);
`endif
`ifndef R370_BTP
    R370_BLR_needs_R370_BTP u_err ();
`endif
`ifndef LSK_TQ
    R370_BLR_needs_LSK_TQ u_err2 ();
`endif
`else
    always @(posedge i_clk or posedge `R370XRR)
        if (`R370XRR) bl <= 6'd0;
        else if (st == S_BT && dec) bl <= bl_n;
`ifdef R370_BTP
        else if (st == S_DRN && !`RDO) bl <= r370_bld;   // SCE370 BTP
`else
        else if (st == S_DRN && !`RDO) bl <= (d127 == 2'd1) ? {l127[0], l127[5:1]} : (d127 == 2'd2) ? {l127[4:0], l127[5]} : l127;
`endif
`endif
`ifdef SCE_DBG
    always @(posedge i_clk) if (!ini_c && ^r370_bl_o !== 1'bx && bl !== r370_bl_o) $display("R370 MISMATCH bl %b/%b @%0t", bl, r370_bl_o, $time);
`endif
`endif
`ifdef R370_YV
    // ------------------------------------------------------------------ SCE370: ylt_y lookahead
    reg  [5:0] r370_yc, r370_ys;   integer q370;
    always @(posedge i_clk) begin
        for (q370 = 0; q370 < 3; q370 = q370 + 1) r370_yc[q370] <= w6[q370] < yv;
        r370_yc[5:3] <= 0; r370_ys <= ysel;
        ylt_y   <= |(r370_yc & r370_ys);
    end
`ifdef SCE_DBG
    always @(posedge i_clk) if (chk_on && !ini_c && ^ylt_y_o !== 1'bx && ylt_y !== ylt_y_o) $display("R370 MISMATCH ylt_y %b/%b @%0t", ylt_y, ylt_y_o, $time);
`endif
`endif
`ifdef SCE_DBG
`ifdef R370_BSC
    reg [14:0] r370_bs10, r370_bs8, r370_bs19, r370_bs18;
    always @(posedge i_clk) begin r370_bs10 <= ML[10]; r370_bs8 <= ML[8]; r370_bs19 <= ML[19]; r370_bs18 <= ML[18]; end
    always @(posedge i_clk) if (^{r370_bs10, r370_bs8, r370_bs19, r370_bs18} !== 1'bx && {f4[2][1], f4[4][5]} !== {r370_bs10 < r370_bs8, r370_bs19 < r370_bs18})
        $display("R370 MISMATCH bsc %b%b @%0t", f4[2][1], f4[4][5], $time);
`endif
`ifdef R370_SBM
    // reference: the original upd term; coverage of the replaced case (gm && bmi_q && bms_q) printed at the end
    integer r370_sbn = 0, r370_sbk = 0;
    always @(posedge i_clk) if (gm && bmi_q && bms_q) begin
        r370_sbn = r370_sbn + 1; if (ynz === 1'b1) r370_sbk = r370_sbk + 1;
        if (ylt_s !== ynz) $display("R370 MISMATCH sbm ylt_s %b ynz %b @%0t", ylt_s, ynz, $time);
    end
    final $display("R370 COV sbm cases %0d ynz1 %0d", r370_sbn, r370_sbk);
`endif
`endif
`ifdef R370_FB_DLB
`ifndef R370_DLB
    R370_FB_DLB_needs_R370_DLB u_err ();
`endif
`ifdef SCE_DBG
    reg [NL-1:0] r370_fbr; integer r370_fbk;
    always @(posedge i_clk) for (r370_fbk = 0; r370_fbk < NL; r370_fbk = r370_fbk + 1)
        r370_fbr[r370_fbk] <= pa1 ? ({1'b0, th[r370_fbk]} >= r370_qb32) : ({1'b0, thq[r370_fbk]} >= r370_qb32);
    always @(posedge i_clk) if (!ini_c && ^r370_fbr !== 1'bx && dlbig !== r370_fbr) $display("R370 MISMATCH fbdlb %b/%b @%0t", dlbig, r370_fbr, $time);
`endif
`endif
`ifdef R370_I22R
`ifndef CYC_C
    R370_I22R_needs_CYC_C u_err ();
`endif
    // start lane 5 reaches lane 4, lane 5, or leaves the quarter after row 3: the row-2 / row-1 answers for both remaining lanes
    assign r370_sfx4 = (rLj[2][4] & rRj[1][3]) | (~(rLj[2][4] | rRj[2][4]) & rRj[1][4]) | (rRj[2][4] & rRj[1][5]);
    assign r370_sfx5 = (rLj[2][5] & rRj[1][4]) | (~(rLj[2][5] | rRj[2][5]) & rRj[1][5]);
    always @(posedge i_clk) r370_r1f4 <= r370_sfx4;
    assign r370_r1f5 = (cS3L[5] & r370_r1f4) | (~(cS3L[5] | cS3R[5]) & cS1R[5]);
`ifdef SCE_DBG
    reg r370_s1r5;  always @(posedge i_clk) r370_s1r5 <= nS1R[5];   // reference: the original cS1R[5]
    always @(posedge i_clk) if (^{r370_s1r5, r370_r1f5} !== 1'bx && r370_r1f5 !== r370_s1r5) $display("R370 MISMATCH i22r %b/%b @%0t", r370_r1f5, r370_s1r5, $time);
`endif
`endif
`ifdef R370_I22W
    // payload-only overflow bit: pk[9 q + 8] (lanes 6q+4 / 6q+5 pair code bit 2) pre-encoded at the adv edge that captures dirr;
    // the orec queue / oacc keep the original pk path
    genvar r370_gq, r370_gb;
    generate for (r370_gq = 0; r370_gq < 4; r370_gq = r370_gq + 1) begin : G370OVC
        localparam A = 6*r370_gq + 4, B = A + 1;
        wire a_valid = !(s2lf && lm_gt[A]);
        wire b_stays = !(ltrr[B] || ltlr[B]);
        wire between = s2lf && !lm_gt[A] && lm_gt[B];
        always @(posedge i_clk) if (adv) r370_ovc[r370_gq] <= (a_valid && (!ltrr[A] ? ltlr[A] : b_stays)) || (between && ltrr[A]);
    end
    for (r370_gb = 0; r370_gb < 32; r370_gb = r370_gb + 1) begin : G370TAC
`ifdef RSK
        assign r370_tacd[r370_gb] = (s3k == r370_gb % 8) ? pk[9*wiq[r370_gb / 8]+8] : oacc[r370_gb];
`else
        assign r370_tacd[r370_gb] = (s3k == r370_gb % 8) ? r370_ovc[wiq[r370_gb / 8]] : oacc[r370_gb];
`endif
    end endgenerate
`ifdef SCE_DBG
    integer r370_oq;
    always @(posedge i_clk) for (r370_oq = 0; r370_oq < 4; r370_oq = r370_oq + 1)
        if (^pk[9*r370_oq + 8] !== 1'bx && r370_ovc[r370_oq] !== pk[9*r370_oq + 8]) $display("R370 MISMATCH i22ovc q%0d %b/%b @%0t", r370_oq, r370_ovc[r370_oq], pk[9*r370_oq + 8], $time);
    // reference at every real banks 20..23 write edge (CEN = 0 and WEN = 0)
    integer r370_i22n = 0;
    always @(posedge i_clk) if ((iwen[4] | icenG[5]) === 1'b0) begin
        r370_i22n = r370_i22n + 1;
        if (r370_td !== (ovw_r ? od_r : idat_c[191:160])) $display("R370 MISMATCH i22w %h/%h @%0t", r370_td, ovw_r ? od_r : idat_c[191:160], $time);
    end
    final $display("R370 COV i22w writes %0d", r370_i22n);
`endif
`endif
`ifdef R370_ICG
    // ------------------------------------------------------------------ SCE370: SRAM clock gating replaces CEN gating
    // icen / pcen_r are the registered access enables of the original (CEN = 1: no op). Here the SRAM clock edge is suppressed
    // instead (TLATNCA: E latched while CK is low, ECK = CK & E), and CEN is tied 0; icenG / pcen_r are initialised to 1 (no write).
    genvar g370;
    generate
`ifndef R370_WG
    for (g370 = 0; g370 < 24; g370 = g370 + 1) begin : G370I
        TLATNCAX16 u370_ig (.ECK(r370_ick[g370]), .E(!icenG[g370 / 4]), .CK(i_clk));
    end
    for (g370 = 0; g370 < 4; g370 = g370 + 1) begin : G370P
        TLATNCAX16 u370_pg (.ECK(r370_pck[g370]), .E(!pcen_r[g370]), .CK(i_clk));
    end
`endif
    endgenerate
`ifdef SCE_DBG
`ifdef R370_WG
    // MAIN 12/02: no SRAM write while the original CEN = 1 (WEN' = 0 only when CEN_orig = 0), on the actual SRAM pins;
    // and (X probe) no SRAM access with an unknown address
    genvar g370w;
    generate for (g370w = 0; g370w < 24; g370w = g370w + 1) begin : G370WI
        always @(posedge i_clk) begin
            if (G_IMG[g370w].u_img.WEN === 1'b0 && G_IMG[g370w].u_img.CEN === 1'b0 && icenG[g370w / 4] !== 1'b0)
                $display("R370 WG WRITE img %0d cen_orig %b @%0t", g370w, icenG[g370w / 4], $time);
            if (G_IMG[g370w].u_img.CEN === 1'b0 && ^G_IMG[g370w].u_img.A === 1'bx) $display("R370 WG XADDR img %0d cen_orig %b @%0t", g370w, icenG[g370w / 4], $time);
        end
    end
    for (g370w = 0; g370w < 4; g370w = g370w + 1) begin : G370WP
        always @(posedge i_clk) begin
            if (G_PTR[g370w].u_ptr.WEN === 1'b0 && G_PTR[g370w].u_ptr.CEN === 1'b0 && pcen_r[g370w] !== 1'b0)
                $display("R370 WG WRITE ptr %0d cen_orig %b @%0t", g370w, pcen_r[g370w], $time);
            if (G_PTR[g370w].u_ptr.CEN === 1'b0 && ^G_PTR[g370w].u_ptr.A === 1'bx) $display("R370 WG XADDR ptr %0d cen_orig %b A %b @%0t", g370w, pcen_r[g370w], G_PTR[g370w].u_ptr.A, $time);
        end
    end endgenerate
`endif
`endif
`ifdef R370_GARB
    // sim only (exactness probe for R370_WG): the Q that iqr / pqr capture is replaced by random data whenever the original
    // design had CEN = 1 at the last SRAM edge (r370_off = icenG / pcen_r as sampled at that edge)
    reg [23:0] r370_off;  reg [3:0] r370_poff;  reg [191:0] r370_rnd;  reg [31:0] r370_prnd;  integer k370g, s370;
    initial if (!$value$plusargs("GSEED=%d", s370)) s370 = 1;
    always @(posedge i_clk) begin
        for (k370g = 0; k370g < 24; k370g = k370g + 1) r370_off[k370g] <= icenG[k370g / 4];
        for (k370g = 0; k370g < 4; k370g = k370g + 1) r370_poff[k370g] <= pcen_r[k370g];
        for (k370g = 0; k370g < 6; k370g = k370g + 1) r370_rnd[32*k370g +: 32] <= $random(s370);
        r370_prnd <= $random(s370);
    end
    genvar g370g;
    generate for (g370g = 0; g370g < 24; g370g = g370g + 1) begin : G370G
`ifdef R371_GARBX
        assign r370_iqg[8*g370g +: 8] = (r370_off[g370g] !== 1'b0) ? r370_rnd[8*g370g +: 8] : iq[8*g370g +: 8];
`else
        assign r370_iqg[8*g370g +: 8] = (r370_off[g370g] === 1'b1) ? r370_rnd[8*g370g +: 8] : iq[8*g370g +: 8];
`endif
    end
    for (g370g = 0; g370g < 4; g370g = g370g + 1) begin : G370H
`ifdef R371_GARBX
        assign r370_pqg[8*g370g +: 8] = (r370_poff[g370g] !== 1'b0) ? r370_prnd[8*g370g +: 8] : pq[8*g370g +: 8];
`else
        assign r370_pqg[8*g370g +: 8] = (r370_poff[g370g] === 1'b1) ? r370_prnd[8*g370g +: 8] : pq[8*g370g +: 8];
`endif
    end endgenerate
`endif
`endif
`ifdef SCE_DBG
`ifdef R370_WG
    // SCE371 SR refs: actual SRAM pins vs the original R370_WG pin expressions (CEN_orig = icenG / pcen_r)
    reg [9:0] r371_oa [0:27];  reg [27:0] r371_ow, r371_oc;  integer k371;
    always @* begin
        for (k371 = 0; k371 < 24; k371 = k371 + 1) begin
            r371_oc[k371] = icenG[k371 / 4];
            r371_ow[k371] = ((k371 >= 16 && k371 < 20) ? iwen16_r : iwen[(k371 >= 20) ? 4 : k371 / 6]) | icenG[k371 / 4];
            r371_oa[k371] = ((k371 >= 16 && k371 < 20) ? ia16_r : ia[(k371 >= 20) ? k371 - 16 : k371 / 6]) & {10{!icenG[k371 / 4]}};
        end
        for (k371 = 0; k371 < 4; k371 = k371 + 1) begin
            r371_oc[24 + k371] = pcen_r[k371];
            r371_ow[24 + k371] = pwen_r[k371] | pcen_r[k371];
            r371_oa[24 + k371] = pa_r[k371] & {10{!pcen_r[k371]}};
        end
    end
    // pin values: WEN and (when the original accesses) A must match; the SRC pin has CEN 0 and must then be a read at most
    wire [27:0] r371_pc, r371_pw_;  wire [9:0] r371_pa_ [0:27];
    genvar g371;
    generate for (g371 = 0; g371 < 24; g371 = g371 + 1) begin : G371I
        assign r371_pc[g371] = G_IMG[g371].u_img.CEN;  assign r371_pw_[g371] = G_IMG[g371].u_img.WEN;  assign r371_pa_[g371] = G_IMG[g371].u_img.A;
    end
    for (g371 = 0; g371 < 4; g371 = g371 + 1) begin : G371P
        assign r371_pc[24 + g371] = G_PTR[g371].u_ptr.CEN;  assign r371_pw_[24 + g371] = G_PTR[g371].u_ptr.WEN;  assign r371_pa_[24 + g371] = G_PTR[g371].u_ptr.A;
    end endgenerate
    // COLD: written map since t = 0 (no preload); written only by a pin write (CEN 0, WEN 0)
    reg [1023:0] r371_wm [0:27];  reg r371_go;  integer n371c, n371x, n371m;
    initial begin for (k371 = 0; k371 < 28; k371 = k371 + 1) r371_wm[k371] = 1024'd0; r371_go = 0; n371c = 0; n371x = 0; n371m = 0; end
    always @(posedge i_clk) begin
        if (ini_c === 1'b1) r371_go <= 1'b1;
        for (k371 = 0; k371 < 28; k371 = k371 + 1) begin
            if (r371_go && r371_pc[k371] === 1'b0 && r371_ow[k371] !== 1'bx && (r371_pw_[k371] !== r371_ow[k371] || (r371_oc[k371] === 1'b0 && r371_pa_[k371] !== r371_oa[k371]))) begin
                n371m = n371m + 1;
                if (n371m <= 20) $display("R371 MISMATCH srpin %0d wen %b/%b a %h/%h cen_orig %b @%0t", k371, r371_pw_[k371], r371_ow[k371], r371_pa_[k371], r371_oa[k371], r371_oc[k371], $time);
            end
            if (r371_pc[k371] === 1'b0 && r371_pw_[k371] !== 1'b1) begin
                if (^r371_pa_[k371] === 1'bx || r371_pw_[k371] === 1'bx) begin
                    if (r371_go) begin n371x = n371x + 1; if (n371x <= 20) $display("R371 COLD xwrite %0d wen %b a %h @%0t", k371, r371_pw_[k371], r371_pa_[k371], $time); end
                end else r371_wm[k371][r371_pa_[k371]] <= 1'b1;
            end
            if (r371_go && r371_oc[k371] === 1'b0 && r371_ow[k371] === 1'b1 && ^r371_pa_[k371] !== 1'bx && !r371_wm[k371][r371_pa_[k371]]) begin
                n371c = n371c + 1; if (n371c <= 20) $display("R371 COLD read %0d a %h @%0t", k371, r371_pa_[k371], $time);
            end
        end
    end
    final $display("R371 SRSUM pinmis %0d coldread %0d xwrite %0d", n371m, n371c, n371x);
`endif
`endif
`ifdef R370_OVG
    // SCE370 OVG: next-state of the ovf_go support registers (same expressions / reset priority as their own loads)
    wire       r370_nfin6 = inix[0] || in_n;
    wire       r370_nfrd  = !inix[0] && (ld0 || rd_n || ord_n);
    wire       r370_nfwr  = !inix[0] && wf_n;
    wire       r370_nsot  = !inix[0] && (st_n == S_TAIL);
    wire [2:0] r370_nrdk  = inix[0] ? 3'd0 : rdk_n;
    wire       r370_nfv   = !inix[4] && fire_n;
    always @(posedge i_clk) begin
        r370_gT <= r370_nsot || r370_nfin6;
        r370_gA <= !(r370_nfv && fk_n != 3'd7);
        r370_gB <= !r370_nfrd && !r370_nfwr;
        r370_gC <= !r370_nfin6 && r370_nfrd;
        r370_gD <= !r370_nfin6 && !r370_nfrd && r370_nfwr;
`ifdef RSK
        r370_gE <= (r370_nrdk == (rs ? (rs4 ? 3'd3 : 3'd4) : nR[2:0] - 3'd1));
`else
        r370_gE <= (r370_nrdk == nR[2:0] - 3'd1);
`endif
`ifdef CYC_A
        r370_w7 <= ((wfl_q && !wfd_q) ? lastk : wram_q[2:0]) == 3'd7;   r370_w6 <= ((wfl_q && !wfd_q) ? lastk : wram_q[2:0]) == 3'd6;
`else
        r370_w7 <= (wfl_q ? lastk : wram_q[2:0]) == 3'd7;   r370_w6 <= (wfl_q ? lastk : wram_q[2:0]) == 3'd6;
`endif
    end
`ifdef SCE_DBG
`ifdef CYC_B
    wire r370_ovbt = btp;
`else
    wire r370_ovbt = bt;
`endif
    wire r370_ovref = (orv || orl) && !r370_ovbt && (icen_c[23:20] == 4'hF || (!finR[6] && !wx && img_rd && rd_k == hk) ||
                      (!finR[6] && !img_rd && dp_wr && (wra[2:0] == 3'd7 || (nR[0] && wra[2:0] == 3'd6))));
    always @(negedge i_clk) if (r370_ovref !== 1'bx && ovf_go !== r370_ovref) $display("R370 MISMATCH ovg go %b ref %b gG %b @%0t", ovf_go, r370_ovref, r370_gG, $time);
`endif
`endif
`ifdef R370_XK7
`ifdef SCE_DBG
    // SCE370 XK7 check: a suppressed read (normal branch) must land in iqr while k7p2d masks lanes 20..23
    wire       r370_k7x = img_rd && rd_k == hk && !wx && iwen_c && !btp && !ovf_go;
    reg  [3:1] r370_k7s = 3'b0;  integer n370k7 = 0;
    always @(posedge i_clk) begin r370_k7s <= {r370_k7s[2:1], r370_k7x === 1'b1}; if (r370_k7x === 1'b1) n370k7 = n370k7 + 1; end
    always @(negedge i_clk) if (r370_k7s[3] && k7p2d !== 1'b1) $display("R370 MISMATCH xk7 k7p2d %b @%0t", k7p2d, $time);
    final $display("R370 XK7 suppressed %0d", n370k7);
`endif
`endif
    // Late BT enables select data on these small banks.
    genvar gbt;
    generate

    wire [4:0] a14_bq_d = ini_s ? 5'd0 : dec ? bq_n :
        (st == S_DRN && !`RDO && !(pfe && (dn == 4'd7 || dn == 4'd8))) ? bqF : bq;
    wire [4:0] a14_bq_q;
    assign bq = a14_bq_q;
    for (gbt = 0; gbt < 5; gbt = gbt + 1) begin : G_BT_BQ
        logic q_a14_bq_q;
        always_ff @(posedge i_clk) q_a14_bq_q <= a14_bq_d[gbt];
        assign a14_bq_q[gbt] = q_a14_bq_q;
    end

    wire [6:0] a14_ra_d = ini_c ? 7'd0 :
        (st == S_DRN && dn == DN && !`RDO && !pfe) ? {5'd31, 2'd1} :
        issue ? {ra_i, 2'd3} :
        (so[S_DRN] && dn == 4'd6 && pfa) ? {5'd31, 2'd1} : {ra, ent};
    wire [6:0] a14_ra_q;
    assign {ra, ent} = a14_ra_q;
    for (gbt = 0; gbt < 7; gbt = gbt + 1) begin : G_BT_RA
        logic q_a14_ra_q;
        always_ff @(posedge i_clk) q_a14_ra_q <= a14_ra_d[gbt];
        assign a14_ra_q[gbt] = q_a14_ra_q;
    end

    wire [7:0] a14_w_img_d = ini_c ? 8'd188 : (wrp && (bt_done || rdg)) ? wdp : w_img;
    wire [7:0] a14_w_img_q;
    assign w_img = a14_w_img_q;
    for (gbt = 0; gbt < 8; gbt = gbt + 1) begin : G_BT_W_IMG
        logic q_a14_w_img_q;
        always_ff @(posedge i_clk) q_a14_w_img_q <= a14_w_img_d[gbt];
        assign a14_w_img_q[gbt] = q_a14_w_img_q;
    end
    wire [4:0] a14_ljq = pp_wl / 8'd6;
    wire [11:0] a14_ljd6_d = ini_c ? {5'd31, 4'd8, 3'd7} :
        bt_done ? {a14_ljq, pp_nC, pp_lk[2:0]} : {r370_ljd6, nC, lastk};
    wire [11:0] a14_ljd6_q;
    assign {r370_ljd6, nC, lastk} = a14_ljd6_q;
    for (gbt = 0; gbt < 12; gbt = gbt + 1) begin : G_BT_LJD6
        logic q_a14_ljd6_q;
        always_ff @(posedge i_clk) q_a14_ljd6_q <= a14_ljd6_d[gbt];
        assign a14_ljd6_q[gbt] = q_a14_ljd6_q;
    end

    wire a14_ckpe = !rs_take && !lkN && !pn1 && (pp_wrn ? (p == 6'd3 || p == 6'd15) : ckwin);
    wire [1:0] a14_miss = (rs && !rs_miss[1]) ? rs_miss + 2'd1 : rs_miss;
    wire [7:0] a14_rs_d = ini_c ? 8'd0 :
        bt_done ? {rs_take, pp_wrn && !lkN && !rs_hi && rs_slot,
                   lkN, lkN && !cw6, lkN && cw6, a14_ckpe, rs_miss} :
        rdg ? {5'd0, rs ? (w_img != 8'd168 || p == 6'd22) : !lkC, a14_miss} :
        {rs, rs_seed, lk, lkA, lkC, ckpe, rs_miss};
    wire [7:0] a14_rs_q;
    assign {rs, rs_seed, lk, lkA, lkC, ckpe, rs_miss} = a14_rs_q;
    for (gbt = 0; gbt < 8; gbt = gbt + 1) begin : G_BT_RS
        logic q_a14_rs_q;
        always_ff @(posedge i_clk) q_a14_rs_q <= a14_rs_d[gbt];
        assign a14_rs_q[gbt] = q_a14_rs_q;
    end
    endgenerate
    // Keep late controls of small banks on data pins.
    genvar ax;
    generate
    wire [6:0] a14_ir_d = i_rst ? 7'd0 : ir + 7'd1;
    reg  [6:0] a14_ir_q;
    assign ir = a14_ir_q;
    always @(posedge i_clk) if (i_rst || (st==S_IN && in_v && ic==7 && il==4)) a14_ir_q <= a14_ir_d;
    wire [5:0] a14_in_d = i_rst ? 6'd0 : {ic_n,il_n};
    wire [5:0] a14_in_q;
    assign {ic,il} = a14_in_q;
    for (ax=0; ax<6; ax=ax+1) begin : G_A14_IN
        logic q_a14_in_q;
        always_ff @(posedge i_clk) q_a14_in_q <= a14_in_d[ax];
        assign a14_in_q[ax] = q_a14_in_q;
    end
    wire [14:0] a14_bm_d = ini_c ? 15'h7fff : bt_done ? (lk_n ? sbm : 15'h7fff) :
        (rdg || (bmi_q && !lk)) ? 15'h7fff : upd ? ycv : bm;
    wire [14:0] a14_bm_q;
    assign bm = a14_bm_q;
    for (ax=0; ax<15; ax=ax+1) begin : G_A14_BM
        logic q_a14_bm_q;
        always_ff @(posedge i_clk) q_a14_bm_q <= a14_bm_d[ax];
        assign a14_bm_q[ax] = q_a14_bm_q;
    end
    wire [7:0] a14_p0r_d = p0rd ? iqr[7:0] : sq[0];
    reg  [7:0] a14_p0r_q;
    assign p0r = a14_p0r_q;
    always @(posedge i_clk) if ((fv && c0f) || p0rd) a14_p0r_q <= a14_p0r_d;
    wire [7:0] a14_cz_d = absn({1'b0, rs ? rs_plast : plq} - {1'b0, p1r});
    reg  [7:0] a14_cz_q;
    assign cz = a14_cz_q;
    always @(posedge i_clk) if (q0v && q0k==lastk_e && !lk) a14_cz_q <= a14_cz_d;
    wire [12:0] a14_ar_d = (ini_t || pa) ? {7'd0,4'b0010,2'b00} :
        {ar + 7'd1, rsel[2:0], rsel[3], (ar==7'd125), a126};
    reg  [12:0] a14_ar_q;
    assign {ar,rsel,a126,a127} = a14_ar_q;
    always @(posedge i_clk) if (ini_t || pa || (!prep_d && rotR[0])) a14_ar_q <= a14_ar_d;
    endgenerate
    // Cache load and candidate updates share one clock. bms_q carries
    // the one-cycle delay of the cache transfer. The grant and candidate
    // compares are those of the previous pipeline stage.
    wire a14_win_d = !ini_d && ((!ini_c && bt_done && lk_n) ||
        (!inix[5] && bvp[3] && ((ini_c || rdg || bt_done) ? yv!=15'h7fff :
                              upd ? |(r370_yc & r370_ys) : yv<bm)));
    logic q_a14_win;
    always_ff @(posedge i_clk) q_a14_win <= a14_win_d;
    assign a14_win = q_a14_win;
`ifdef A14_CHECK
    always @(posedge i_clk) if (!ini_c && a14_win !== (upd || bms_q))
        $fatal(1,"a14 cache winner enable");
`endif
    // Mirror the winner pipeline. bvp[3] drains before a replay or BT
    // can change modes. A seed pass never remaps the incoming chunk.
    wire a14_init = bkp[3]==3'd3;
    wire a14_prefix = !rs && !rs_seed && !lk && (c6m ? bkp[3]==3'd1 : a14_init);
    wire a14_suffix = rs_seed && (a14_init || (bkp[3][2] &&
                       (rs_min_load ? |(r370_yc & r370_ys) : yv<sbm)));
    wire a14_sbe_d = ini_d || (!inix[5] && bvp[3] && (a14_prefix || a14_suffix));
    logic q_a14_sbe;
    always_ff @(posedge i_clk) q_a14_sbe <= a14_sbe_d;
    assign a14_sbe = q_a14_sbe;
`ifdef A14_CHECK
    always @(posedge i_clk) if (!ini_c &&
        a14_sbe !== (rs_min_load || (r370_sbe && !rs && !rs_seed)))
        $fatal(1,"saved winner enable");
`endif
endmodule
