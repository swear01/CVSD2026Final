// Seam Carving Engine v7: meet-in-the-middle windowed DP (see v7/docs/SPEC.md)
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
    // windows are slab masks. FS[s]: a forward window may start at slab s behind a wall, FE[s]: it may end at slab s. Backward half: 2 4 6 / 1 3 5.
    reg  [1:0]  wtp;
    localparam [7:0] FS = 8'h7e, FE = 8'h7e, GS = 8'h54, GE = 8'h2a;
    localparam S_IN = 3'd0, S_SCAN = 3'd1, S_DRN = 3'd2, S_JOIN = 3'd3, S_MEET = 3'd4, S_BT = 3'd5, S_OUT = 3'd7;
    // core and SRAM clock: rises every 1.5 periods of i_clk. al: the next i_clk edge is also a core edge.
    // Everything that crosses is launched or taken at such an edge only, so it has 1.5 periods in both directions.
    wire clk, ring1;
    ckgen u_gen (.i_clk(i_clk), .i_rst(i_rst), .core_clk(clk), .r1(ring1));
    reg  al, ini;
    always @(posedge i_clk) al <= ring1 & ~i_rst;                 // from the ring itself; ~i_rst: after a one-edge reset ring1 of the old phase must not end ini before the core has seen it
    // ini is set at the first i_clk edge with i_rst. i_rst holds the clock ring in its start phase, so there is no core edge until it is released; the first two core edges then see ini = 1 and load the start values
    always @(posedge i_clk) if (i_rst) ini <= 1'b1; else if (al) ini <= 1'b0;
    // same time as ~ini, own flop: ini drives the reset tree of the whole core, go only the two i_clk users
    reg go; always @(posedge i_clk) if (i_rst) go <= 1'b0; else if (al) go <= 1'b1;
    wire rst_dp, rst_bt; assign rst_dp = ini, rst_bt = ini;
    wire rst = ini;                                      // core only; the i_clk side uses i_rst straight from the pin
    // synopsys sync_set_reset "i_rst, rst"
    genvar g;
    wire [7:0] prf, prg, pos; wire pok, u9, ugt9, uft9; wire [23:0] ug9, uf9; wire [2:0] us9;      // merge predictor
    reg  bq; reg [3:0] bqc; reg pen;
    // Costs have 11 bits, saturated. The join tells if its winner may be wrong (mbad): a half of 2047. Then: first pass: backward pass for G (as with one seam).
    // Any other pass: slow pass slo: forward over all rows, no shift, no walls, every row read four times (rq), two joins (j2: the second one, hm: low bits of the
    // first result). Nothing stored in it is used later: the next pass has full windows. slq: slow pass waits for idle.
    // lsl: the last seam came from a slow pass: it is removed by a normal pass, and the output pass removes nothing. lsd: this pass is over.
    reg  [1:0] ex; reg w03, w06;
    reg  solo, gl, glh, glp, sqg, p2, rsq; wire half, hsx, done2, l2, sqc;
    reg  slo, slq, j2, lsl, lsd; reg [1:0] rq; reg [3:0] hm; wire mbad; wire [3:0] mlow;
    integer i;
    function [23:0] dec; input [4:0] x; dec = 24'd1 << x; endfunction                    // x = 0..23

    // ---------------------------------------------------------------- control state
    reg  [2:0]  st, stb;                                  // stb: equal copy for the trace side
    reg         fwd;                                     // first seam: forward DP over all 128 rows (rows 64..127 in the G registers)
    reg         ovf;                                     // its costs may not fit (or it is the only seam): backward pass instead
    reg         cold, shift;                             // cold: first pass; shift: this pass removes the last seam
    reg  [5:0]  seam;                                    // seams still to find, loaded with the first input word
    reg         sl1;                                     // seam == 1 (seam is stable for a whole pass before this is used)
    reg  [7:0][4:0] w;                                   // slab widths before this pass's removal
    wire [2:0]  t;
    wire [7:0]  zf, zg;
    reg  [3:0]  dc;                                      // cycles in S_DRN; it starts at 15 instead of 0 if the forward window is slabs 0 to 2: the join of slab 0 would read M of slab 1 one cycle too early
    reg         w07;
    wire        rpl_; reg vany, rpl;      // vany is also used by the start rule (P3)
    reg         out;                                     // st == S_OUT (never left)

    // ---------------------------------------------------------------- input

    // i_clk side: words of a slab are packed; the last one publishes the slab (pub toggles). At least 5 periods between two of them.
    // Two steps: inr/iv take the word, one period later pe/lst/rinc (plain flops) drive the clock gates. A gate sits early in the tree: its enable has only about half a period.
    reg [31:0] inr, inr2; reg iv, rdy, idn, rl;
    reg [5:0] wc; reg [2:0] sl; reg is7;                 // word of the slab, one-hot; slab
    reg [6:0] row;
    // The words of a slab are packed in head and handed over in nxq, the two registers of the output side: the last input word is long gone when the output starts.
    // head moves down by four pixels per word, as in the output; a word enters at the top (slab 7, five words: also at 16..19). nxq takes the next value of head.
    reg  [196:0] nxq; reg [23:0][7:0] head; reg oph;       // oph: output phase, nxq belongs to the output side
    wire [3:0][7:0] iwd; wire [23:0][7:0] hin;
    reg [5:0] sn;
    reg pub, pubs;
    reg last;                                            // the next word is the last one of its slab
    reg lst, is7d, rinc;                                 // for the word in inr2: last of its slab, slab 7
    always @(posedge i_clk) begin
        inr <= i_in_data; inr2 <= inr; sn <= i_seam_num[5:0]; rl <= &row;
        is7d <= is7; rinc <= lst & is7d;
        if (i_rst) begin iv <= 0; wc <= 6'd1; sl <= 0; is7 <= 0; last <= 0; lst <= 0; rinc <= 0; row <= 0; pub <= 0; pubs <= 0; idn <= 0; end
        else begin
            iv <= i_in_valid & rdy & ~idn; idn <= idn | (lst & is7d & rl);      // last word of the image
            lst <= iv & last;
            if (al) pubs <= pub;
            if (iv) begin
                if (last) begin sl <= sl + 3'd1; is7 <= sl == 3'd6; end
                wc <= last ? 6'd1 : wc << 1; last <= ~last & (wc[4] | (is7 & wc[3]));
            end
            if (lst) pub <= ~pub;
            if (rinc) row <= row + 7'd1;
        end
    end
    // Up one edge after the reset, before the first word can come: the pin is later than one period after the edge, so a rise while the testbench already waits
    // would be seen one period late and the first word would be taken twice. The core is still in its initialization then; the first slab reaches it only six words later.
    always @(posedge i_clk) if (i_rst) rdy <= 1'b0; else rdy <= ~idn;
    assign iwd = {inr2[7:0], inr2[15:8], inr2[23:16], inr2[31:24]};                      // first pixel in the high byte
    assign hin = {iwd & {32{~is7d}}, is7d ? iwd : head[23:20], head[19:4]};
    // the core has taken the last slab 1.5 periods after pubs changed; the next aligned edge ends the input phase
    always @(posedge i_clk) oph <= ~i_rst & (oph | (al & idn & pubs == pub));
    // core side: pubs changes at an aligned edge, the slab is taken 1.5 periods later, at most 4.5 periods after nxq was loaded
    reg used;
    reg iwi, iwq; always @(posedge i_clk) if (i_rst) iwi <= 1'b0; else if (al) iwi <= pub != pubs;       // a slab was handed over at the last aligned edge
    reg [2:0] islab; reg [6:0] irow; reg indone, ilaunch;
    reg [7:0] ip0;
    wire inv = pubs != used, ieor = islab == 3'd7;
    always @(posedge clk) if (inv & islab == 0) ip0 <= nxq[7:0];
    always @(posedge clk)
        if (rst) begin used <= 0; iwq <= 0; islab <= 0; irow <= 0; indone <= 0; ilaunch <= 0; end
        else begin
            used <= pubs; iwq <= inv;
            ilaunch <= inv & islab == 0 & irow != 0;
            if (inv) begin islab <= islab + 3'd1; if (ieor) begin irow <= irow + 7'd1; indone <= &irow; end end
        end
    // ---------------------------------------------------------------- write-back / input / output entries, shared by both halves
    // Entry i: sd data in bank order, sa address, sm bank groups (six banks) that still have to be written, sv in use, sh half. Every group writes the first entry that needs it.
    // Bank group of lanes 6q..6q+5: q ^ pm(half, slab, row), so the free groups beside a read move around.
    localparam NE = 6;
    reg  [NE-1:0][23:0][7:0] sd;
    reg  [NE-1:0][9:0]    sa;
    reg  [NE-1:0][7:0]    sm;
    reg  [NE-1:0]         sv, sh, wse;                    // wse: entry that is written next, one-hot
    reg  [2:0]  rsv, fc, gc;                             // entries reserved or occupied: all, forward half, backward half
    wire        spush;
    function [1:0] pmk; input h; input [1:0] sl, r; pmk = sl ^ r ^ {h, 1'b0}; endfunction
    function [7:0] prm8; input [7:0] x; input [1:0] k; prm8 = {x[{2'd3 ^ k, 1'b0} +: 2], x[{2'd2 ^ k, 1'b0} +: 2], x[{2'd1 ^ k, 1'b0} +: 2], x[{k, 1'b0} +: 2]}; endfunction      // pairs of groups of three
    function [3:0] prm; input [3:0] x; input [1:0] k; prm = {x[2'd3 ^ k], x[2'd2 ^ k], x[2'd1 ^ k], x[k]}; endfunction
    wire        ipush = inv;
    wire [5:0]  svp = {|sm[5], |sm[4], |sm[3], |sm[2], |sm[1], |sm[0]};      // entries that still have to be written
    wire        shv = |sm;                               // something still has to be written

    wire [2:0] nwf; wire bdone;
    // Pre-trace: while a pass scans, bt already traces the column that is expected to win its join. If it does (same column and direction at row 64), the next pass starts
    // without a trace, even before the last ops of the join are compared (early). In that case it can be stopped (halt) within its first three cycles, when no op has got further than
    // stage 0: nothing has been written to a memory, a frontier register, the pixel store or a queue.
    reg         pa, early; reg [2:0] pct;                // a pre-trace is alive; this scan started before the join was decided; cycles since the start of a scan (7: stopped)
    wire        kstart, halt, launch, pstart;
    reg  [4:0]  wt0, wt1; reg [7:0] tq; reg wup, idle;
    wire cv, mis; wire [7:0] cp, jpos; wire [1:0] cd, jkd;
    // ---------------------------------------------------------------- fetch: bursts of slab reads, one burst per row and half
    reg  [1:0]       act;
    reg  [5:0]       nf, ng;                             // rows started
    reg              nf6;                                // forward rows 64..127, only while fwd
    reg  [7:0]       zmf, zmg;                           // window of each half, one bit per slab
    wire [3:0]       tzf = {|zmf[7:6], |zmf[5:4], |zmf[3:2], |zmf[1:0]}, tzg = {|zmg[7:6], |zmg[5:4], |zmg[3:2], |zmg[1:0]};     // pairs of slabs that it touches
    reg  [2:0]       tmf, tmg;
    reg              nx;                                 // half that starts next
    reg              bv, bh; reg [2:0] bs; reg [6:0] brow; reg bfirst; // running burst: next slab
    reg  [1:0]       kf, kg;                             // queue entries that the next burst reserves at its start
    // A row that writes three or more slabs takes two bursts. Burst 1 (np) only closes the hole: it reserves entry by entry, pauses while the queue is full,
    // and is invisible for the DP, the walls and the seam position. Burst 2 (ns) starts when all its writes have left the queue; it is a normal DP burst without a shift.
    reg              npf, npg, phf, phg;                 // the next burst is a burst 1 / a burst 2
    reg              bnp, bns, np_, ns_, np0, ns0, np1, ns1, np2, np3, npp;
    reg  [6:0]       orow; reg [2:0] osl; reg oact;
    wire [7:0]       fpos, gpos;
    wire             epend;
    reg              wne;                                // wfn != 0
    reg  [3:0]       wfn;                                // wall records waiting for the wall port: no new row while there are more than two
    reg  [11:7]       wge; wire [6:2] wlm; wire wqok = ~|(wge & wlm);      // wge[k]: k or more ops wait for one macro; wlm: limit of this window pair, one-hot (wlim.v, from the exhaustive queue model)
    wire ws6; wlim u_wlim (.clk(clk), .zmf(zmf), .zmg(zmg), .lm(wlm), .s6(ws6), .solo(solo));
    // Staggered start. solo: only one half may start rows; gl: G came first, its slots of the pixel store stay; l2: the other half is traced;
    // rsq: F needs a slot that G uses, so it waits for the end of G. In solo the row spacing is 6: the queue test of a row uses the position of the row before if it comes earlier.
    wire [2:0] spc = (ws6 | solo) ? 3'd5 : 3'd4;                  // row spacing 6 or 5
    // One free cycle after a burst while an edge word is on its way, so that the wall reads cannot keep the port busy.
    localparam       dns = 1'b1;
    // P3: the first wall mismatch of a scan stops all starts. When the pipe and the queues are empty (rs), the violated half starts again at row 0 with the wider window;
    // the other half goes on, or starts again too if the pixel store cannot keep its slots. Rows that were already shifted run as in a burst 2 (ns): no shift; also no edge word and no step of the position.
    wire rs = 1'b0, olf = 1'b0, olg = 1'b0, o1 = 1'b0, o2 = 1'b0, blk = 1'b0;
    wire ecm;                                            // an edge word is on its way
    wire scan = (st == S_IN) | (st == S_SCAN);
    // conditions of the cold pass, one cycle old: the input word counter must be near the start of a slab, so a burst never fills the queues
    wire cfd = indone ? (~shv & ~epend & tmf==0) : ilaunch;
    wire cgd = indone & ~shv & ~epend;
    wire gapx = ws6 & wge[7];                            // rows that bunch up fill the queue of the wall records, that stops all starts for about 14 cycles
    reg  ccf, ccg, rdf, rdg, rmf, rmg;                   // cold pass ready; row spacing done; room in the write-back queue
    wire start, pick;
    always @(posedge clk)
        if (rst) begin ccf <= 0; ccg <= 0; rdf <= 0; rdg <= 0; end
        else begin
            ccf <= (~cold | cfd) & (~blk | phf); ccg <= (~cold | cgd) & (~blk | phg);      // P3: a stopped half must not keep pick from a burst 2 of the other one
            rdf <= wqok & ~(dns & bv & (ecm | epend | gapx)) & ~(start & ~pick) & (tmf[2:1] == 0) & (~phf | fc == 0);
            rdg <= wqok & ~(dns & bv & (ecm | epend | gapx)) & ~(start &  pick) & (tmg[2:1] == 0) & (~phg | gc == 0);
        end
    // Pixel store: 5 slots of one zone. The forward half uses slot = zone; a zone that both halves have goes to slot 4 or a free slot for the backward half.
    // More than five zones: first all forward rows, then the backward rows. Fixed for a scan, stable long before its first op is in stage 3.
    reg  [1:0]       ran;                                // halves of this scan
    reg              seq;
    reg  [7:0]       pfv; reg [3:0] pgv;                 // slabs whose row 63 / zones whose row 64 is still in the store at the join
    reg  [3:0][4:0]  gmap;                               // slot of a zone of the backward half, one-hot
    wire [3:0]       zcf = tzf & {4{&ran}} & tzg, zfr = ~(tzf | tzg);
    function [2:0] zge; input [3:0] z; zge = {&z, (z[0] & z[1] & (z[2] | z[3])) | (z[2] & z[3] & (z[0] | z[1])), (z[0] & z[1]) | (z[2] & z[3]) | ((z[0] | z[1]) & (z[2] | z[3]))}; endfunction      // at least 4, 3, 2 zones
    wire [2:0]       zn1 = zge(tzf), zn2 = zge(tzg);
    wire [3:0]       zfr1 = zfr & (~zfr + 4'd1);
    always @(posedge clk) begin
        glp <= gl & ~launch; glh <= glp & gl & ~launch; sqg <= gl & sqc; if (launch) seq <= 1'b0; else if (l2 & ~gl) seq <= 1'b1; else seq <= &ran & ((zn1[2] & zn2[0]) | (zn1[1] & zn2[1]) | (zn1[0] & zn2[2])) & ~fwd & ~gl;
        pfv <= zmf & {8{ran[0] & ~seq & ~fwd}}; pgv <= tzg & {4{ran[1] & ~fwd & ~rsq}};
        if (~glh) for (i = 0; i < 4; i = i + 1)
            gmap[i] <= sqg ? 5'd1 << i : (fwd | seq | ~zcf[i]) ? 5'd1 << i : |(zcf & ((4'd1 << i) - 4'd1)) ? {1'b0, zfr1} : 5'd16;
    end
    wire condf = act[0] & ccf, condg = act[1] & ccg & ~(seq & act[0]);
    assign pick = (nx ? condg : condf) ? nx : ~nx;
    assign start = scan & ~bv & (pick ? condg & rdg & rmg : condf & rdf & rmf);
    wire bok = ~bnp | ~(rsv[2] & rsv[1]);                // fewer than six
    reg ffs, ffg; always @(posedge clk) begin ffs <= bdone; ffg <= bdone; end           // first cycle after a trace: kf, npf are not ready yet
    wire npf_ = ffs ? nwf[2] : npf; wire [1:0] kf_ = ffs ? nwf[1:0] : kf; wire [2:0] nwg; wire npg_ = ffg ? nwg[2] : npg; wire [1:0] kg_ = ffg ? nwg[1:0] : kg;
    wire inp = bv ? bnp : (pick ? npg_ : npf_) & shift & ~out, ins = bv ? bns : (pick ? phg : phf) & ~out;

    reg [2:0] reserved;
    reg [3:0] ack_prev;
    reg [1:0] put; reg [3:0][3:0] gsx; wire [3:0] gs = gsx[0]; reg avc;
    reg [3:0] tag,ack,ackc;
    wire [3:0] delta=ackc ^ ack_prev;
    wire [2:0] released={2'b0,delta[0]}+delta[1]+delta[2]+delta[3];
    wire oiss=out & oact & (reserved<5 | (|released));
    always @(posedge clk) begin
        if(rst) begin reserved<=0; ack_prev<=0; end
        else begin reserved<=reserved+oiss-released; ack_prev<=ackc; end
    end
    wire iss = start | (bv & bok) | oiss;
    wire ih = out ? orow[6] : bv ? bh : (pick | nf6);
    reg  [7:0] s1fo; reg [3:0] s0go;                     // s1f one-hot, pair of slabs of s0g one-hot: for the bank test
    reg  [2:0] s0f, s0g, s1f;                            // first slab of each window; second slab of the forward window (= first + 1, a piece has at least two slabs)
    reg  [7:0] bz;                                       // window of the running burst
    wire [2:0] isl = out ? osl : bv ? bs : pick ? s0g : s0f;
    wire [6:0] irw = out ? orow : bv ? brow : pick ? {1'b1, ~ng} : {nf6, nf};
    wire ifst = out ? (osl == 3'd0) : ~bv;
    reg  [7:0] bup;                                      // window slabs after bs
    wire blst = ~|bup;
    wire [2:0] s1g = {s0g[2:1], 1'b1};
    function [2:0] fsl; input [7:0] z; fsl = z[0] ? 3'd0 : z[1] ? 3'd1 : z[2] ? 3'd2 : z[3] ? 3'd3 : z[4] ? 3'd4 : z[5] ? 3'd5 : z[6] ? 3'd6 : 3'd7; endfunction
    function [2:0] fsn; input [7:0] z; fsn = z[0] ? 3'd1 : z[1] ? 3'd2 : z[2] ? 3'd3 : z[3] ? 3'd4 : z[4] ? 3'd5 : z[5] ? 3'd6 : 3'd7; endfunction      // fsl + 1
    function [7:0] fno; input [7:0] z; fno = {~|z[5:0], z[5] & ~|z[4:0], z[4] & ~|z[3:0], z[3] & ~|z[2:0], z[2] & ~|z[1:0], z[1] & ~z[0], z[0], 1'b0}; endfunction      // fsn one-hot
    function [3:0] fpo; input [7:0] z; fpo = {~|z[5:0], |z[5:4] & ~|z[3:0], |z[3:2] & ~|z[1:0], |z[1:0]}; endfunction                                                  // fsl / 2 one-hot
    function [4:0] wsl; input [7:0][4:0] ww; input [7:0] o; integer k; begin wsl = 5'd0; for (k = 0; k < 8; k = k + 1) wsl = wsl | ({5{o[k]}} & ww[k]); end endfunction
    function [7:0] fst1; input [7:0] z; fst1 = z & (~z + 8'd1); endfunction
    reg  [7:0] bno;                                      // next slab, one-hot: the first one of bup
    wire [7:0] bif = zmf & (8'hfe << s1f), big = zmg & (8'hfe << s1g);
    reg  [7:0][7:0] ugw; always @(posedge clk) for (i = 0; i < 8; i = i + 1) ugw[i] <= ug(w[i]);      // bank groups of a slab; w does not change while rows start
    function [7:0] usl4; input [7:0][7:0] ww; input [7:0] o; integer k; begin usl4 = 8'd0; for (k = 0; k < 8; k = k + 1) usl4 = usl4 | ({8{o[k]}} & ww[k]); end endfunction
    wire [2:0] bnx = {|bno[7:4], |(bno & 8'hcc), |(bno & 8'haa)};
    // Join reads: 16 slots in a row, for every slab row 64 and then row 63, unless the row is in the pixel store. The first one is in stage 3 when the join starts.
    reg        jq, jrun; reg [3:0] jc; reg [2:0] jqs; reg jqo; reg jr_, jr0, jr1, jr2;
    reg        jwt; always @(posedge clk) jwt <= seq & |(svp & ~sh);
    wire       jgo = st == S_DRN & dc == 4'd0 & ~jwt;
    always @(posedge clk) begin w03 <= zmf == 8'h03; w06 <= zmf == 8'h06; end
    always @(posedge clk) w07 <= zmf == 8'h07;            // zmf is stable during the whole pass
    wire [3:0] jcn = jgo ? 4'd0 : jc + 4'd1;
    always @(posedge clk) if (rst) begin jrun <= 1'b0; jq <= 1'b0; jr_ <= 1'b0; jr0 <= 1'b0; jr1 <= 1'b0; jr2 <= 1'b0; end
        else begin
            jrun <= (jgo | (jrun & ~&jc)) & ~rpl_;
            jq <= (jgo | (jrun & ~&jc)) & ~rpl_ & ~(jcn[0] ? pfv[jcn[3:1]] : pgv[jcn[3:2]]);
            jr_ <= jq; jr0 <= jr_; jr1 <= jr0; jr2 <= jr1;
        end
    always @(posedge clk) begin jc <= jcn; jqs <= jcn[3:1]; jqo <= jcn[0]; end
    // op register: the memory port sees an op one cycle after it was chosen
    reg        ov_, oh_, ofs; reg [2:0] os_; reg [6:0] orw_; reg [7:0] oz_;
    always @(posedge clk) if (rst | halt) ov_ <= 0; else ov_ <= iss;
    always @(posedge clk) begin oh_ <= jq ? ~jqo : ih; os_ <= jq ? jqs : isl; orw_ <= jq ? {~jqo, {6{jqo}}} : irw; ofs <= ifst; oz_ <= out ? 8'hff : bv ? bz : pick ? zmg : zmf; end
    wire olst = ~|(oz_ & (8'hfe << os_));
    wire olw = |(~{oz_[6:0], 1'b1} & (8'd1 << os_));     // slab before not in the window
    wire orw = |(~{1'b1, oz_[7:1]} & (8'd1 << os_));     // slab behind not in the window

    function [2:0] nwr; input [2:0] s, tt; reg [3:0] d; begin d = (s <= tt) ? {1'b0, tt} - {1'b0, s} + 4'd1 : {1'b0, s} - {1'b0, tt}; nwr = (d[3:2] != 0 | &d[1:0]) ? 3'b101 : {1'b0, d[1:0]}; end endfunction   // {three or more, entries}
    assign nwf = nwr(fpos[7:5], t); assign nwg = nwr(gpos[7:5], t);
    always @(posedge clk) begin
        {npf, kf} <= nwf & {3{~phf & ~olf}}; {npg, kg} <= nwg & {3{~phg & ~olg}};
        if (start) begin bs <= pick ? s1g : s1f; bup <= pick ? big : bif; bno <= pick ? fst1(big) : fst1(bif); bz <= pick ? zmg : zmf; bh <= pick | nf6; brow <= irw; bnp <= inp; bns <= ins; end else if (bv & bok) begin bs <= bnx; bup <= bup & ~bno; bno <= fst1(bup & ~bno); end
    end

    // ---------------------------------------------------------------- tokens of stages 0..3
    reg        v0, v1, v2, v3, h0, h1, h2, h3, fs0, fs1, lst0, lst1, lst2, lst3, lw0, lw1, lw2, lw3, rw0, rw1, rw2, rw3, f00, f01, f02, f03;
    reg  [2:0] s0, s1, s2, s3;
    reg  [6:0] r0, r1, r2, r3;
    wire       adv3;
    always @(posedge clk) if (rst | halt) begin v0 <= 0; v1 <= 0; v2 <= 0; v3 <= 0; end
        else begin v0 <= ov_; v1 <= v0; v2 <= v1; v3 <= v2 | (v3 & ~adv3); end
    always @(posedge clk) begin
        np_ <= inp; ns_ <= ins; np0 <= np_; ns0 <= ns_; np1 <= np0; ns1 <= ns0; np2 <= np1; if (v2) np3 <= np2;
        h0 <= oh_; s0 <= os_; r0 <= orw_; fs0 <= ofs; lst0 <= olst; lw0 <= olw; rw0 <= orw; f00 <= oz_[0];
        h1 <= h0; s1 <= s0; r1 <= r0; fs1 <= fs0; lst1 <= lst0; lw1 <= lw0; rw1 <= rw0; f01 <= f00;
        h2 <= h1; s2 <= s1; r2 <= r1; lst2 <= lst1; lw2 <= lw1; rw2 <= rw1; f02 <= f01;
        if (v2) begin h3 <= h2; s3 <= s2; r3 <= r2; lst3 <= lst2; lw3 <= lw2; rw3 <= rw2; f03 <= f02; end
    end

    // ---------------------------------------------------------------- image SRAM: bank = lane (rows 0..63) or 23 - lane (rows 64..127)
    reg  [7:0][9:0] ia;                                  // one address per 6 macros
    reg  [23:0]     icen;                                 // one flop per SRAM (TA #998922): three macros on one flop cost 0.2 ns in front of CEN
    reg  [7:0]      iwen;
    wire [23:0][7:0] idd;                                // straight from the entries: an entry is not overwritten before the second edge after its last group was chosen (wse looks at sv, one cycle old)
    wire [23:0][7:0] iq;
    reg  [23:0][7:0] qr;
    function [7:0] g3; input [23:0] m; integer k; for (k = 0; k < 8; k = k + 1) g3[k] = |m[3*k +: 3]; endfunction          // groups of 3 banks
    wire wd_ld;                                          // output pass: queue head moves to idd
    // a group is chosen while it is free in the next cycle; address and data move one cycle later
    function [7:0] ug; input [4:0] x; ug = {x > 5'd21, x > 5'd18, x > 5'd15, x > 5'd12, x > 5'd9, x > 5'd6, x > 5'd3, 1'b1}; endfunction   // groups of x lanes
    reg  [7:0] urd;                                      // bank groups of slab bs
    wire [1:0] bk = brow[1:0] ^ {bh, 1'b0};
    reg  [7:0] usn; always @* begin usn = 8'h0; for (i = 0; i < 8; i = i + 1) usn = usn | ({8{bno[i]}} & prm8(ugw[i], i[1:0] ^ bk)); end      // next slab: decode first, bno is late
    wire [7:0] usf = prm8((usl4(ugw, s1fo)), pmk(nf6, s1f[1:0], nf[1:0])), usg = prm8((usl4(ugw, {s0go[3], 1'b0, s0go[2], 1'b0, s0go[1], 1'b0, s0go[0], 1'b0})), pmk(1'b1, s1g[1:0], ~ng[1:0]));
    always @(posedge clk) if (start) urd <= pick ? usg : usf; else if (bv & bok) urd <= usn;
    wire bsd = bv & ~bnp & ~out;                         // burst 1 may pause: not used
    wire [7:0] sfa = {8{~jq & ~out}}, sfb = {8{bsd}} & ~urd;      // groups that may write without / with a read (iss is late: both cases are ready before it)
    wire [NE-1:0][7:0] sgt, sga, sgb; wire [NE-1:0] sda, sdb;       // groups that an entry gets; it gets the last one
    reg  [NE-1:0][7:0] usl;                               // the same one cycle later
    wire [7:0] ua;                                       // group writes
    generate for (g = 0; g < NE; g = g + 1) begin : ENT
        wire [7:0] low; if (g == 0) assign low = 8'd0; else assign low = ENT[g-1].low | sm[g-1];
        wire [7:0] fst_ = sm[g] & ~low;
        assign sga[g] = fst_ & sfa, sgb[g] = fst_ & sfb, sgt[g] = iss ? sgb[g] : sga[g];
        assign sda[g] = |sm[g] & ~|(sm[g] & (~sfa | low)); assign sdb[g] = |sm[g] & ~|(sm[g] & (~sfb | low));
        always @(posedge clk) usl[g] <= iss ? sgb[g] & {8{~rst}} : sga[g] & {8{~rst}};
    end
    for (g = 0; g < 8; g = g + 1) begin : IADG
        reg uaq; assign ua[g] = uaq;                     // = some usl[*][g]: the first entry that waits for a group always gets it
        always @(posedge clk) uaq <= ~rst & (sm[0][g] | sm[1][g] | sm[2][g] | sm[3][g] | sm[4][g] | sm[5][g]) & (iss ? sfb[g] : sfa[g]);
        reg [9:0] wad; always @* begin wad = 10'd0; for (i = 0; i < NE; i = i + 1) wad = wad | ({10{usl[i][g]}} & sa[i]); end
        always @(posedge clk) iwen[g] <= ~ua[g];
        always @(posedge clk) ia[g] <= ({10{~ua[g]}} & {orw_, os_}) | wad;
    end
    for (g = 0; g < 24; g = g + 1) begin : IMG
        sram_1024x8_t13 u_img (.Q(iq[g]), .CLK(clk), .CEN(icen[g]), .WEN(iwen[g/3]), .A(ia[g/3]), .D(idd[g]));
        always @(posedge clk or posedge i_rst) if (i_rst) icen[g] <= 1'b1; else if (rst) icen[g] <= 1'b1; else icen[g] <= ~(ov_ | jr_ | ua[g/3]);
        reg [7:0] wdt; always @* begin wdt = 8'd0; for (i = 0; i < NE; i = i + 1) wdt = wdt | ({8{usl[i][g/3]}} & sd[i][g]); end
        reg [7:0] idq; always @(posedge clk) idq <= wdt; assign idd[g] = idq;      // nothing between the flop and the SRAM
    end
    endgenerate
    always @(posedge clk) if (v1 | jr1) qr <= iq;

    // ---------------------------------------------------------------- stage 2 -> 3: mirror back, removal mask
    wire [23:0][7:0] a2;
    reg  [23:0][7:0] rr;
    reg  [7:0]  ap;                                      // seam position of the current row
    reg  [4:0]  ws1;                                     // width of the slab in stage 1 (w does not change while an op is in stage 0 or 1)
    always @(posedge clk) ws1 <= w[s0];
    reg  [4:0]  wl2, wtop, wtm;                          // last lane of the slab, of slab 7, the lane before it
    reg         teq2, sh_;                               // slab == t
    reg         lreg, rreg, hit2;                        // slab right / left of (or at) the seam, to be shifted; slab of the seam
    wire        fstep = v1 & fs1 & ~h1 & shift & ~np1 & ~o1, gstep = v1 & fs1 & h1 & shift & ~np1 & ~o1;
    wire [7:0]  apn = (v1 & fs1) ? (h1 ? gpos : fpos) : ap;
    always @(posedge clk) begin
        ap <= apn;
        lreg <= shift & ~ns1 & ~o1 & (apn[7:5] <= s1) & (s1 <= t); rreg <= shift & ~ns1 & ~o1 & (s1 > t) & (s1 <= apn[7:5]); hit2 <= apn[7:5] == s1;
        wl2 <= ws1 - 5'd1; wtop <= w[7] - 5'd1; wtm <= w[7] - 5'd2; teq2 <= s1 == t; sh_ <= shift;
    end
    // an edge word is on its way: from the cycle after stage 2 of the row until it is in ep
    wire el2 = sh_ & ~o2 & (ap == 8'd0 | (ap[7:5] == 3'd7 & (ap[4:0] == wtop | ap[4:0] == wtm)));
    reg  [3:0] ecs;
    always @(posedge clk) if (rst) ecs <= 0; else ecs <= (v2 & el2 & (s2 == 3'd7) & (~f02 | lw2 | epend)) ? 4'hf : ecs << 1;
    assign ecm = ecs[3];
    reg  [23:0] chg2, chg3, lo3;
    reg         f64;                                     // row 64 of the forward DP: reads the F registers, writes the G registers
    always @(posedge clk) if (v2) f64 <= fwd & h2 & r2[5:0] == 0;
    reg         left3, rg3, sh3, sht3, dl3, el3;      // sht3: sh3 without the rows that run a second time in this scan (P3): the held values of the DP have already moved
    reg [7:0] sel3;
    always @* for (i = 0; i < 24; i = i + 1)
        chg2[i] = ((lreg & (~hit2 | i >= ap[4:0])) | (rreg & (~hit2 | i <= ap[4:0]))) & (i <= wl2) & ~(teq2 & i == wl2);
    reg  [1:0] rk2; always @(posedge clk) rk2 <= pmk(h1, s1[1:0], r1[1:0]);
    generate for (g = 0; g < 24; g = g + 1) begin : MIR assign a2[g] = qr[6 * ((g / 6) ^ rk2) + g % 6]; end endgenerate
    always @(posedge clk) if (v2 | jr2) begin rr <= a2; lo3 <= dec(wl2) & 24'hffffe0; end
    always @(posedge clk) if (v2) begin
        chg3 <= chg2; left3 <= lreg; rg3 <= lreg | rreg; sh3 <= sh_ & teq2; sel3 <= 8'd1 << s2;
        dl3 <= sh_ & ~o2 & (ap[7:5] == 3'd7) & (ap[4:0] == wtop);
        el3 <= el2; sht3 <= sh_ & teq2 & ~o2;
    end

    // ---------------------------------------------------------------- stage 3 -> p: close the hole (or load row 64 for the join)
    reg         jgs;
    reg         jv, jhi; reg [2:0] js;                   // join op enters stage p (every slab twice: lower and upper lanes)
    reg  [7:0]  jsel;                                    // its slab, one-hot, 0 when there is none
    wire [23:0][7:0] pg;
    wire [23:0][7:0] xn;
    reg  [23:0][7:0] Xp;
    reg  [7:0]  pol;
    reg         vp, hp, lwp, rwp, shp, f0p, dlp, elp, joinp, ip, rgp;
    reg  [2:0]  sp;
    reg  [6:0]  rp;
    reg  [23:0] lnp; reg [7:0] wmp;
    reg  [7:0]  sfp, sgr;                                // one-hot slab, per half (join: only sfp)

    // efr[k]: mailbox slot put + k is empty (tag == ackc), decided one core edge earlier with the values put, tag and ackc get at the same edge (as avc)
    reg  [1:0] efr;
    assign adv3=v3 & (v2 | (lst3 & (~out | (vp ? efr[1] : efr[0]))));
    generate for (g = 0; g < 24; g = g + 1) begin : XN
        wire [7:0] lsh = (g == 23) ? a2[0] : lo3[g] ? a2[0] : rr[(g + 1) % 24];
        wire [7:0] rsh = (g == 0) ? pol : rr[(g + 23) % 24];
        assign xn[g] = (jv & ~jgs) ? pg[g] : (jv | ~chg3[g]) ? rr[g] : left3 ? lsh : rsh;
    end endgenerate
    // lanes that really change: both shift directions compare the same neighbour pairs; the lane that gets a pixel of the next / previous slab always counts as changed
    wire [22:0] ne3; wire [23:0] cw3;                    // lane g differs from lane g + 1
    reg [7:0] polx;
    generate for (g = 0; g < 23; g = g + 1) begin : NEQ assign ne3[g] = rr[g] != rr[g+1]; end
    for (g = 0; g < 24; g = g + 1) begin : CWR
        wire nl, nr;
        if (g < 23) assign nl = lo3[g] | ne3[g]; else assign nl = 1'b1;
        if (g > 0)  assign nr = ne3[g-1];        else assign nr = 1'b1;
        assign cw3[g] = chg3[g] & (left3 ? nl : nr);
    end endgenerate
    always @* begin polx = 0; for (i = 0; i < 24; i = i + 1) polx = polx | ({8{lo3[i]}} & rr[i]); end
    reg [2:0] jss; reg [4:0] jwl; wire [23:0] jln = dec(jwl - 5'd1) & 24'hffffe0;       // current join slab and its last lane; js is stable for two cycles
    always @(posedge clk) if (~jv | jhi) begin jwl <= w[js]; jss <= js; end
    reg  [4:0] wl3; always @(posedge clk) if (v2) wl3 <= wl2;
    wire [4:0] wc3 = wl3 + {4'd0, ~sh3};                 // pixels of the slab after the removal
    always @(posedge clk) if (rst) begin vp <= 0; joinp <= 0; end else begin vp <= adv3 | jv; joinp <= jv; end
    wire [7:0]  jsn = (st != S_JOIN) ? 8'd0 : ~jv ? 8'd1 : jhi ? jsel << 1 : jsel;
    // select of the pixel store: a scan op in stage p; in the join row 64 (into Xp) and one cycle later row 63 (into pu4) of the same slab
    function [9:0] slot; input [7:0] s; input [3:0][4:0] m; integer k, q; begin slot = 0; for (k = 0; k < 4; k = k + 1) for (q = 0; q < 5; q = q + 1) slot[2*q +: 2] = slot[2*q +: 2] | (s[2*k +: 2] & {2{m[k][q]}}); end endfunction
    reg  [9:0]  psr, psw, psn;             // psr: read select, 0 in the first row of a half (nothing stored yet); psw: write select
    reg  nf3; always @(posedge clk) if (v2) nf3 <= ~(h2 ? &r2[5:0] & ~fwd : ~|r2[5:0]);     // op in stage 3 is not in the first row of its half
    // o3: the op in stage 3 belongs to a pass for the high digits of a slow pass: it reads zeros from the pixel store
    reg  o3; always @(posedge clk) if (rst | ~slo) o3 <= 1'b0; else if (adv3 & s3 == 3'd7) o3 <= ~o3;
    wire [9:0] pss = (h3 & ~f64) ? slot(sel3, gmap) : {2'b00, sel3};
    reg         jfs, jrs;                                // jgs, jfs, jrs: from the image memory: row 64 of the slab in stage 3, row 63 of the slab in stage p, row 64 of the slab behind it
    wire [7:0]  pfs = pfv, pgs = {{2{pgv[3]}}, {2{pgv[2]}}, {2{pgv[1]}}, {2{pgv[0]}}};
    wire [7:0]  jnx = {jsel[6:0], 1'b0};
    always @(posedge clk) begin
        // Four sources that never overlap, so no decoding of st: a scan op (v3), row 63 of a join slab (jsel is 0 outside the join), row 64 of the next slab
        // (psn holds just that while jhi is 1), row 64 of slab 0 (needed in the cycle before jv rises; in other cycles without an op nobody uses the read)
        psr <= pss & {10{v3 & nf3 & ~o3}} | {2'b00, jsel & pfs & {8{~jhi}}} | psn & {10{jhi}} | {10{~v3 & ~jv}} & {5{1'b0, pgv[0]}} & {1'b0, gmap[0][4], 1'b0, gmap[0][3], 1'b0, gmap[0][2], 1'b0, gmap[0][1], 1'b0, gmap[0][0]};
        psw <= pss;
        psn <= slot(jnx & pgs, gmap); jgs <= |(jsn & ~pgs); jfs <= jv & |(jsel & ~pfs); jrs <= |(jnx & ~pgs);
    end
    always @(posedge clk) sgr <= jsn | (sel3 & {8{adv3 & h3 & ~f64 & ~jv}});     // backward op at stage p, or join op at stage 3
    always @(posedge clk) if (adv3 | (jv & ~jhi)) Xp <= xn;
    always @(posedge clk) if (adv3 | jv | bq) begin           // bq: slab and last lane for the predictor
        pol <= polx; ip <= jhi;
        hp <= h3 & ~jv; sp <= (jv | bq) ? jss : s3; rp <= r3; lwp <= lw3 & ~jv; rwp <= rw3 & ~jv; f0p <= f03; dlp <= dl3; elp <= el3; shp <= sht3 & ~jv; rgp <= rg3 & ~jv; npp <= np3 & ~jv;
        lnp <= ((jv | bq) ? jln : sh3 ? {1'b0, lo3[23:1]} : lo3) & 24'hffffe0;      // lanes 0 to 4: constant
        sfp <= jv ? jsel : sel3 & {8{~h3 | f64}};
        wmp <= out ? {3'd0, wc3} : g3(cw3);     // output pass (it removes the last seam): pixels of the slab
    end

    // queues
    // decided at stage 3, so the queue enables come straight from flops. shift and out do not change while an op is in stage 3 or p
    reg  wrf, wrg, rlf, rlg;                             // write of the F / G half (a full queue must not see the other half's data); reserved but nothing to write
    wire wr3 = adv3 & ~jv & (out | (shift & |chg3)), rl3 = adv3 & ~jv & shift & ~out & ~|chg3 & (np3 | rg3);
    always @(posedge clk) if (rst) begin wrf <= 0; wrg <= 0; rlf <= 0; rlg <= 0; end
        else begin wrf <= wr3 & (~h3 | out); wrg <= wr3 & h3 & ~out; rlf <= rl3 & ~h3; rlg <= rl3 & h3; end
    wire        any = (|wmp) | out;                      // something to write
    assign spush = ipush | ((wrf | wrg) & any & ~out);
    reg         rnf, rng;                                // entries given back, one cycle later
    always @(posedge clk) if (rst) begin rnf <= 0; rng <= 0; end else begin rnf <= rlf | (wrf & ~any); rng <= rlg | (wrg & ~any); end
    wire iw = inv;
    // the queue takes input words until the image is in, write-backs afterwards: the static flag selects the data, not the arrival of the word
    wire insl = ~indone, enq = (iwi & ~iwq) | wrf | wrg;      // iwi & ~iwq = inv, from flops of its own: nxq may be half a period old at any other edge
    reg  [1:0] wpk;                                       // permutation of the entry at stage p; the output pass keeps the lanes in order
    always @(posedge clk) if (out) wpk <= 2'd0; else if (insl) wpk <= pmk(irow[6], islab[1:0], irow[1:0]); else if (adv3) wpk <= pmk(h3, s3[1:0], r3[1:0]);
    reg  [3:0][3:0] wpo; wire [1:0] wpn = out ? 2'd0 : insl ? pmk(irow[6], islab[1:0], irow[1:0]) : pmk(h3, s3[1:0], r3[1:0]);      // wpo[b][k]: bank group b takes lane group k = b ^ wpk
    always @(posedge clk) if (out | insl | adv3) for (i = 0; i < 4; i = i + 1) wpo[i] <= 4'd1 << (i[1:0] ^ wpn);
    reg  [3:0] insq; always @(posedge clk) insq <= {4{insl}};      // four copies, one cycle late: the first write-back comes long after the last input word
    wire [23:0][7:0] sdi;
    generate for (g = 0; g < 24; g = g + 1) begin : QD
        wire [7:0] ib = nxq[8*g +: 8];
        assign sdi[g] = insq[g/6] ? ib : Xp[g];
        wire [7:0] sdp = ({8{wpo[g/6][0]}} & sdi[g%6]) | ({8{wpo[g/6][1]}} & sdi[6 + g%6]) | ({8{wpo[g/6][2]}} & sdi[12 + g%6]) | ({8{wpo[g/6][3]}} & sdi[18 + g%6]);
        for (genvar e = 0; e < NE; e = e + 1) begin : E
            if (e < 4) begin : B always @(posedge clk) if (out ? wrf & put == e : enq & wse[e]) sd[e][g] <= sdp; end
            else       begin : B always @(posedge clk) if (enq & wse[e]) sd[e][g] <= sdp; end
        end
    end endgenerate
    wire [7:0]  qm = insl ? 8'hff : prm8(wmp, wpk);
    wire [9:0]  qa = insl ? {irow, islab} : {rp, sp};
    reg [NE-1:0] zr; reg wdn;                  // zr = sv & no group left, wdn = |zr, both from flops. Completely written; one of them is given back per cycle (zp)
    wire [NE-1:0] zp = zr & (~zr + 6'd1);
    wire wmo = |(zr & ~zp), wda = ~rst & (wmo | (|sda)), wdb = ~rst & (wmo | (|sdb));      // a: no read in the next cycle, b: with a read
    wire [NE-1:0] zra = {NE{~rst}} & ((zr & ~zp) | sda), zrb = {NE{~rst}} & ((zr & ~zp) | sdb);
    reg  [NE-1:0][7:0] sma, smb; always @* for (i = 0; i < NE; i = i + 1) begin sma[i] = {8{~rst}} & ((spush & wse[i]) ? qm : sm[i] & ~sga[i]); smb[i] = {8{~rst}} & ((spush & wse[i]) ? qm : sm[i] & ~sgb[i]); end
    wire [NE-1:0] sfe = ~sv & ~({NE{spush}} & wse);       // free now and not taken in this cycle
    always @(posedge clk) begin
        for (i = 0; i < NE; i = i + 1) begin
            if (enq & wse[i]) begin sa[i] <= qa; sh[i] <= insl ? irow[6] : wrg; end
            begin sv[i] <= ~rst & ((spush & wse[i]) | (sv[i] & ~zp[i])); sm[i] <= iss ? smb[i] : sma[i]; end
        end
        wse <= rst ? 6'd1 : sfe & (~sfe + 6'd1);
        zr <= iss ? zrb : zra; wdn <= iss ? wdb : wda;      // a new entry always has a group to write
    end
    // reserved entries: all sums are ready early, the start decision only selects. rc: entries given back in this cycle (0 to 2)
    wire wrnn = rnf | rng;
    wire [2:0] rb = rsv - {2'd0, wdn} - {2'd0, wrnn}, rb1 = rb + 3'd1, rbf = rb + {1'b0, kf_}, rbg = rb + {1'b0, kg_};      // ffs: first cycle of a scan, rb is 0
    wire fst = shift & ~out & start & ~pick, gst = shift & ~out & start & pick;                              // a row starts
    wire fin = shift ? bv & bnp & bok & ~bh : ipush & ~irow[6], gin = shift ? bv & bnp & bok & bh : ipush & irow[6];    // one entry
    // per half, only for the start of burst 2: counted down one cycle later
    reg  [1:0] fcd, gcd; wire [2:0] fcb = fc - {1'b0, fcd}, gcb = gc - {1'b0, gcd}, fc1 = fcb + 3'd1, gc1 = gcb + 3'd1, fck = fcb + {1'b0, kf_}, gck = gcb + {1'b0, kg_};
    always @(posedge clk)
        if (rst | halt) begin rsv <= 0; fc <= 0; gc <= 0; fcd <= 0; gcd <= 0; end    // halt: the entries are empty, only reservations of the stopped scan
        else begin
            rsv <= fst ? rbf : gst ? rbg : (fin | gin) ? rb1 : rb;
            fc <= fst ? fck : fin ? fc1 : fcb; gc <= gst ? gck : gin ? gc1 : gcb;
            fcd <= {1'b0, |(zp & ~sh)} + {1'b0, rnf}; gcd <= {1'b0, |(zp & sh)} + {1'b0, rng};
        end
    // room for the next row: rsv + k - entries given back <= 6; an entry that gets its last group in this cycle counts. After a reservation of burst 1 the sum is one cycle old.
    wire [3:0] wkf = {1'b0, rsv} + {2'b00, kf}, wkg = {1'b0, rsv} + {2'b00, kg}; wire wrn = ~(bv & bnp);
    wire wrc0 = ~wdn & ~wrnn, wrc2 = wdn & wrnn;
    wire wf5 = ~(wkf[3] | &wkf[2:0]), wf6 = ~wkf[3], wg5 = ~(wkg[3] | &wkg[2:0]), wg6 = ~wkg[3];      // <= 6, <= 7
    wire wff0 = wrc0 ? wf5 : wrc2 | wf6, wff1 = ~wrc0 | wf6, wgg0 = wrc0 ? wg5 : wrc2 | wg6, wgg1 = ~wrc0 | wg6;              // room without / with one wmo
    wire wsf = (nwf & {3{~phf & ~olf}}) == {npf, kf}, wsg = (nwg & {3{~phg & ~olg}}) == {npg, kg};      // the need of the next row changes in this cycle: wait
    wire wrs = (st != S_SCAN) | ~shift;
    wire rmga = wrs | (~(l2 & ~hsx) & wrn & wsg & (wda ? wgg1 : wgg0)), rmgb = wrs | (~(l2 & ~hsx) & wrn & wsg & (wdb ? wgg1 : wgg0));
    wire rmfa = wrs | (~(l2 & hsx) & wrn & wsf & (wda ? wff1 : wff0)), rmfb = wrs | (~(l2 & hsx) & wrn & wsf & (wdb ? wff1 : wff0));
    always @(posedge clk) begin rmf <= iss ? rmfb : rmfa; rmg <= iss ? rmgb : rmga; end

    // ---------------------------------------------------------------- wall / edge memory: 24-bit words, address {row, idx}
    reg  [2:0][9:0] wa; reg [2:0] wcen, wwen; reg [2:0][7:0] wdd; wire [23:0] wqi; reg [23:0] wq;
    wire        ev, rh; wire [1:0] rv; wire [2:0] rsl; wire [6:0] rrow, erow; wire [31:0] rec; wire [23:0] erec;
    reg  [1:0]  ep; reg [1:0][5:0] era; reg [1:0][23:0] erd;     // waiting edge words, one per half
    // Backward row r: word {r, i} in all three macros: 0 edge, 1..3 starts 2 4 6, 4..6 ends 1 3 5. Forward edge word: word 7 of backward row 64 + r.
    // Forward record of row r, 16 bits: start of slab s = place s-1, end of slab s = 6 + 3 * ((s-1) div 3) + (s mod 3); place k has bytes 2k, 2k+1; byte b is in macro b mod 3, word {r, b div 3}.
    // Every macro has its own address and writes whenever it does not read. One queue of ops, every macro goes through it at its own speed.
    // t = place mod 3: 0 = macros 0,1; 1 = macros 2,0; 2 = macros 1,2 (low byte first)
    function [2:0] mt; input [1:0] t; mt = t[1] ? 3'b110 : t[0] ? 3'b101 : 3'b011; endfunction
    function [2:0] hb; input [1:0] t; hb = t[1] ? 3'b100 : t[0] ? 3'b001 : 3'b010; endfunction          // macro with the high byte
    function [2:0] xw; input [1:0] t; xw = t[1] ? 3'b111 : t[0] ? 3'b001 : 3'b000; endfunction          // lowest bit of the word
    function [1:0] t3; input [2:0] s; t3 = s == 3'd2 | s == 3'd5 ? 2'd1 : s == 3'd3 | s == 3'd6 ? 2'd2 : 2'd0; endfunction     // (s - 1) mod 3
    function [1:0] n3; input [1:0] t; n3 = t[1] ? 2'd0 : t[0] ? 2'd2 : 2'd1; endfunction
    // Queue: wfq row, wfk {h, i, kinds}, wfa first byte per macro, wfs second byte: only one macro can have two, and the second one is always the high byte of the end record.
    localparam QN = 12;
    reg  [QN-1:0][5:0] wfq; reg [QN-1:0][5:0] wfk; reg [2:0][QN-1:0][7:0] wfa; reg [QN-1:0][7:0] wfs;
    reg  [2:0][QN-1:0] wfr; reg [2:0] wus;                  // per macro: read pointer, second byte
    wire [1:0] pts = t3(rsl), pte = n3(pts); wire [2:0] pms = mt(pts), pbs = hb(pts), pbe = hb(pte); wire pu = |rv & ~sl1;                               // last pass: nobody reads its records
   
    wire [5:0] pkd = {rh, rh ? (rsl[0] ? 3'd4 + rsl[2:1] : {1'b0, rsl[2:1]}) : {rsl > 3'd3, pts}, rv};
    reg  [2:0] wrm;                                      // the op in stage 1 reads these macros
    reg  [2:0][2:0] wri; reg wre;                        // word per macro; forward edge word
    wire       ed0 = s0 == 3'd0 | s0 == 3'd7;
    wire [1:0] rt0 = rw0 ? n3(t3(s0)) : t3(s0); wire [2:0] xw0 = xw(rt0);
    always @(posedge clk) if (rst) wrm <= 3'd0; else wrm <= {3{v0 & ((s0 == 3'd0) | (s0 == 3'd7 & ~f00) | lw0 | rw0) & ~out & ~np0}} &
        (ed0 ? {~s0[0], ~s0[0], s0[0]} : h0 ? 3'b111 : mt(rt0));      // edge word: slab 0 uses bytes 1 and 2, slab 7 byte 0
    always @(posedge clk) begin wre <= ed0 & ~h0; for (i = 0; i < 3; i = i + 1) wri[i] <= ed0 ? {3{~h0}} : h0 ? (s0[0] ? 3'd4 + s0[2:1] : {1'b0, s0[2:1]}) : {rw0, s0 > 3'd3, xw0[i]}; end
    wire       wrd = |wrm;
    reg  [1:0] wq1, wq2_, wq3; always @(posedge clk) begin wq1 <= rt0; wq2_ <= wq1; if (v2) wq3 <= wq2_; if (adv3 | jv) wtp <= wq3; end
    wire [2:0][11:7] wgl; wire [2:0] wgt2, wgt3, wne3, wst;                                // macro: ops wait, the oldest op is done
    reg  [2:0] whv;                                      // macro: its head register holds a byte to write
    wire [2:0][9:0] wha; wire [2:0][7:0] whd;            // address and byte of the oldest op for this macro
    wire       epop, wn8;
    // wfo: next free place, wfr: oldest op for this macro, both one-hot. The byte goes into a head register first, the port takes it from there.
    reg  [QN-1:0] wfo;
    generate for (g = 0; g < 3; g = g + 1) begin : WQ
        always @(posedge clk) for (i = 0; i < QN; i = i + 1) if (wfo[i] & pu)
            wfa[g][i] <= rh ? rec[8*g +: 8] : (rv[0] & pms[g]) ? (pbs[g] ? rec[15:8] : rec[7:0]) : pbe[g] ? rec[31:24] : rec[23:16];
        // The oldest op: fv there is one, fk its {h, i, kinds}, read ahead. An op pushed now is the oldest one next if nothing else is left.
        reg         fv; reg [5:0] fk, nk; reg [5:0] eq; reg [7:0] ea, es; wire [QN-1:0] w2 = {wfr[g][QN-2:0], wfr[g][QN-1]};
        always @* begin eq = 0; ea = 0; es = 0; nk = 0;
            for (i = 0; i < QN; i = i + 1) begin eq = eq | ({6{wfr[g][i]}} & wfq[i]); ea = ea | ({8{wfr[g][i]}} & wfa[g][i]); es = es | ({8{wfr[g][i]}} & wfs[i]); nk = nk | ({6{w2[i]}} & wfk[i]); end end
        assign wne3[g] = fv; wire [QN-1:0] w3 = {w2[QN-2:0], w2[QN-1]};      // one, two, three ops wait
        assign wgt2[g] = fv & ~|(w2 & wfo); assign wgt3[g] = fv & ~|((w2 | w3) & wfo);
        // wgl[k]: k ops or more, k = 7 to 11: the next free place is not one of the k-1 behind the oldest op
        for (genvar n = 7; n <= 11; n = n + 1) begin : GE wire [QN-1:0] m; for (genvar j = 0; j < QN; j = j + 1) begin : J wire [n-2:0] o; for (genvar p = 0; p < n - 1; p = p + 1) begin : P assign o[p] = wfr[g][(j + QN - 1 - p) % QN]; end assign m[j] = |o; end assign wgl[g][n] = fv & ~|(m & wfo); end
        wire [1:0]  ts = fk[3:2]; wire [2:0] ms = mt(ts), me = mt(n3(ts));
        wire        us = fk[0] & ms[g], ue = fk[1] & me[g], nd = fk[5] | us | ue, tw = ~fk[5] & us & ue & ~wus[g], sd = ue & (~us | wus[g]);    // start / end record has a byte here; a byte; a second one to come; end record
        wire        fr = ~whv[g] | (~wrm[g] & ~epop);                // the head is empty or leaves now
        assign wst[g] = fv & (~nd | (fr & ~tw));                     // an op without a byte for this macro takes no cycle of the port
        reg  [18:0] hd; wire [2:0] hx = xw(hd[8] ? n3(hd[10:9]) : hd[10:9]);
        assign wha[g] = {hd[18], hd[17:12], hd[18] ? hd[11:9] : {hd[8], hd[11], hx[g]}}; assign whd[g] = hd[7:0];
        always @(posedge clk) if (fr) hd <= {fk[5], eq, fk[4:2], sd, wus[g] ? es : ea};
        always @(posedge clk) begin if (wst[g] | ~fv) fk <= wgt2[g] ? nk : pkd;
            if (rst) begin wfr[g] <= 1; wus[g] <= 0; whv[g] <= 0; fv <= 0; end
            else begin if (wst[g]) wfr[g] <= w2; fv <= pu | (wst[g] ? wgt2[g] : fv);
                if (fr) begin wus[g] <= fv & tw; whv[g] <= fv & nd; end end end
    end endgenerate
    wire eh = ~ep[0];                                    // half of the edge word that goes next
    assign epop = |ep & ~wrd;
    // most ops that wait for one macro (one cycle old; the start rule only): 3 stands for three or more. The waiting ops of a macro are neighbours in the ring, so the third one is there if its place is.
    wire [3:0] wfm = {2'b00, |wgt2, (|wgt3) | (~|wgt2 & |wne3)};
    assign epend = |ep;
    wire iev = inv & ieor;
    always @(posedge clk) begin
        wq <= wqi;
        for (i = 0; i < 2; i = i + 1)                    // the input and an edge write of a pass never come together
            if (iev & irow[6] == i[0]) begin era[i] <= irow[5:0]; erd[i] <= {nxq[8*18 +: 8],nxq[8*19 +: 8],ip0}; end
            else if (ev & erow[6] == i[0]) begin era[i] <= erow[5:0]; erd[i] <= erec; end
        for (i = 0; i < QN; i = i + 1) if (wfo[i] & pu) begin wfq[i] <= rrow[5:0]; wfk[i] <= pkd; wfs[i] <= rec[31:24]; end
        wwen <= wrm;
        for (i = 0; i < 3; i = i + 1) begin
            wa[i] <= wrm[i] ? {r1[6] | wre, r1[5:0], wri[i]} : epop ? {1'b1, era[eh], {3{~eh}}} : wha[i];
            wdd[i] <= epop ? erd[eh][8*i +: 8] : whd[i];
        end
    end
    always @(posedge clk)
        if (rst) begin ep <= 0; wfo <= 1; wfn <= 0; wge <= 0; wne <= 0; end
        else begin
            for (i = 0; i < 2; i = i + 1) ep[i] <= (iev & irow[6] == i[0]) | (ev & erow[6] == i[0]) | (ep[i] & ~(epop & eh == i[0]));
            if (pu) wfo <= {wfo[QN-2:0], wfo[QN-1]}; wne <= pu | (|wne3) | (|whv);
            wfn <= wfm;
            wge <= wgl[0] | wgl[1] | wgl[2];
        end
    // SRAM enables: defined before the first core edge, straight from the pin
    always @(posedge clk or posedge i_rst) if (i_rst) wcen <= 3'b111; else if (rst) wcen <= 3'b111; else wcen <= ~(wrm | {3{epop}} | whv);
    generate for (g = 0; g < 3; g = g + 1) begin : WAL
        sram_1024x8_t13 u_wal (.Q(wqi[8*g +: 8]), .CLK(clk), .CEN(wcen[g]), .WEN(wwen[g]), .A(wa[g]), .D(wdd[g]));
    end endgenerate

    // ---------------------------------------------------------------- DP
    wire mv; wire [2:0] ms, ms7; wire [4:0] mw = w[ms7]; wire mhi7; wire [143:0] mf; wire [11:0] mb12; wire [23:0] md; wire [83:0] mk;
    wire pvn, hpn; wire pv; wire [2:0] ps; wire [6:0] prow; wire [47:0] pd;
    wire [3:0] viol; wire vf = |viol[1:0], vg = |viol[3:2];
    wire clrv;
    wire dany, hq, fend, dhv, fup, frw; wire [2:0] dhs, fus, fuk; wire [1:0] dhl, dhr; reg sbt, drp, fpd;
    // fr_: sides of the forward window with a rise in this scan. If the forward half is scanned again anyway, these sides move out too.
    reg [1:0] fr_; always @(posedge clk) fr_ <= clrv ? 2'd0 : fr_ | {fup & frw, fup & ~frw};
    // window of a replay: every violated side moves out to the next wall
    function [7:0] wid; input [7:0] z, ms, me; input l, r; integer k; reg [7:0] a, b; begin a = 0; b = 0;
        for (k = 6; k >= 0; k = k - 1) a[k] = ~z[k] & (z[k+1] | (a[k+1] & ~ms[k+1]));
        for (k = 1; k <= 7; k = k + 1) b[k] = ~z[k] & (z[k-1] | (b[k-1] & ~me[k-1]));
        wid = z | (a & {8{l}}) | (b & {8{r}}); end endfunction
    wire [7:0] wzf = wid(zmf, FS, FE, viol[0] | (vf & fr_[0]), viol[1] | (vf & fr_[1])) | {8{drp}}, wzg = wid(zmg, GS, GE, viol[2], viol[3]);
    wire [7:0] zfk = zf, zgk = zg; wire [2:0] sfk = fsl(zf), sgk = fsl(zg);
    wire mhi; wire [4:0] pm5;
    wire md_; wire cfl = st == S_MEET & md_ & ~vany & mbad & ~slo & ~lsl;      // certificate failed
    always @(posedge clk) if (rst) ovf <= 1'b0; else ovf <= fwd & ~slo & (ovf | cfl | (indone & sl1));
    dp u_dp (.clk(clk), .rst(rst_dp), .sgr(sgr), .jv(jv), .pg(pg), .psr(psr), .psw(psw), .psn(psn), .rr({polx, rr[22:0]}), .rr0(rr[0]), .jfs(jfs), .jrs(jrs),
        .vp(vp & ~out & ~npp), .hp(hp), .fwd(fwd), .dd(slo), .j2(j2), .hm(hm), .mbad(mb12), .firstp(hp ? &rp[5:0] & ~fwd : ~|rp[5:0] & ~joinp), .lwp(lwp), .rwp(rwp), .joinp(joinp), .ip(ip), .shp(shp), .sp(sp), .rowp(rp),
        .sfp(sfp), .lnp(lnp), .f0p(f0p), .dlp(dlp), .elp(elp), .Xp(Xp), .wq(wq), .mv(mv), .mhi(mhi), .mhi7(mhi7), .ms(ms), .ms7(ms7), .mf(mf), .md(md), .mk(mk),
        .pvn(pvn), .hpn(hpn), .pv(pv), .ps(ps), .prow(prow), .pm5(pm5), .pd(pd), .rv(rv), .rh(rh), .rsl(rsl), .wtp(wtp), .rrow(rrow), .rec(rec), .ev(ev), .erow(erow), .erec(erec), .clrv(clrv), .viol(viol), .fup(fup), .frw(frw), .fus(fus), .fuk(fuk), .ug9(ug9), .uf9(uf9), .ugt9(ugt9), .uft9(uft9), .u9(u9), .us9(us9));

    // ---------------------------------------------------------------- join, backtrace, plan
    wire [2:0] ks; wire [4:0] kl; wire [1:0] kd;
    wire [4:0] btc; wire [49:0] bta; wire [39:0] pq;
    wire btgo; reg gfw;                                      // gfw: the last seam was found, bt replays it top to bottom
    wire sure;
    meet u_meet (.clk(clk), .rst(rst), .v(mv), .hi(mhi7), .s(ms), .w(mw), .f(mf), .fb(mb12), .bad(mbad), .low(mlow), .sure(sure), .d(md), .k(mk), .done(md_), .imp(btgo), .ks(ks), .kl(kl), .kd(kd),
        .u9(u9), .go_lo(|ug9[11:0]), .go_hi(|ug9[23:12] | ugt9), .pa(pa), .jp(jpos), .jd(jkd), .sel(pct == 3'd3), .ldc(pstart), .cv(cv), .cp(cp), .cd(cd), .mis(mis));
    assign kstart = (btgo & (stb[2] | stb[1] | early)) | (mis & pa);         // a normal trace starts: the pre-trace is wrong (or there is none)
    // Forward walls with flags (module dirt). hq: the trace of this pass has used a flagged step. drp: the forward half is scanned again, all slabs, no shift; then join and trace as usual. The backward half stays.
    // The seam counter goes back by one: the join counts it again. Every step is judged when its burst ends, so hq is final when a trace is done and no pass starts on a flagged one.
    wire fcl = fpd & ~early;                             // the scan can not be stopped any more and its first row is not at the walls yet
    dirt u_dirt (.clk(clk), .rst(rst), .set(fup), .side(frw), .s(fus), .k(fuk), .clr(fcl), .z(zmf), .start(kstart | pstart | drp), .hv(dhv), .hs(dhs), .hl(dhl), .hr(dhr), .any(dany), .hq(hq));
    always @(posedge clk)
        if (rst) begin sbt <= 1'b0; drp <= 1'b0; fpd <= 1'b0; end
        else begin
            sbt <= stb == S_BT & ~launch;                      // second cycle of S_BT or later: no other winner can come, except by kstart in this cycle
            drp <= hq & sbt & idle & ~drp & ~kstart;
            fpd <= ~halt & ((launch & ~(half & hsx)) | (l2 & hsx) | (rpl & vf) | drp | (slq & idle) | (fpd & ~fcl));
        end
    assign halt = early & kstart;
    // Certificate and pre-trace: a pass may start before the join is over only if its winner cannot be saturated any more (sure).
    // Else it waits for the certificate: with cfl = 0 the state goes to S_BT and a pre-trace that is still alive is the trace of the winner. cfl: the pre-trace dies, the slow pass (or the replay by ovf) follows.
    wire pkill = rpl | cfl | rs | drp;
    assign launch = bdone & ~hq & ~kstart & (stb == S_BT | pa);                     // the next pass starts
    reg  pct6; always @(posedge clk) pct6 <= ~rst & ~(kstart | pkill | launch) & pct == 3'd5 & ~solo;
    // the candidate and sl1 do not change any more when pct is 5
    reg  pst; always @(posedge clk) pst <= ~rst & ~(kstart | pkill | launch) & pct == 3'd5 & ~solo & cv;
         // = (pct == 6)
    assign pstart = pst;                                 // also for the last seam: it is taken only after S_MEET, when gfw tells bt the order of the replay
    // the gap flags of the join are complete one cycle after the last u9; the windows two cycles later
    reg pf0, pf1, prdy; reg wsel;                        // wsel: the trace sees slab t without its last column before w is written
    wire [7:0][4:0] wn; generate for (g = 0; g < 8; g = g + 1) begin : WN assign wn[g] = (wsel & tq[g]) ? wt1 : w[g]; end endgenerate
    always @(posedge clk)
        if (rst) begin pa <= 0; early <= 0; pct <= 3'd7; pf0 <= 0; pf1 <= 0; prdy <= 0; wsel <= 0; end
        else begin
            if (pstart) pa <= 1'b1; else if (kstart | pkill | pct == 3'd4) pa <= 1'b0;
            if (launch) early <= pa; else if (kstart | pct == 3'd3) early <= 1'b0;
            if (kstart | pkill) pct <= 3'd7; else if (launch) pct <= fwd ? 3'd7 : 3'd0; else if (~&pct & ~(pct == 3'd5 & solo)) pct <= pct + 3'd1;
            pf0 <= pa & u9 & (&us9) & ~kstart & ~pkill; pf1 <= pa & (pf0 | pf1) & ~kstart & ~pkill & ~launch; prdy <= pa & pf1 & idle & ~vany & (stb == S_BT | (sure & ~sl1)) & (~dany | fend) & ~hq & ~kstart & ~pkill & ~launch;
            if (pct == 3'd5 & ~solo) wsel <= 1'b1; else if (wup | pkill) wsel <= 1'b0;      // not before: a trace after a stop needs the present widths, and tq, wt1 must have settled
        end
    // last op of a row, up to the cycle before its pointer write
    reg [3:0] lp; always @(posedge clk) if (rst) lp <= 4'd0; else lp <= {lp[2:0], adv3 & lst3 & ~np3 & ~jv};
    // every new running best of the join starts a trace, the last one stays; no start in S_IN or S_SCAN (an op of a stopped join or of a reset)
    // Predictor: after the join the slab of the join column (pos) goes once more through the dp pipeline: js, jwl, jln, lnp, stages 4 to 8, flags at stage 9. No memory is used, no op is valid.
    always @(posedge clk) begin bq <= st == S_BT & ~bdone; if (~bq | ~pok) bqc <= 4'd0; else if (~&bqc) bqc <= bqc + 4'd1; pen <= bq & pok & bqc[3] & (bqc[2] | bqc[1]) & ~bdone; end
    pred u_pred (.clk(clk), .ug(ug9), .uf(uf9), .ugt(ugt9), .uft(uft9), .u(u9), .us(us9), .pos(pos), .en(pen | pf0), .still(bq), .pf(prf), .pg(prg));
    bt u_bt (.pf(prf), .pg(prg), .pos(pos), .pok(pok), .clk(clk), .rst(rst_bt), .start(kstart | pstart), .ksa(ks), .kla(kl), .kda(kd), .ksb(cp[7:5]), .klb(cp[4:0]), .kdb(cd), .w(wn), .pcen_n(btc), .pa_n(bta), .pq(pq), .done(bdone), .t(t), .zf(zf), .zg(zg), 
        .cf(fwd), .fstep(fstep), .fpos(fpos), .gstep(gstep), .gpos(gpos), .gfwd(gfw),
        .wo(w), .pre(pstart), .zwf(zmf), .zwg(zmg), .re(lp[3]), .rh(hpn), .pvn(pvn), .all(stb == S_JOIN & js[1]), .launch(launch), .plan(prdy), .jkd(jkd), .jpos(jpos), .noh(slo), .half(half), .hs(hsx), .done2(done2), .dg(dany), .dhv(dhv), .dhs(dhs), .dhl(dhl), .dhr(dhr), .fend(fend));
    assign l2 = solo & (done2 | p2) & (~gl | glh);
    function [3:0] zz4; input [7:0] z; zz4 = {|z[7:6], |z[5:4], |z[3:2], |z[1:0]}; endfunction
    assign sqc = (zn1[2] & zn2[0]) | (zn1[1] & zn2[1]) | (zn1[0] & zn2[2]);      // more than five zones
    wire [3:0] gsl = ({4{tzg[0]}} & gmap[0][3:0]) | ({4{tzg[1]}} & gmap[1][3:0]) | ({4{tzg[2]}} & gmap[2][3:0]) | ({4{tzg[3]}} & gmap[3][3:0]);      // slots 0 to 3 that G uses

    // pointer memory: 5 macros, group g of a row in macro (g + row) mod 5
    function [2:0] pc; input [1:0] a, b; pc = (a == 2'd1) ? 3'd3 + {1'b0, b} : (a == 2'd2) ? {2'b11, |b} : {1'b0, b}; endfunction
    wire [4:0][7:0] pb;
    generate for (g = 0; g < 5; g = g + 1) begin : PE
        if (g < 4) assign pb[g] = {pd[10*g+8 +: 2], pc(pd[10*g+4 +: 2], pd[10*g+6 +: 2]), pc(pd[10*g +: 2], pd[10*g+2 +: 2])};
        else       assign pb[g] = {2'b00,           pc(pd[10*g+4 +: 2], pd[10*g+6 +: 2]), pc(pd[10*g +: 2], pd[10*g+2 +: 2])};
    end endgenerate
    reg  [4:0][9:0] pad; reg [4:0] pcn; reg pwn; reg [4:0][7:0] pdd;           // pdd: packed and rotated before the flops, nothing between them and the SRAM
    generate for (g = 0; g < 5; g = g + 1) begin : PTR
        always @(posedge clk) begin
            pad[g] <= pv ? {prow, ps} : bta[10*g +: 10];
        end
        always @(posedge clk) begin
            pdd[g] <= ({8{pm5[0]}} & pb[g]) | ({8{pm5[1]}} & pb[(g+4)%5]) | ({8{pm5[2]}} & pb[(g+3)%5]) | ({8{pm5[3]}} & pb[(g+2)%5]) | ({8{pm5[4]}} & pb[(g+1)%5]);
        end
        always @(posedge clk or posedge i_rst) if (i_rst) pcn[g] <= 1'b1; else if (rst) pcn[g] <= 1'b1; else pcn[g] <= pv ? 1'b0 : btc[g];
        sram_1024x8_t13 u_ptr (.Q(pq[8*g +: 8]), .CLK(clk), .CEN(pcn[g]), .WEN(pwn), .A(pad[g]), .D(pdd[g]));
    end endgenerate
    always @(posedge clk) pwn <= ~pv;

    // ---------------------------------------------------------------- output: pixels of consecutive queue entries, 4 per cycle
    reg         hv; reg [6:0] remg; reg [3:0] reml; reg hle4, hlt4; reg [3:0] hor;       // head (idd) valid, pixels left, next pixel = 4 * group + offset, both one-hot; the offset (0 to 3) stays the same for a slab
    reg  [31:0] od, oa; reg [2:0][7:0] oq; reg [6:1] om; reg ov, ova;   // om: pixels that oa holds (1, 2, 3), and per byte 'from oa', one-hot in front of the output flops

    reg [3:0][4:0] width_q;
    wire [3:0][196:0] box={{width_q[3],sd[3]},{width_q[2],sd[2]},{width_q[1],sd[1]},{width_q[0],sd[0]}};
    assign wd_ld=out & wrf;
    always @(posedge clk)
        if(rst) begin put<=0; tag<=0; ackc<=0; end
        else begin
            ackc<=ack;
            if(wd_ld) begin
                width_q[put]<=wmp[4:0];
                tag[put]<=~tag[put]; put<=put+1'b1;
            end
        end
    wire [3:0] efn = ~(tag ^ ack) ^ ({3'd0, wd_ld} << put);
    wire [1:0] pu1 = put + 2'd1, pu2 = put + 2'd2;
    always @(posedge clk) efr <= {2{rst}} | (wd_ld ? {efn[pu2], efn[pu1]} : {efn[pu1], efn[put]});
    // i_clk side: at an aligned edge the next full slot goes to nxq; ack changes at such an edge only
    reg  nv;
    wire load = nv & (~hv | hle4);
    // gs: slot that goes next, one-hot. ack changes in ring order (0000 0001 0011 0111 1111 1110 ..), so it follows from two neighbours. Core clock: 1.5 periods after ack, 1.5 before the next aligned edge.
    // four equal copies, one per 50 bits of nxq: a single flop drove 197 selects inside the 1.5 periods to nxq
    wire [3:0] gsn = ack ^ {ack[2:0], ~ack[3]};
    always @(posedge clk) for (i = 0; i < 4; i = i + 1) gsx[i] <= out ? gsn : 4'd0;       // 0 until the output pass: nxq then takes hin
    // avc = |(gs & (tag ^ ackc)), decided one core edge earlier with the values these three get at the same edge (a slot that is written was empty)
    always @(posedge clk) avc <= ~rst & ((|(gsn & (tag ^ ack))) | (wd_ld & gsn[put]));
    // rm: aligned edge with nxq free, a plain flop. nv cannot rise between ring1 and al (only more sets it). A slab that leaves nxq in the period of al itself waits for the next al.
    // load in the period of ring1: head takes the slab at the same edge that overwrites nxq.
    reg  rm; always @(posedge i_clk) rm <= (ring1 & oph & (~nv | load)) | (iv & last);          // input: with the last word of a slab
    wire more = rm & avc & go;                           // nxq may load an empty slot: nv tells
    reg  [196:0] bsel; integer bi; always @* for (bi = 0; bi < 197; bi = bi + 1) bsel[bi] = (box[0][bi] & gsx[bi/50][0]) | (box[1][bi] & gsx[bi/50][1]) | (box[2][bi] & gsx[bi/50][2]) | (box[3][bi] & gsx[bi/50][3]);
    always @(posedge i_clk) if (rm) nxq <= bsel | {5'd0, hin & {192{~oph}}};
    always @(posedge i_clk)
        begin nv <= ~i_rst & (more | (nv & ~load)); ack <= {4{~i_rst}} & (ack ^ (gs & {4{more}})); end
    wire [23:0][7:0] qh = nxq[191:0];
    wire emit;
    // load and emit are decided one period before the pixels move: ld_q, em_q, hs = ld_q | em_q are plain flops in front of head, its clock gates and oa.
    // nxq keeps its slab until then: rm comes one period after the load at the earliest, the overwrite one edge later.
    reg  ld_q, em_q, hs; reg [3:0] hor_q; reg [6:1] om_a;
    always @(posedge i_clk) begin ld_q <= load; em_q <= emit; hs <= load | emit | iv; hor_q <= hor; end
    always @(posedge i_clk) if (hs) head <= ld_q ? qh : {iwd, is7d ? iwd : head[23:20], head[19:4]};      // output: what enters at the top is never sent
    // hle4, hlt4: rem <= 4, rem < 4. rem is 0 whenever hv is 0, so rem[1:0] alone says how many pixels the next slab gives to the open word
    assign      emit = hv & (~hlt4 | nv);
    wire        hend = emit & hle4;

    reg  [6:0][7:0] mb;
    reg  [31:0] an, on; reg [4:0] fw;
    // pixels left = 4 * group + low part, both one-hot: remg (a sent word is a shift) and reml (changes at a load only)
    // rl[k]: group and low part of the new slab, fw - k pixels: its first k pixels went out with the slab before
    wire [3:0]  r1h = reml;                                 // borrow 1, 2, 3, 0
    reg  [3:0][6:0] fwg; reg [3:0][3:0] fwl; integer fwk, fwv;
    always @* begin fwg = 0; fwl = 0; for (fwk = 0; fwk < 4; fwk = fwk + 1) for (fwv = 0; fwv < 28; fwv = fwv + 1) begin
        fwg[fwk][fwv / 4] = fwg[fwk][fwv / 4] | fw == fwv + fwk; fwl[fwk][fwv % 4] = fwl[fwk][fwv % 4] | fw == fwv + fwk; end end
    wire [6:0]  rng_ = ({7{r1h[3]}} & fwg[1]) | ({7{r1h[2]}} & fwg[2]) | ({7{r1h[1]}} & fwg[3]) | ({7{r1h[0]}} & fwg[0]);
    wire [3:0]  rnl_ = ({4{r1h[3]}} & fwl[1]) | ({4{r1h[2]}} & fwl[2]) | ({4{r1h[1]}} & fwl[3]) | ({4{r1h[0]}} & fwl[0]);
    wire [7:3]  le = {fw <= 5'd7, fw <= 5'd6, fw <= 5'd5, fw <= 5'd4, fw <= 5'd3};                  // rn <= 4 is fw <= 4 + borrow
    always @* begin
        mb = head[6:0];
        an = 0; for (i = 0; i < 16; i = i + 1) an[8*(3 - i % 4) +: 8] = an[8*(3 - i % 4) +: 8] | (mb[i / 4 + i % 4] & {8{hor_q[i / 4]}});
        fw = nxq[196:192];
        on[31:24] = oa[31:24];                           // the missing bytes come from the next chunk
        on[23:16] = ({8{om[4]}} & oa[23:16]) | ({8{om[1]}} & oq[0]);
        on[15:8]  = ({8{om[5]}} & oa[15:8])  | ({8{om[1]}} & oq[1]) | ({8{om[2]}} & oq[0]);
        on[7:0]   = ({8{om[6]}} & oa[7:0])   | ({8{om[1]}} & oq[2]) | ({8{om[2]}} & oq[1]) | ({8{om[3]}} & oq[0]);
    end
    always @(posedge i_clk) begin
        oa <= an; oq <= qh[2:0]; om <= om_a; om_a <= {~remg[0] | reml[0], ~remg[0] | ~(reml[1] | reml[2]), ~remg[0] | ~reml[1], remg[0] & reml[3], remg[0] & reml[2], remg[0] & reml[1]}; od <= on;
        remg <= {7{~i_rst}} & (load ? rng_ : emit ? {1'b0, remg[6:1]} : remg) | {6'd0, i_rst}; reml <= {4{~i_rst}} & (load ? rnl_ : reml) | {3'd0, i_rst};   // reset as plain data: SYNCR made EDFFTRX4 of this loop (slow, and the layout cannot split it)
        if (load) begin hle4 <= |(r1h & {le[5], le[6], le[7], le[4]}); hlt4 <= |(r1h & {le[4], le[5], le[6], le[3]}); hor <= {r1h[1], r1h[2], r1h[3], r1h[0]}; end
        else if (emit) begin hle4 <= remg[1] | (remg[2] & reml[0]); hlt4 <= remg[1]; end
    end
    always @(posedge i_clk) begin ova <= ~i_rst & em_q & go; hv <= ~i_rst & (load | (hv & ~hend)); end
    always @(posedge i_clk) if (i_rst) ov <= 1'b0; else ov <= ova;
    // last stage: nothing in front of it, so its clock can come early (outputs have to be stable one i_clk period after the edge at the pin)
    reg  ovo; reg [31:0] odo;
    always @(posedge i_clk) if (i_rst) ovo <= 1'b0; else ovo <= ov;
    always @(posedge i_clk) odo <= od;
    assign o_out_data = odo; 
    // TA A162 (#1000301): both control outputs are 0 before the second i_clk edge of the reset. rdy and ovo keep their synchronous reset; the mask is a flop on an early clock
    rstmask u_om (.i_clk(i_clk), .i_rst(i_rst), .rdy(rdy), .ovo(ovo), .o_in_ready(o_in_ready), .o_out_valid(o_out_valid));

    // ---------------------------------------------------------------- main FSM
                                                         // new width of slab t, two cycles after w[t]; t one-hot; write w[t] (dc == 2)
    always @(posedge clk) begin wt0 <= w[t]; wt1 <= wt0 - 5'd1; tq <= 8'd1 << t; wup <= ~rst & st == S_DRN & dc == 4'd1 & shift; end
    always @(posedge clk) idle <= ~shv & ~|ua & ~wne & ~|ep;      // all memory writes done, one cycle old (nothing new can start where it is used); icen must load nothing but its macro
    
    reg  dend;                                           // last cycle of S_DRN (dc == 4)
    always @(posedge clk) if (rst) dend <= 1'b0; else dend <= st == S_DRN & dc == 4'd3;
    assign rpl_ = rpl;                                      // a wall check failed; replay the violated halves (st stays in S_JOIN / S_MEET for the cycle in between)
    always @(posedge clk) vany <= |viol | ovf;
    always @(posedge clk) if (rst) rpl <= 1'b0; else rpl <= ((st == S_JOIN & js[2] & (js[1] | js[0])) | st == S_MEET) & (|viol | ovf) & idle & ~rpl;
    assign clrv = (st == S_BT) | (st == S_IN) | (st == S_SCAN & dc == 4'd14);
    always @(posedge clk) begin
        if (inv & islab == 0 & irow == 0) seam <= sn; else if (drp) seam <= seam + 6'd1; else if ((st == S_MEET | early) & md_ & ~vany & ~cfl & ~lsl & (~slo | j2)) seam <= seam - 6'd1;
        sl1 <= seam == 6'd1;
    end
    always @(posedge clk)
        if (rst) begin
            begin st <= S_IN; stb <= S_IN; end cold <= 1; fwd <= 1; nf6 <= 0; shift <= 0; ran <= 2'b01; phf <= 0; phg <= 0; act <= 2'b01; nf <= 0; ng <= 0; tmf <= 0; tmg <= 0; nx <= 0; bv <= 0; dc <= 0;
            zmf <= 8'hff; zmg <= 8'hff; s0f <= 0; s1f <= 3'd1; s0g <= 0; s1fo <= 8'h02; s0go <= 4'd1; jv <= 0; jhi <= 0; js <= 0; jsel <= 0; gfw <= 0; slo <= 0; slq <= 0; j2 <= 0; lsl <= 0; lsd <= 0; rq <= 0; out <= 0; orow <= 0; osl <= 0; oact <= 0;
            for (i = 0; i < 7; i = i + 1) w[i] <= 5'd24; w[7] <= 5'd20;
            solo <= 0; gl <= 0; p2 <= 0; rsq <= 0; ex <= 0;
        end else begin
            if (tmf != 0) tmf <= tmf - 3'd1;
            if (tmg != 0) tmg <= tmg - 3'd1;
            jsel <= jsn;
            for (i = 0; i < 8; i = i + 1) if (wup & tq[i]) w[i] <= wt1;      // dc == 2: all ops have read it
            if (start) begin
                nx <= ~pick;
                if (pick) begin tmg <= spc; phg <= inp; if (~inp) begin ng <= ng + 6'd1; if (&ng) act[1] <= 1'b0; end end
                else      begin tmf <= spc; phf <= inp; rq <= slo ? rq + 2'd1 : 2'd0; if (~inp & (~slo | &rq)) begin nf <= nf + 6'd1; if (&nf) begin nf6 <= fwd & ~nf6; act[0] <= fwd & ~nf6; end end end
            end
            if (start) bv <= 1'b1; else if (bv & bok & blst) bv <= 1'b0;
            case (st)
                S_IN, S_SCAN: begin dc <= {4{w07}}; js <= 0; if (act != 0 | bv | solo) ex <= {w06, w03 | w06};      // the last row was one of F with slabs 0 and 1 only: the join of slab 0 would read them three cycles too early
                    else if (~bh & ex != 0) ex <= ex + 2'd1; else begin st <= S_DRN; stb <= S_DRN; end end
                S_DRN: begin
                    if (dc != 4'd14 & ~(dc == 4'd0 & jwt)) dc <= dc + 4'd1;
                    if (dend) begin
                        shift <= 0; cold <= 0; nx <= 0; begin st <= S_JOIN; stb <= S_JOIN; end js <= 0;      // before the wall checks are known: a violation stops the join
                    end
                end
                S_JOIN: begin                            // js runs one step ahead of jln/jsel
                    if (js == 0 & ~jv) begin jv <= 1; jhi <= 0; js <= 3'd1; end
                    else begin jhi <= ~jhi; if (jhi) begin js <= js + 3'd1; if (jsel[7]) begin jv <= 0; js <= 0; begin st <= S_MEET; stb <= S_MEET; end end end end end
                S_MEET: begin
                    if (md_ & ~vany) begin
                        hm <= mlow;
                        if (lsl) lsd <= 1;
                        else if (cfl) slq <= ~fwd;
                        else if (slo & ~j2) begin j2 <= 1; dc <= 0; begin st <= S_DRN; stb <= S_DRN; end end       // the same join again
                        else begin begin st <= S_BT; stb <= S_BT; end gfw <= sl1 & ~slo; lsl <= sl1 & slo; end
                    end
                    if (lsd & idle) begin begin st <= S_OUT; stb <= S_OUT; end out <= 1; act <= 0; oact <= 1; end
                    if (slq & idle) begin
                        slq <= 0; slo <= 1; gl <= 0; rsq <= 0; fwd <= 1; dc <= 4'd14; act <= 2'b01; ran <= 2'b01; begin st <= S_SCAN; stb <= S_SCAN; end nx <= 0; rq <= 0;
                        zmf <= 8'hff; zmg <= 8'hff; s0f <= 0; s1f <= 3'd1; s0g <= 0; s1fo <= 8'h02; s0go <= 4'd1; end
                end
                S_BT: js <= pos[7:5];
                S_OUT: if (oiss) begin osl <= osl + 3'd1; if (&osl) begin orow <= orow + 7'd1; if (&orow) oact <= 0; end end
            endcase
            if (launch) begin                            // from S_BT, or straight from S_MEET with a pre-trace
                shift <= 1; nx <= 0; nf <= 0; ng <= 0; act <= 2'b11; ran <= 2'b11; js <= 0;
                zmf <= zfk; fwd <= 0; zmg <= fwd ? 8'hff : zgk; s0f <= sfk; s1f <= fsn(zfk); s0g <= fwd ? 3'd0 : sgk; s1fo <= fno(zfk); s0go <= fwd ? 4'd1 : fpo(zg);
                slo <= 0; j2 <= 0; if (slo) begin zmf <= 8'hff; s0f <= 0; s1f <= 3'd1; s1fo <= 8'h02; end
                if (gfw) begin begin st <= S_OUT; stb <= S_OUT; end out <= 1; act <= 0; oact <= 1; end else begin st <= S_SCAN; stb <= S_SCAN; end
                gl <= 0; rsq <= 0; p2 <= 0;
                if (half) begin solo <= 1; act <= {hsx, ~hsx}; gl <= hsx; end
            end
            if (l2) begin p2 <= 0;
                if (hsx) begin zmf <= zfk; s0f <= sfk; s1f <= fsn(zfk); s1fo <= fno(zfk); end else begin zmg <= zgk; s0g <= sgk; s0go <= fpo(zg); end
                if (hsx & |(zz4(zfk) & gsl)) rsq <= 1;
                else begin solo <= 0; act[~hsx] <= 1; end end
            else if (done2) p2 <= 1;
            if (rsq & solo & act == 0 & ~bv) begin solo <= 0; act[0] <= 1; end
            if (halt) begin solo <= 0; gl <= 0; rsq <= 0; p2 <= 0; end
            if (rpl) begin gl <= 0; rsq <= 0; end
            if (drp) begin nf <= 0; ng <= 0; end                 // a stopped scan may have counted a row
            if (halt) begin begin st <= S_BT; stb <= S_BT; end act <= 0; bv <= 0; shift <= 0; phf <= 0; phg <= 0; end
            if (rpl | drp) begin       // replay the violated halves
                dc <= 4'd14; act <= {vg | fwd, vf | drp}; ran <= {vg | fwd, vf | drp}; fwd <= 0; begin st <= S_SCAN; stb <= S_SCAN; end jv <= 0; js <= 0; jhi <= 0; nx <= 0;
                zmf <= wzf; zmg <= wzg; s0f <= fsl(wzf); s1f <= fsn(wzf); s0g <= fsl(wzg); s1fo <= fno(wzf); s0go <= fpo(wzg);
            end
        end
endmodule

// rk: i_rst taken at the i_clk edge itself (own small clock buffer next to the i_clk pin, about 0.25 ns after the pin). rk = 1 forces both outputs to 0 whatever rdy and ovo are (also X).
// rk falls with the first edge after the reset; rdy and ovo are still 0 then, so the pins do not move.
module rstmask (input i_clk, input i_rst, input rdy, input ovo, output o_in_ready, output o_out_valid);
    wire ckk, mr, mv; reg rk;
    CLKBUFX4 u_ck (.A(i_clk), .Y(ckk));
    always @(posedge ckk) rk <= i_rst;
    NOR2BX4  u_mr (.AN(rdy), .B(rk), .Y(mr));
    NOR2BX4  u_mv (.AN(ovo), .B(rk), .Y(mv));
    BUFX20   u_or (.A(mr), .Y(o_in_ready));
    BUFX20   u_ov (.A(mv), .Y(o_out_valid));
endmodule

