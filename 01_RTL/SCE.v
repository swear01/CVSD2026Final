`timescale 1ns/10ps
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
    wire clk = i_clk;
    wire rst = i_rst;                                    // synchronous reset, straight from the pin (TA ruling: no register in front)
    genvar g;
    wire [7:0] prf, prg, pos; wire pok, u9, ugt9, uft9; wire [23:0] ug9, uf9; wire [2:0] us9;      // merge predictor
    reg  bq; reg [3:0] bqc; reg pen;
    integer i;
    function [23:0] dec; input [4:0] x; dec = 24'd1 << x; endfunction                    // x = 0..23

    // ---------------------------------------------------------------- control state
    reg  [2:0]  st;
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
    wire        rpl_;
    reg         out;                                     // st == S_OUT (never left)

    // ---------------------------------------------------------------- input
    reg  [31:0] inr;
    reg         inv, rdy;
    reg  [2:0]  igrp, islab;                             // word in slab, slab
    reg  [6:0]  irow;                                    // rows completely queued (saturates in indone)
    reg         indone;
    reg  [7:0]  ip0;
    // decoded next to the counters: il: last word of a slab, is7: slab 7, irf: row 127 (irow changes only at the end of a row, so one cycle late is early enough)
    reg         il, is7, irf;
    wire        ilast = il;
    wire        ieor  = il & is7;
    assign o_in_ready = rdy;
    always @(posedge clk) begin inr <= i_in_data; if (inv & igrp == 0 & islab == 0) ip0 <= inr[31:24]; end
    always @(posedge clk)
        if (rst) begin inv <= 0; rdy <= 0; igrp <= 0; islab <= 0; irow <= 0; indone <= 0; il <= 0; is7 <= 0; irf <= 0; end
        else begin
            irf <= &irow;
            rdy <= ~(indone | (inv & ieor & irf)); inv <= i_in_valid & rdy & ~indone;
            if (inv) begin
                igrp <= ilast ? 3'd0 : igrp + 3'd1;
                if (ilast) begin islab <= islab + 3'd1; is7 <= islab == 3'd6; end
                il <= ~il & (igrp == 3'd4 | (is7 & igrp == 3'd3));
                if (ieor) begin irow <= irow + 7'd1; if (irf) indone <= 1'b1; end
            end
        end


    // ---------------------------------------------------------------- write-back / input / output queues, one per half, 2 entries
    reg  [1:0][23:0][7:0] fd, gd;
    reg  [1:0][7:0]       fm, gm;                         // groups of 3 banks that the entry writes (output pass: fm = pixels of the slab)
    reg  [1:0][9:0]       fa, ga;
    reg         fwp, frp, gwp, grp_;
    reg         fpq, gpq;                                // popped in the last cycle (fc, gc count it one cycle late)
    reg         fo1, fo2, go1, go2;                      // at least one / two entries occupied
    reg  [1:0]  fc, gc;                          // entries reserved or occupied
    wire        fpush, gpush, fpop, gpop;
    wire        ipush = inv & ilast;
    wire        fhv = fo1, ghv = go1;

    wire [2:0] nwf; wire bdone;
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
    reg              wq2; always @(posedge clk) wq2 <= &zmf[7:3] & ~zmf[0];             // forward slabs 1, 2 or 3 to 7: the queue would overflow with three
    // One free cycle after a burst while an edge word is on its way, so that the wall reads cannot keep the port busy.
    localparam       dns = 1'b1;
    wire ecm;                                            // an edge word is on its way
    wire scan = (st == S_IN) | (st == S_SCAN);
    // conditions of the cold pass, one cycle old: the input word counter must be near the start of a slab, so a burst never fills the queues
    wire cfd = (indone | (irow > {nf6, nf} & ~is7)) & (indone | igrp == 3'd1) & ~fhv & ~ghv & ~epend & (tmf == 0);
    wire cgd = indone & ~ghv & ~fhv & ~epend;
    reg  ccf, ccg, rdf, rdg, rmf, rmg;                   // cold pass ready; row spacing done; room in the write-back queue
    wire start, pick;
    always @(posedge clk)
        if (rst) begin ccf <= 0; ccg <= 0; rdf <= 0; rdg <= 0; end
        else begin
            ccf <= ~cold | cfd; ccg <= ~cold | cgd;
            rdf <= (wfn < (wq2 ? 4'd2 : 4'd3)) & ~(dns & bv & (ecm | epend)) & ~(start & ~pick) & (tmf[2:1] == 0) & (~phf | fc == 0);
            rdg <= (wfn < (wq2 ? 4'd2 : 4'd3)) & ~(dns & bv & (ecm | epend)) & ~(start &  pick) & (tmg[2:1] == 0) & (~phg | gc == 0);
        end
    // Pixel store: 5 slots of one zone. The forward half uses slot = zone; a zone that both halves have goes to slot 4 or a free slot for the backward half.
    // More than five zones: first all forward rows, then the backward rows. Fixed for a scan, stable long before its first op is in stage 3.
    reg  [1:0]       ran;                                // halves of this scan
    reg              seq;
    reg  [7:0]       pfv; reg [3:0] pgv;                 // slabs whose row 63 / zones whose row 64 is still in the store at the join
    reg  [3:0][4:0]  gmap;                               // slot of a zone of the backward half, one-hot
    wire [3:0]       zcf = tzf & {4{&ran}} & tzg, zfr = ~(tzf | tzg);
    wire [2:0]       zn1 = {1'b0, tzf[0] + tzf[1] + 2'd0} + {1'b0, tzf[2] + tzf[3] + 2'd0}, zn2 = {1'b0, tzg[0] + tzg[1] + 2'd0} + {1'b0, tzg[2] + tzg[3] + 2'd0};
    wire [3:0]       zfr1 = zfr & (~zfr + 4'd1);
    always @(posedge clk) begin
        seq <= &ran & ({1'b0, zn1} + {1'b0, zn2} > 4'd5) & ~fwd;
        pfv <= zmf & {8{ran[0] & ~seq & ~fwd}}; pgv <= tzg & {4{ran[1] & ~fwd}};
        for (i = 0; i < 4; i = i + 1)
            gmap[i] <= (fwd | seq | ~zcf[i]) ? 5'd1 << i : |(zcf & ((4'd1 << i) - 4'd1)) ? {1'b0, zfr1} : 5'd16;
    end
    wire condf = act[0] & ccf, condg = act[1] & ccg & ~(seq & act[0]);
    assign pick = (nx ? condg : condf) ? nx : ~nx;
    assign start = scan & ~bv & (pick ? condg & rdg & rmg : condf & rdf & rmf);
    wire bok = ~bnp | (bh ? ~gc[1] | (gpq & ~gc[0]) : ~fc[1] | (fpq & ~fc[0]));
    reg ffs; always @(posedge clk) ffs <= bdone;           // first cycle after a trace: kf, npf are not ready yet
    wire npf_ = ffs ? nwf[2] : npf; wire [1:0] kf_ = ffs ? nwf[1:0] : kf;
    wire inp = bv ? bnp : (pick ? npg : npf_) & shift & ~out, ins = bv ? bns : (pick ? phg : phf) & ~out;
    wire oiss = out & oact & (fc != 2'd3 | fpq);
    wire iss = start | (bv & bok) | oiss;
    wire ih = out ? orow[6] : bv ? bh : (pick | nf6);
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
    wire [7:0] bno;                                      // next slab, one-hot
    generate for (g = 0; g < 8; g = g + 1) begin : BNO assign bno[g] = bup[g] & ~|(bup & ((8'd1 << g) - 8'd1)); end endgenerate
    wire [2:0] bnx = {|bno[7:4], |(bno & 8'hcc), |(bno & 8'haa)};
    // Join reads: 16 slots in a row, for every slab row 64 and then row 63, unless the row is in the pixel store. The first one is in stage 3 when the join starts.
    reg        jq, jrun; reg [3:0] jc; reg [2:0] jqs; reg jqo; reg jr_, jr0, jr1, jr2;
    wire       jgo = st == S_DRN & dc == 4'd0;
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
    always @(posedge clk) if (rst) ov_ <= 0; else ov_ <= iss;
    always @(posedge clk) begin oh_ <= jq ? ~jqo : ih; os_ <= jq ? jqs : isl; orw_ <= jq ? {~jqo, {6{jqo}}} : irw; ofs <= ifst; oz_ <= out ? 8'hff : bv ? bz : pick ? zmg : zmf; end
    wire olst = ~|(oz_ & (8'hfe << os_));
    wire olw = |(~{oz_[6:0], 1'b1} & (8'd1 << os_));     // slab before not in the window
    wire orw = |(~{1'b1, oz_[7:1]} & (8'd1 << os_));     // slab behind not in the window

    function [2:0] nwr; input [2:0] s, tt; reg [3:0] d; begin d = (s <= tt) ? {1'b0, tt} - {1'b0, s} + 4'd1 : {1'b0, s} - {1'b0, tt}; nwr = (d[3:2] != 0 | &d[1:0]) ? 3'b101 : {1'b0, d[1:0]}; end endfunction   // {three or more, entries}
    assign nwf = nwr(fpos[7:5], t); wire [2:0] nwg = nwr(gpos[7:5], t);
    always @(posedge clk) begin
        {npf, kf} <= nwf & {3{~phf}}; {npg, kg} <= nwg & {3{~phg}};
        if (start) begin bs <= pick ? s1g : s1f; bup <= pick ? zmg & (8'hfe << s1g) : zmf & (8'hfe << s1f); bz <= pick ? zmg : zmf; bh <= pick | nf6; brow <= irw; bnp <= inp; bns <= ins; end else if (bv & bok) begin bs <= bnx; bup <= bup & ~bno; end
    end

    // ---------------------------------------------------------------- tokens of stages 0..3
    reg        v0, v1, v2, v3, h0, h1, h2, h3, fs0, fs1, lst0, lst1, lst2, lst3, lw0, lw1, lw2, lw3, rw0, rw1, rw2, rw3, f00, f01, f02, f03;
    reg  [2:0] s0, s1, s2, s3;
    reg  [6:0] r0, r1, r2, r3;
    wire       adv3;
    always @(posedge clk) if (rst) begin v0 <= 0; v1 <= 0; v2 <= 0; v3 <= 0; end
        else begin v0 <= ov_; v1 <= v0; v2 <= v1; v3 <= v2 | (v3 & ~adv3); end
    always @(posedge clk) begin
        np_ <= inp; ns_ <= ins; np0 <= np_; ns0 <= ns_; np1 <= np0; ns1 <= ns0; np2 <= np1; if (v2) np3 <= np2;
        h0 <= oh_; s0 <= os_; r0 <= orw_; fs0 <= ofs; lst0 <= olst; lw0 <= olw; rw0 <= orw; f00 <= oz_[0];
        h1 <= h0; s1 <= s0; r1 <= r0; fs1 <= fs0; lst1 <= lst0; lw1 <= lw0; rw1 <= rw0; f01 <= f00;
        h2 <= h1; s2 <= s1; r2 <= r1; lst2 <= lst1; lw2 <= lw1; rw2 <= rw1; f02 <= f01;
        if (v2) begin h3 <= h2; s3 <= s2; r3 <= r2; lst3 <= lst2; lw3 <= lw2; rw3 <= rw2; f03 <= f02; end
    end

    // ---------------------------------------------------------------- image SRAM: bank = lane (rows 0..63) or 23 - lane (rows 64..127)
    reg  [7:0][9:0] ia;                                  // one address per 3 macros
    reg  [7:0]      icen;
    reg  [7:0]      iwen;
    reg  [23:0][7:0] idd;
    wire [23:0][7:0] iq;
    reg  [23:0][7:0] qr;
    function [7:0] g3; input [23:0] m; integer k; for (k = 0; k < 8; k = k + 1) g3[k] = |m[3*k +: 3]; endfunction          // groups of 3 banks
    function [7:0] g3m; input [23:0] m; integer k; for (k = 0; k < 8; k = k + 1) g3m[k] = |m[21-3*k +: 3]; endfunction      // same for a mask of the G half
    wire [7:0] ggr = gm[grp_];                      // groups that the oldest G entry writes
    reg  [1:0][1:0] cl;                                  // [F entry][G entry] need a common bank
    wire clash = cl[frp][grp_];
    wire wd_ld;                                          // output pass: queue head moves to idd
    // a queue entry is chosen while the memory port is free in the next cycle; address and data move one cycle later
    wire wfree = ~iss & ~jq & ~out;
    reg  fpr, gpr, frr, grr; reg [7:0] ugr;
    // beside the read of slab bs: lanes w[bs].. are free (mirrored for the G half)
    function [7:0] ug; input [4:0] x; ug = {x > 5'd21, x > 5'd18, x > 5'd15, x > 5'd12, x > 5'd9, x > 5'd6, x > 5'd3, 1'b1}; endfunction   // bank groups of x lanes
    function [7:0] mir; input [7:0] x; mir = {x[0], x[1], x[2], x[3], x[4], x[5], x[6], x[7]}; endfunction
    reg  [7:0] urd;                                      // bank groups of slab bs
    reg  [4:0] wnx; always @* begin wnx = 0; for (i = 0; i < 8; i = i + 1) wnx = wnx | ({5{bno[i]}} & w[i]); end
    wire [7:0] usf = ug(w[s1f]), usg = mir(ug(w[s1g])), usn = ug(wnx);
    always @(posedge clk) if (start) urd <= pick ? usg : usf; else if (bv & bok) urd <= bh ? mir(usn) : usn;
    wire [7:0] fgr = fm[frp];
    wire bsd = bv & ~bnp & ~out;                         // burst 1 may pause: not used
    wire fbs = bsd & ~|(fgr & urd), gbs = bsd & ~|(ggr & urd);
    wire fer = (wfree | fbs) & fhv & ~(ghv & clash & nx & (wfree | gbs)), ger = (wfree | gbs) & ghv & ~(fhv & clash & ~nx & (wfree | fbs));
    reg  [7:0] ufr; always @(posedge clk) ufr <= {8{fer & ~rst}} & fgr;       // groups that F writes
    wire rdp = out ? frp : frr, gdp = grr;
    wire [7:0] ugn = ugr;                                // groups that belong to G
    assign fpop = out ? wd_ld : fer;
    assign gpop = ger;
    always @(posedge clk) begin frr <= frp; grr <= grp_; ugr <= {8{ger & ~rst}} & ggr; end
    always @(posedge clk) if (rst) begin fpr <= 0; gpr <= 0; end else begin fpr <= fer; gpr <= ger; end
    generate for (g = 0; g < 24; g = g + 1) begin : IMG
        sram_1024x8_t13 u_img (.Q(iq[g]), .CLK(i_clk), .CEN(icen[g/3]), .WEN(iwen[g/3]), .A(ia[g/3]), .D(idd[g]));
        always @(posedge clk) begin
            if (out ? fpop : (fpr | gpr)) idd[g] <= (ugn[g/3] & ~out) ? gd[gdp][23-g] : fd[rdp][g];
        end
    end
    for (g = 0; g < 8; g = g + 1) begin : IADG always @(posedge clk) iwen[g] <= ~(ufr[g] | ugr[g]); always @(posedge clk) ia[g] <= ((ov_ | jr_) & ~ugr[g] & ~ufr[g]) ? {orw_, os_} : ugn[g] ? ga[gdp] : fa[rdp]; end
    for (g = 0; g < 8; g = g + 1) begin : IADR
        always @(posedge clk) if (rst) icen[g] <= 1'b1; else icen[g] <= ~(ov_ | jr_ | ufr[g] | ugr[g]);
    end endgenerate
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
    wire        fstep = v1 & fs1 & ~h1 & shift & ~np1, gstep = v1 & fs1 & h1 & shift & ~np1;
    wire [7:0]  apn = (v1 & fs1) ? (h1 ? gpos : fpos) : ap;
    always @(posedge clk) begin
        ap <= apn;
        lreg <= shift & ~ns1 & (apn[7:5] <= s1) & (s1 <= t); rreg <= shift & ~ns1 & (s1 > t) & (s1 <= apn[7:5]); hit2 <= apn[7:5] == s1;
        wl2 <= ws1 - 5'd1; wtop <= w[7] - 5'd1; wtm <= w[7] - 5'd2; teq2 <= s1 == t; sh_ <= shift;
    end
    // an edge word is on its way: from the cycle after stage 2 of the row until it is in ep
    wire el2 = sh_ & (ap == 8'd0 | (ap[7:5] == 3'd7 & (ap[4:0] == wtop | ap[4:0] == wtm)));
    reg  [3:0] ecs;
    always @(posedge clk) if (rst) ecs <= 0; else ecs <= (v2 & el2) ? 4'hf : ecs << 1;
    assign ecm = ecs[3];
    reg  [23:0] chg2, chg3, lo3;
    reg         f64;                                     // row 64 of the forward DP: reads the F registers, writes the G registers
    always @(posedge clk) if (v2) f64 <= fwd & h2 & r2[5:0] == 0;
    reg         left3, rg3, sh3, dl3, el3; reg [7:0] sel3;
    always @* for (i = 0; i < 24; i = i + 1)
        chg2[i] = ((lreg & (~hit2 | i >= ap[4:0])) | (rreg & (~hit2 | i <= ap[4:0]))) & (i <= wl2) & ~(teq2 & i == wl2);
    generate for (g = 0; g < 24; g = g + 1) begin : MIR assign a2[g] = h2 ? qr[23-g] : qr[g]; end endgenerate
    always @(posedge clk) if (v2 | jr2) begin rr <= a2; lo3 <= dec(wl2) & 24'hffffe0; end
    always @(posedge clk) if (v2) begin
        chg3 <= chg2; left3 <= lreg; rg3 <= lreg | rreg; sh3 <= sh_ & teq2; sel3 <= 8'd1 << s2;
        dl3 <= sh_ & (ap[7:5] == 3'd7) & (ap[4:0] == wtop);
        el3 <= el2;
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
    assign adv3 = v3 & (v2 | (lst3 & (~out | ~(fo2 | (fo1 & vp)))));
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
    wire [9:0] pss = (h3 & ~f64) ? slot(sel3, gmap) : {2'b00, sel3};
    reg         jfs, jrs;                                // jgs, jfs, jrs: from the image memory: row 64 of the slab in stage 3, row 63 of the slab in stage p, row 64 of the slab behind it
    wire [7:0]  pfs = pfv, pgs = {{2{pgv[3]}}, {2{pgv[2]}}, {2{pgv[1]}}, {2{pgv[0]}}};
    wire [7:0]  jnx = {jsel[6:0], 1'b0};
    always @(posedge clk) begin
        // Four sources that never overlap, so no decoding of st: a scan op (v3), row 63 of a join slab (jsel is 0 outside the join), row 64 of the next slab
        // (psn holds just that while jhi is 1), row 64 of slab 0 (needed in the cycle before jv rises; in other cycles without an op nobody uses the read)
        psr <= pss & {10{v3 & nf3}} | {2'b00, jsel & pfs & {8{~jhi}}} | psn & {10{jhi}} | {10{~v3 & ~jv}} & {5{1'b0, pgv[0]}} & {1'b0, gmap[0][4], 1'b0, gmap[0][3], 1'b0, gmap[0][2], 1'b0, gmap[0][1], 1'b0, gmap[0][0]};
        psw <= pss;
        psn <= slot(jnx & pgs, gmap); jgs <= |(jsn & ~pgs); jfs <= jv & |(jsel & ~pfs); jrs <= |(jnx & ~pgs);
    end
    always @(posedge clk) sgr <= jsn | (sel3 & {8{adv3 & h3 & ~f64 & ~jv}});     // backward op at stage p, or join op at stage 3
    always @(posedge clk) if (adv3 | (jv & ~jhi)) Xp <= xn;
    always @(posedge clk) if (adv3 | jv | bq) begin           // bq: slab and last lane for the predictor
        pol <= polx; ip <= jhi;
        hp <= h3 & ~jv; sp <= (jv | bq) ? jss : s3; rp <= r3; lwp <= lw3 & ~jv; rwp <= rw3 & ~jv; f0p <= f03; dlp <= dl3; elp <= el3; shp <= sh3 & ~jv; rgp <= rg3 & ~jv; npp <= np3 & ~jv;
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
    wire        fld = (ipush & ~irow[6]) | wrf, gld = (ipush & irow[6]) | wrg;
    assign fpush = (ipush & ~irow[6]) | (wrf & any);
    assign gpush = (ipush &  irow[6]) | (wrg & any);
    reg         rnf, rng;                                // entries given back, one cycle later
    always @(posedge clk) if (rst) begin rnf <= 0; rng <= 0; end else begin rnf <= rlf | (wrf & ~any); rng <= rlg | (wrg & ~any); end
    wire iw = inv;
    generate for (g = 0; g < 24; g = g + 1) begin : QD
        wire ie = iw & (igrp == g / 4);
        wire [7:0] ib = inr[8*(3 - g % 4) +: 8];
        always @(posedge clk) begin
            if ((iw ? ie & ~irow[6] : wrf) & ~fwp) fd[0][g] <= iw ? ib : Xp[g];
            if ((iw ? ie & ~irow[6] : wrf) &  fwp) fd[1][g] <= iw ? ib : Xp[g];
            if ((iw ? ie &  irow[6] : wrg) & ~gwp) gd[0][g] <= iw ? ib : Xp[g];
            if ((iw ? ie &  irow[6] : wrg) &  gwp) gd[1][g] <= iw ? ib : Xp[g];
        end
    end endgenerate
    wire [7:0]  qm = ipush ? 8'hff : wmp;
    wire [9:0]  qa = ipush ? {irow, islab} : {rp, sp};
    always @(posedge clk) begin
        if (rst) fa <= 0; else if (fld) fa[fwp] <= qa;
        if (fld) fm[fwp] <= qm;
        if (gld) begin gm[gwp] <= mir(qm); ga[gwp] <= qa; end
    end
    // bank tests: a new entry against the entries of the other half; every entry (also the one that is just written) against the read that is chosen now
    wire [7:0] wf3 = wmp, wg3 = mir(wmp), f30 = fm[0], f31 = fm[1], g30 = gm[0], g31 = gm[1];
    always @(posedge clk) begin
        if (fld) cl[fwp] <= {2{ipush}} | {|(wf3 & g31), |(wf3 & g30)};
        if (gld) begin cl[0][gwp] <= ipush | |(wg3 & f30); cl[1][gwp] <= ipush | |(wg3 & f31); end
    end
    // reserved entries: the sums are ready early, the start decision only selects
    wire [1:0] fcb = fc - {1'b0, fpq} - {1'b0, rnf}, gcb = gc - {1'b0, gpq} - {1'b0, rng};
    wire [1:0] fc1 = fcb + 2'd1, gc1 = gcb + 2'd1, fck = fcb + kf_, gck = gcb + kg;
    wire fst = shift & ~out & start & ~pick, gst = shift & ~out & start & pick;                              // a row starts
    wire fin = out ? oiss : shift ? bv & bnp & bok & ~bh : ipush & ~irow[6], gin = shift ? bv & bnp & bok & bh : ipush & irow[6];    // one entry
    always @(posedge clk)
        if (rst) begin fwp <= 0; frp <= 0; gwp <= 0; grp_ <= 0; fo1 <= 0; fo2 <= 0; go1 <= 0; go2 <= 0; fc <= 0; gc <= 0; end
        else begin
            if (fpush) fwp <= ~fwp; if (fpop) frp <= ~frp; if (gpush) gwp <= ~gwp; if (gpop) grp_ <= ~grp_;
            fo1 <= fpush | (fpop ? fo2 : fo1); fo2 <= fpop ? fpush & fo2 : fo2 | (fpush & fo1);
            go1 <= gpush | (gpop ? go2 : go1); go2 <= gpop ? gpush & go2 : go2 | (gpush & go1);
            fc <= fst ? fck : fin ? fc1 : fcb; gc <= gst ? gck : gin ? gc1 : gcb;
        end

    always @(posedge clk) if (rst) begin fpq <= 0; gpq <= 0; end else begin fpq <= fpop; gpq <= gpop; end
    always @(posedge clk) begin
        rmf <= (st != S_SCAN) | ~shift | ((fpop | rnf) ? ({1'b0, fc} + {1'b0, kf} <= (fpq ? 3'd4 : 3'd3)) : ({1'b0, fc} + {1'b0, kf} <= (fpq ? 3'd3 : 3'd2)));
        rmg <= (st != S_SCAN) | ~shift | ((gpop | rng) ? ({1'b0, gc} + {1'b0, kg} <= (gpq ? 3'd4 : 3'd3)) : ({1'b0, gc} + {1'b0, kg} <= (gpq ? 3'd3 : 3'd2)));
    end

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
    reg  [7:0][5:0] wfq; reg [7:0][5:0] wfk; reg [2:0][7:0][7:0] wfa; reg [7:0][7:0] wfs;
    reg  [2:0][7:0] wfr; reg [2:0] wus;                  // per macro: read pointer, second byte
    wire [1:0] pts = t3(rsl), pte = n3(pts); wire [2:0] pms = mt(pts), pbs = hb(pts), pbe = hb(pte); wire pu = |rv;
    wire [5:0] pkd = {rh, rh ? (rsl[0] ? 3'd4 + rsl[2:1] : {1'b0, rsl[2:1]}) : {rsl > 3'd3, pts}, rv};
    reg  [2:0] wrm;                                      // the op in stage 1 reads these macros
    reg  [2:0][2:0] wri; reg wre;                        // word per macro; forward edge word
    wire       ed0 = s0 == 3'd0 | s0 == 3'd7;
    wire [1:0] rt0 = rw0 ? n3(t3(s0)) : t3(s0); wire [2:0] xw0 = xw(rt0);
    always @(posedge clk) if (rst) wrm <= 3'd0; else wrm <= {3{v0 & ((s0 == 3'd0) | (s0 == 3'd7 & ~f00) | lw0 | rw0) & ~out & ~np0}} & (ed0 | h0 ? 3'b111 : mt(rt0));
    always @(posedge clk) begin wre <= ed0 & ~h0; for (i = 0; i < 3; i = i + 1) wri[i] <= ed0 ? {3{~h0}} : h0 ? (s0[0] ? 3'd4 + s0[2:1] : {1'b0, s0[2:1]}) : {rw0, s0 > 3'd3, xw0[i]}; end
    wire       wrd = |wrm;
    reg  [1:0] wq1, wq2_, wq3; always @(posedge clk) begin wq1 <= rt0; wq2_ <= wq1; if (v2) wq3 <= wq2_; if (adv3 | jv) wtp <= wq3; end
    wire [2:0] wgt2, wgt3, wne3, wst;                                // macro: ops wait, the oldest op is done
    reg  [2:0] whv;                                      // macro: its head register holds a byte to write
    wire [2:0][9:0] wha; wire [2:0][7:0] whd;            // address and byte of the oldest op for this macro
    wire       epop, wn8;
    // wfo: next free place, wfr: oldest op for this macro, both one-hot. The byte goes into a head register first, the port takes it from there.
    reg  [7:0] wfo;
    generate for (g = 0; g < 3; g = g + 1) begin : WQ
        always @(posedge clk) for (i = 0; i < 8; i = i + 1) if (wfo[i] & pu)
            wfa[g][i] <= rh ? rec[8*g +: 8] : (rv[0] & pms[g]) ? (pbs[g] ? rec[15:8] : rec[7:0]) : pbe[g] ? rec[31:24] : rec[23:16];
        // The oldest op: fv there is one, fk its {h, i, kinds}, read ahead. An op pushed now is the oldest one next if nothing else is left.
        reg         fv; reg [5:0] fk, nk; reg [5:0] eq; reg [7:0] ea, es; wire [7:0] w2 = {wfr[g][6:0], wfr[g][7]};
        always @* begin eq = 0; ea = 0; es = 0; nk = 0;
            for (i = 0; i < 8; i = i + 1) begin eq = eq | ({6{wfr[g][i]}} & wfq[i]); ea = ea | ({8{wfr[g][i]}} & wfa[g][i]); es = es | ({8{wfr[g][i]}} & wfs[i]); nk = nk | ({6{w2[i]}} & wfk[i]); end end
        assign wne3[g] = fv; assign wgt2[g] = fv & ~|(w2 & wfo); assign wgt3[g] = wgt2[g] & ~|({w2[6:0], w2[7]} & wfo);      // one, two, three ops wait
        wire [1:0]  ts = fk[3:2]; wire [2:0] ms = mt(ts), me = mt(n3(ts));
        wire        us = fk[0] & ms[g], ue = fk[1] & me[g], nd = fk[5] | us | ue, tw = ~fk[5] & us & ue & ~wus[g], sd = ue & (~us | wus[g]);    // start / end record has a byte here; a byte; a second one to come; end record
        wire        fr = ~whv[g] | (~wrm[g] & ~epop);                // the head is empty or leaves now
        assign wst[g] = fv & (~nd | (fr & ~tw));                     // an op without a byte for this macro takes no cycle of the port
        reg  [18:0] hd; wire [2:0] hx = xw(hd[8] ? n3(hd[10:9]) : hd[10:9]);
        assign wha[g] = {hd[18], hd[17:12], hd[18] ? hd[11:9] : {hd[8], hd[11], hx[g]}}; assign whd[g] = hd[7:0];
        always @(posedge clk) if (fr) hd <= {fk[5], eq, fk[4:2], sd, wus[g] ? es : ea};
        always @(posedge clk) begin if (wst[g] | ~fv) fk <= wgt2[g] ? nk : pkd;
            if (rst) begin wfr[g] <= 8'd1; wus[g] <= 0; whv[g] <= 0; fv <= 0; end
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
            if (iev & irow[6] == i[0]) begin era[i] <= irow[5:0]; erd[i] <= {inr[15:0], (igrp == 0) ? inr[31:24] : ip0}; end
            else if (ev & erow[6] == i[0]) begin era[i] <= erow[5:0]; erd[i] <= erec; end
        for (i = 0; i < 8; i = i + 1) if (wfo[i] & pu) begin wfq[i] <= rrow[5:0]; wfk[i] <= pkd; wfs[i] <= rec[31:24]; end
        wwen <= wrm;
        for (i = 0; i < 3; i = i + 1) begin
            wa[i] <= wrm[i] ? {r1[6] | wre, r1[5:0], wri[i]} : epop ? {1'b1, era[eh], {3{~eh}}} : wha[i];
            wdd[i] <= epop ? erd[eh][8*i +: 8] : whd[i];
        end
    end
    always @(posedge clk)
        if (rst) begin ep <= 0; wfo <= 8'd1; wfn <= 0; wne <= 0; wcen <= 3'b111; end
        else begin
            for (i = 0; i < 2; i = i + 1) ep[i] <= (iev & irow[6] == i[0]) | (ev & erow[6] == i[0]) | (ep[i] & ~(epop & eh == i[0])); wcen <= ~(wrm | {3{epop}} | whv);
            if (pu) wfo <= {wfo[6:0], wfo[7]}; wne <= pu | (|wne3) | (|whv);
            wfn <= wfm;
        end
    generate for (g = 0; g < 3; g = g + 1) begin : WAL
        sram_1024x8_t13 u_wal (.Q(wqi[8*g +: 8]), .CLK(i_clk), .CEN(wcen[g]), .WEN(wwen[g]), .A(wa[g]), .D(wdd[g]));
    end endgenerate

    // ---------------------------------------------------------------- DP
    wire mv; wire [2:0] ms, ms7; wire [4:0] mw = w[ms7]; wire mhi7; wire [179:0] mf; wire [23:0] md; wire [83:0] mk;
    wire pv; wire [2:0] ps; wire [6:0] prow; wire [47:0] pd;
    wire [3:0] viol; wire vf = |viol[1:0], vg = |viol[3:2];
    wire clrv;
    // window of a replay: every violated side moves out to the next wall
    function [7:0] wid; input [7:0] z, ms, me; input l, r; integer k; reg [7:0] a, b; begin a = 0; b = 0;
        for (k = 6; k >= 0; k = k - 1) a[k] = ~z[k] & (z[k+1] | (a[k+1] & ~ms[k+1]));
        for (k = 1; k <= 7; k = k + 1) b[k] = ~z[k] & (z[k-1] | (b[k-1] & ~me[k-1]));
        wid = z | (a & {8{l}}) | (b & {8{r}}); end endfunction
    wire [7:0] wzf = wid(zmf, FS, FE, viol[0], viol[1]), wzg = wid(zmg, GS, GE, viol[2], viol[3]);
    wire [7:0] zfk = zf, zgk = zg; wire [2:0] sfk = fsl(zf), sgk = fsl(zg);
    wire mhi; wire [2:0] pm5;
    wire big;
    always @(posedge clk) if (rst) ovf <= 1'b0; else ovf <= fwd & (ovf | big | (indone & sl1));
    dp u_dp (.clk(clk), .rst(rst), .sgr(sgr), .jv(jv), .pg(pg), .psr(psr), .psw(psw), .psn(psn), .rr({polx, rr[22:0]}), .rr0(rr[0]), .jfs(jfs), .jrs(jrs),
        .vp(vp & ~out & ~npp), .hp(hp), .fwd(fwd), .big(big), .firstp(hp ? &rp[5:0] & ~fwd : ~|rp[5:0] & ~joinp), .lwp(lwp), .rwp(rwp), .joinp(joinp), .ip(ip), .shp(shp), .sp(sp), .rowp(rp),
        .sfp(sfp), .lnp(lnp), .f0p(f0p), .dlp(dlp), .elp(elp), .Xp(Xp), .wq(wq), .mv(mv), .mhi(mhi), .mhi7(mhi7), .ms(ms), .ms7(ms7), .mf(mf), .md(md), .mk(mk),
        .pv(pv), .ps(ps), .prow(prow), .pm5(pm5), .pd(pd), .rv(rv), .rh(rh), .rsl(rsl), .wtp(wtp), .rrow(rrow), .rec(rec), .ev(ev), .erow(erow), .erec(erec), .clrv(clrv), .viol(viol), .ug9(ug9), .uf9(uf9), .ugt9(ugt9), .uft9(uft9), .u9(u9), .us9(us9));

    // ---------------------------------------------------------------- join, backtrace, plan
    wire md_; wire [2:0] ks; wire [4:0] kl; wire [1:0] kd;
    wire [4:0] btc; wire [49:0] bta; wire [39:0] pq;
    wire btgo; reg gfw;                                      // gfw: the last seam was found, bt replays it top to bottom
    meet u_meet (.clk(clk), .v(mv), .hi(mhi7), .s(ms), .w(mw), .f(mf), .d(md), .k(mk), .done(md_), .imp(btgo), .ks(ks), .kl(kl), .kd(kd));
    // every new running best of the join starts a trace, the last one stays; no start in S_IN or S_SCAN (an op of a stopped join or of a reset)
    // Predictor: after the join the slab of the join column (pos) goes once more through the dp pipeline: js, jwl, jln, lnp, stages 4 to 8, flags at stage 9. No memory is used, no op is valid.
    always @(posedge clk) begin bq <= st == S_BT & ~bdone; if (~bq | ~pok) bqc <= 4'd0; else if (~&bqc) bqc <= bqc + 4'd1; pen <= bq & pok & bqc[3] & (bqc[2] | bqc[1]) & ~bdone; end
    pred u_pred (.clk(clk), .ug(ug9), .uf(uf9), .ugt(ugt9), .uft(uft9), .u(u9), .us(us9), .pos(pos), .en(pen), .pf(prf), .pg(prg));
    bt u_bt (.pf(prf), .pg(prg), .pos(pos), .pok(pok), .clk(clk), .rst(rst), .start(btgo & (st[2] | st[1])), .ks(ks), .kl(kl), .kd(kd), .w(w), .pcen_n(btc), .pa_n(bta), .pq(pq), .done(bdone), .t(t), .zf(zf), .zg(zg),
        .cf(fwd), .fstep(fstep), .fpos(fpos), .gstep(gstep), .gpos(gpos), .gfwd(gfw));

    // pointer memory: 5 macros, group g of a row in macro (g + row) mod 5
    function [2:0] pc; input [1:0] a, b; pc = (a == 2'd1) ? 3'd3 + {1'b0, b} : (a == 2'd2) ? {2'b11, |b} : {1'b0, b}; endfunction
    wire [4:0][7:0] pb;
    generate for (g = 0; g < 5; g = g + 1) begin : PE
        if (g < 4) assign pb[g] = {pd[10*g+8 +: 2], pc(pd[10*g+4 +: 2], pd[10*g+6 +: 2]), pc(pd[10*g +: 2], pd[10*g+2 +: 2])};
        else       assign pb[g] = {2'b00,           pc(pd[10*g+4 +: 2], pd[10*g+6 +: 2]), pc(pd[10*g +: 2], pd[10*g+2 +: 2])};
    end endgenerate
    reg  [4:0][9:0] pad; reg [4:0] pcn; reg pwn; reg [4:0][7:0] pdd;           // pdd: no flops
    generate for (g = 0; g < 5; g = g + 1) begin : PTR
        always @(posedge clk) begin
            pad[g] <= pv ? {prow, ps} : bta[10*g +: 10];
        end
        always @* begin
            case (pm5) 3'd0: pdd[g] = pb[g]; 3'd1: pdd[g] = pb[(g+4)%5]; 3'd2: pdd[g] = pb[(g+3)%5]; 3'd3: pdd[g] = pb[(g+2)%5]; default: pdd[g] = pb[(g+1)%5]; endcase
        end
        always @(posedge clk) if (rst) pcn[g] <= 1'b1; else pcn[g] <= pv ? 1'b0 : btc[g];
        sram_1024x8_t13 u_ptr (.Q(pq[8*g +: 8]), .CLK(i_clk), .CEN(pcn[g]), .WEN(pwn), .A(pad[g]), .D(pdd[g]));
    end endgenerate
    always @(posedge clk) pwn <= ~pv;

    // ---------------------------------------------------------------- output: pixels of consecutive queue entries, 4 per cycle
    reg         hv; reg [4:0] rem; reg hle4, hlt4; reg [5:0] hoq; reg [3:0] hor;       // head (idd) valid, pixels left, next pixel = 4 * group + offset, both one-hot; the offset (0 to 3) stays the same for a slab
    reg  [31:0] od, oa; reg [2:0][7:0] oq; reg [6:1] om; reg ov, ova;   // om: pixels that oa holds (1, 2, 3), and per byte 'from oa', one-hot in front of the output flops
    wire [23:0][7:0] qh = fd[frp];
    // hle4, hlt4: rem <= 4, rem < 4
    wire        need2 = hv & hlt4;
    wire        emit = hv & (~need2 | fhv);
    wire        hend = emit & hle4;
    assign wd_ld = out & fhv & (~hv | hle4);
    reg  [6:0][7:0] mb;
    reg  [31:0] an, on; reg [4:0] fw;
    wire [4:0]  rem4 = rem - 5'd4;                          // of a slab whose first 4 - rem pixels went out with the slab before
    wire [4:0]  rn = fw - {3'd0, {rem[1] ^ rem[0], rem[0]} & {2{need2}}};
    always @* begin
        mb = 0; for (i = 0; i < 42; i = i + 1) if (4 * (i / 7) + i % 7 < 24) mb[i % 7] = mb[i % 7] | (idd[(4 * (i / 7) + i % 7) % 24] & {8{hoq[i / 7]}});
        an = 0; for (i = 0; i < 16; i = i + 1) an[8*(3 - i % 4) +: 8] = an[8*(3 - i % 4) +: 8] | (mb[i / 4 + i % 4] & {8{hor[i / 4]}});
        fw = fm[frp][4:0];
        on[31:24] = oa[31:24];                           // the missing bytes come from the next chunk
        on[23:16] = ({8{om[4]}} & oa[23:16]) | ({8{om[1]}} & oq[0]);
        on[15:8]  = ({8{om[5]}} & oa[15:8])  | ({8{om[1]}} & oq[1]) | ({8{om[2]}} & oq[0]);
        on[7:0]   = ({8{om[6]}} & oa[7:0])   | ({8{om[1]}} & oq[2]) | ({8{om[2]}} & oq[1]) | ({8{om[3]}} & oq[0]);
    end
    always @(posedge clk) begin
        oa <= an; oq <= qh[2:0]; om <= {rem != 5'd1 & rem != 5'd2 & rem != 5'd3, rem != 5'd1 & rem != 5'd2, rem != 5'd1, rem == 5'd3, rem == 5'd2, rem == 5'd1}; od <= on;
        if (rst) begin rem <= 5'd0; hor <= 4'd0; end
        else if (wd_ld) begin rem <= rn; hle4 <= rn[4:3] == 0 & (~rn[2] | rn[1:0] == 0); hlt4 <= rn[4:2] == 0; hoq <= 6'd1; hor <= ~need2 ? 4'd1 : {rem[1:0] == 2'd1, rem[1:0] == 2'd2, rem[1:0] == 2'd3, 1'b0}; end
        else if (emit) begin rem <= rem4; hle4 <= rem4[4:3] == 0 & (~rem4[2] | rem4[1:0] == 0); hlt4 <= rem4[4:2] == 0; hoq <= hoq << 1; end
    end
    always @(posedge clk) if (rst) begin hv <= 0; ova <= 0; ov <= 0; end else begin ova <= emit; ov <= ova; hv <= wd_ld | (hv & ~hend); end
    assign o_out_data = od; assign o_out_valid = ov;

    // ---------------------------------------------------------------- main FSM
    reg  [4:0] wt0, wt1; reg [7:0] tq; reg wup;          // new width of slab t, two cycles after w[t]; t one-hot; write w[t] (dc == 2)
    always @(posedge clk) begin wt0 <= w[t]; wt1 <= wt0 - 5'd1; tq <= 8'd1 << t; wup <= ~rst & st == S_DRN & dc == 4'd1 & shift; end
    reg  idle; always @(posedge clk) idle <= ~fhv & ~ghv & ~fpr & ~gpr & ~wne & ~|ep;      // all memory writes done, one cycle old (nothing new can start where it is used); icen must load nothing but its macro

    reg  dend;                                           // last cycle of S_DRN (dc == 4)
    always @(posedge clk) if (rst) dend <= 1'b0; else dend <= st == S_DRN & dc == 4'd3;
    reg  vany, rpl; assign rpl_ = rpl;                                      // a wall check failed; replay the violated halves (st stays in S_JOIN / S_MEET for the cycle in between)
    always @(posedge clk) vany <= |viol | ovf;
    always @(posedge clk) if (rst) rpl <= 1'b0; else rpl <= ((st == S_JOIN & js[2] & (js[1] | js[0])) | st == S_MEET) & (|viol | ovf) & idle & ~rpl;
    assign clrv = (st == S_BT) | (st == S_IN) | (st == S_SCAN & dc == 4'd14);
    always @(posedge clk) begin
        if (inv & igrp == 0 & islab == 0 & irow == 0) seam <= i_seam_num[5:0]; else if (st == S_MEET & md_ & ~vany) seam <= seam - 6'd1;
        sl1 <= seam == 6'd1;
    end
    always @(posedge clk)
        if (rst) begin
            st <= S_IN; cold <= 1; fwd <= 1; nf6 <= 0; shift <= 0; ran <= 2'b01; phf <= 0; phg <= 0; act <= 2'b01; nf <= 0; ng <= 0; tmf <= 0; tmg <= 0; nx <= 0; bv <= 0; dc <= 0;
            zmf <= 8'hff; zmg <= 8'hff; s0f <= 0; s1f <= 3'd1; s0g <= 0; jv <= 0; jhi <= 0; js <= 0; jsel <= 0; gfw <= 0; out <= 0; orow <= 0; osl <= 0; oact <= 0;
            for (i = 0; i < 7; i = i + 1) w[i] <= 5'd24; w[7] <= 5'd20;
        end else begin
            if (tmf != 0) tmf <= tmf - 3'd1;
            if (tmg != 0) tmg <= tmg - 3'd1;
            jsel <= jsn;
            for (i = 0; i < 8; i = i + 1) if (wup & tq[i]) w[i] <= wt1;      // dc == 2: all ops have read it
            if (start) begin
                nx <= ~pick;
                if (pick) begin tmg <= 3'd5; phg <= inp; if (~inp) begin ng <= ng + 6'd1; if (&ng) act[1] <= 1'b0; end end
                else      begin tmf <= 3'd5; phf <= inp; if (~inp) begin nf <= nf + 6'd1; if (&nf) begin nf6 <= fwd & ~nf6; act[0] <= fwd & ~nf6; end end end
            end
            if (start) bv <= 1'b1; else if (bv & bok & blst) bv <= 1'b0;
            case (st)
                S_IN, S_SCAN: begin dc <= {4{w07}}; js <= 0; if (act == 0 & ~bv) st <= S_DRN; end
                S_DRN: begin
                    if (dc != 4'd14) dc <= dc + 4'd1;
                    if (dend) begin
                        shift <= 0; cold <= 0; nx <= 0; st <= S_JOIN; js <= 0;      // before the wall checks are known: a violation stops the join
                    end
                end
                S_JOIN: begin                            // js runs one step ahead of jln/jsel
                    if (js == 0 & ~jv) begin jv <= 1; jhi <= 0; js <= 3'd1; end
                    else begin jhi <= ~jhi; if (jhi) begin js <= js + 3'd1; if (jsel[7]) begin jv <= 0; js <= 0; st <= S_MEET; end end end end
                S_MEET: if (md_ & ~vany) begin st <= S_BT; gfw <= sl1; end
                S_BT: begin js <= pos[7:5]; if (bdone) begin                         // a trace takes longer than the join: no start can come with its end
                    shift <= 1; nx <= 0; nf <= 0; ng <= 0; act <= 2'b11; ran <= 2'b11;
                    zmf <= zfk; fwd <= 0; zmg <= fwd ? 8'hff : zgk; s0f <= sfk; s1f <= fsn(zfk); s0g <= fwd ? 3'd0 : sgk;
                    if (gfw) begin st <= S_OUT; out <= 1; act <= 0; oact <= 1; end else st <= S_SCAN;
                end end
                S_OUT: if (oiss) begin osl <= osl + 3'd1; if (&osl) begin orow <= orow + 7'd1; if (&orow) oact <= 0; end end
            endcase
            if (rpl) begin       // replay the violated halves
                dc <= 4'd14; act <= {vg | fwd, vf}; ran <= {vg | fwd, vf}; fwd <= 0; st <= S_SCAN; jv <= 0; js <= 0; jhi <= 0; nx <= 0;
                zmf <= wzf; zmg <= wzg; s0f <= fsl(wzf); s1f <= fsn(wzf); s0g <= fsl(wzg);
            end
        end
endmodule
// v7 DP datapath: 24 lanes shared by the forward half (h=0, rows 0..63) and the backward half (h=1, rows 127..64).
// Stages: p = pixels in Xp, pixels of the row before read, 4 = pixels in X, old M and keys read, 5 = pixel differences, 6 = candidate sums,
// 7 = choice made, new M formed, old keys read again, 8 = new M written, 9 = wall record, new keys written, 10 = wall check.
// Keys are compared once, at stage 5: gt = left gap beats own gap, ge = right gap beats (or ties) left gap; stage 8 decodes, stage 9 only selects.
// A new row of the same half may start 6 cycles after the last one.
module dp #(parameter [7:0] FS = 8'h7e, FE = 8'h7e, GS = 8'h54, GE = 8'h2a) (    // slabs with a start wall (lane 1) / an end wall (lane w-2), per half
    input                clk, rst,
    input                fwd,                                       // forward DP through row 127: rows 64.. use the G registers with the tie rule of F
    output reg           big,                                       // a forward cost of 16128 or more: one more row (at most 255) could wrap
    // join: row 64 pixels are read from the G array and come back as Xp
    input        [7:0]   sgr, input jv, output [23:0][7:0] pg,
    // pixel store: slot of the op in stage p, slot of the slab behind it (join); rr: stage 3 pixels with the last one at 23
    input        [9:0]   psr, psw, psn, input [23:0][7:0] rr, input [7:0] rr0, input jfs, jrs,
    // stage p token; all inputs are registers
    input                vp, hp, firstp, lwp, rwp, joinp, ip, shp,  // ip: upper 12 lanes; shp: slab lost its column in this pass (first row moves the held values)
    input        [2:0]   sp,
    input        [6:0]   rowp,
    input        [7:0]   sfp,                                       // one-hot slab of a forward or join op; sgr: of a backward op, or of the join op one stage earlier
    input        [23:0]  lnp,                                       // one-hot last valid lane
    input                f0p,                                       // window holds slab 0 too (for the wrap pixel of slab 7)
    input                elp,                                       // the first or one of the last two pixels of this row was deleted: the edge word changes
    input                dlp,                                       // the deleted pixel of this row was the last one
    input  [23:0][7:0]   Xp,
    input        [23:0]  wq,                                        // wall / edge word of this op
    // join result stream
    output               mv, mhi, mhi7,
    output       [2:0]   ms, ms7,                                   // ms7: ms one cycle earlier
    output       [179:0] mf,                                        // F + G
    output       [23:0]  md,
    output       [83:0]  mk,
    // pointer write (stage 8 values)
    output               pv, output [2:0] ps, output [6:0] prow, output [2:0] pm5, output [47:0] pd,
    // wall record write (stage 9 values)
    input        [1:0]   wtp,                                       // forward record read by this op: which two macros hold it
    output       [1:0]   rv, output rh, output [2:0] rsl, output [6:0] rrow, output [31:0] rec,
    // edge record write (stage 4)
    output               ev, output [6:0] erow, output [23:0] erec,
    output       [23:0]  ug9, uf9, output ugt9, uft9, output reg u9, output [2:0] us9,     // gaps of slab us9 whose two paths have not met since the first row, backward and forward, and of the last two gaps, behind an end wall (or); u9: upper op of a join slab
    input                clrv,
    output reg   [3:0]   viol                                       // wall violated {G right, G left, F right, F left}
);
    localparam U = 2'd0, L = 2'd1, R = 2'd2;
    integer i;
    genvar g;
    // |a - b| in two steps: difference with its sign first, the sign is applied as an inversion plus carry in the adder of the next stage
    function [8:0] df; input [7:0] a, b; df = {1'b0, a} - {1'b0, b}; endfunction
    // Partial w9: apply the sign XOR on the D input of the stage-5
    // diagonal regs. Only its +1 correction travels to the next adder.
    // CU retains the w9 scheduling: its XOR is done in stage 6.
    function [8:0] mag;
        input [7:0] a,b;
        reg [8:0] d;
        begin d=df(a,b); mag={d[8], d[7:0] ^ {8{d[8]}}}; end
    endfunction
    function [13:0] adm; input [13:0] m; input [8:0] d; reg [14:0] t; begin t = {m, d[8]} + {6'd0, d[7:0], d[8]}; adm = t[14:1]; end endfunction
    function [2:0] pc; input [1:0] a, b; pc = (a == L) ? 3'd3 + {1'b0, b} : (a == R) ? {2'b11, |b} : {1'b0, b}; endfunction
    function [6:0] mx; input [6:0] a, b; mx = (b[6:1] >= a[6:1]) ? b : a; endfunction    // larger merge row, tie: the right gap
    function [5:0] msum; input [6:0] x; msum = {3'b0, x[2:0]} + {2'b0, x[5:3], 1'b0} + {3'b0, x[5:3]} + {3'b0, x[6], 2'b0}; endfunction    // 8 = 3, 64 = 4 (mod 5): at most 32
    function [2:0] mod5; input [5:0] y; mod5 = (y >= 6'd30) ? y - 6'd30 : (y >= 6'd25) ? y - 6'd25 : (y >= 6'd20) ? y - 6'd20 : (y >= 6'd15) ? y - 6'd15 : (y >= 6'd10) ? y - 6'd10 : (y >= 6'd5) ? y - 6'd5 : y; endfunction

    // ---------------------------------------------------------------- tokens
    reg v4, h4, first4, lw4, rw4, join4, sh4, dl4;
    reg [2:0] s4; reg [6:0] row4; reg [23:0] ln4;
    reg v5, v6, v7, v8, v9, v10, h5, h6, h7, h8, h9, h10, first5, first6, first7, first8, first9, first10, lw5, lw6, lw7, lw8, lw9, lw10, rw5, rw6, rw7, rw8, rw9, rw10;
    reg j5, j6, j7, i4, i5, i6, i7, sh5, sh6, sh7, sh8;
    reg [2:0] s5, s6, s7, s8, s9;
    reg [6:0] row5, row6, row7, row8, row9;
    reg [2:0] m5r, m7; reg [5:0] y6;
    reg tr7, tr8, tl7, tl8;                                              // slab with an end wall / a start wall
    reg [23:0] x7, x8;                                                   // wall lane: lane 1 of an even slab, lane w-2 of an odd slab
    reg [23:0] q7;                                                   // lane w-2 of a slab with a right wall
    reg [23:0] ln5, ln6, ln7, ln8;
    always @(posedge clk)
        if (rst) begin v4 <= 0; join4 <= 0; v5 <= 0; v6 <= 0; v7 <= 0; v8 <= 0; v9 <= 0; v10 <= 0; j5 <= 0; j6 <= 0; j7 <= 0; end
        else begin v4 <= vp; join4 <= joinp; v5 <= v4; v6 <= v5; v7 <= v6; v8 <= v7 & ~j7; v9 <= v8; v10 <= v9; j5 <= join4; j6 <= j5; j7 <= j6; end
    always @(posedge clk) begin
        h4 <= hp; first4 <= firstp; lw4 <= lwp; rw4 <= rwp; sh4 <= shp; s4 <= sp; row4 <= rowp; ln4 <= lnp; i4 <= ip; i5 <= i4; i6 <= i5; i7 <= i6;
        h5 <= h4; h6 <= h5; h7 <= h6; h8 <= h7; h9 <= h8; h10 <= h9;
        first5 <= first4; first6 <= first5; first7 <= first6; first8 <= first7; first9 <= first8; first10 <= first9;
        lw5 <= lw4; lw6 <= lw5; lw7 <= lw6; lw8 <= lw7; lw9 <= lw8; lw10 <= lw9;
        rw5 <= rw4; rw6 <= rw5; rw7 <= rw6; rw8 <= rw7; rw9 <= rw8; rw10 <= rw9;
        sh5 <= sh4; sh6 <= sh5; sh7 <= sh6; sh8 <= sh7;
        s5 <= s4; s6 <= s5; s7 <= s6; s8 <= s7; s9 <= s8;
        row5 <= row4; row6 <= row5; row7 <= row6; row8 <= row7; row9 <= row8; y6 <= msum(row5); m7 <= mod5(y6); m5r <= m7;
        ln5 <= ln4; ln6 <= ln5; ln7 <= ln6; ln8 <= ln7; q7 <= {1'b0, ln6[23:1]} & {24{rw6}};
        x8 <= x7; x7 <= (h6 ? GE[s6] : FE[s6]) ? {1'b0, ln6[23:1]} : 24'd2; tr7 <= h6 ? GE[s6] : FE[s6]; tr8 <= tr7; tl7 <= h6 ? GS[s6] : FS[s6]; tl8 <= tl7;
    end
    wire [23:0] l25 = {1'b0, ln5[23:1]}, l28 = {1'b0, ln8[23:1]};   // lane w-2
    wire        keep5 = ~(j5 & ~i5);          // join: both copies of a slab see the same left neighbour

    reg [23:0] r4, r5, r6, r7; reg [20:0] r8, r9; reg [6:0] rk10;        // wall word; later {key, M}
    reg  [1:0] wtq; wire [15:0] f16 = wtq[1] ? r4[23:8] : wtq[0] ? {r4[7:0], r4[23:16]} : r4[15:0];      // bytes {1,0}, {0,2}, {2,1}

    // ---------------------------------------------------------------- frontier storage
    reg  [7:0]  sf4, sg4, sk4, o7, o8, q9, ok7, ok8;                               // one-hot slab selects
    wire [23:0][7:0]  prd;
    reg  [9:0]  ps4;
    wire [23:0][13:0] mfr, mgr;
    wire [23:0][6:0]  kr, k8;                                        // old keys at stage 4 and again at stage 8
    wire [6:0]  k70;                                                 // key of lane 0 at stage 7
    wire [7:0]  pg0;
    wire [13:0] mf0, mg0;
    reg  [23:0][14:0] wm8;
    wire [23:0][13:0] wmw;                                           // what the arrays store
    reg  [23:0][7:0]  X;
    reg  [23:0][6:0]  wk;
    reg  [23:0][1:0]  d8;
    always @(posedge clk) begin
        sf4 <= sfp & {8{~(joinp & fwd)}}; sk4 <= joinp ? sfp : sgr;
        sg4 <= (sgr & {8{~jv & ~joinp}}) | ({8{j5}} & 8'd1 << s5);              // join: G is read at stage 6
        o7 <= 8'd1 << s6; o8 <= o7; q9 <= o8;
        ok7 <= (8'd1 << s6) & {8{~fwd}}; ok8 <= ok7;                         // the same for the key reads, 0 in the forward first pass
    end
    // The slab-7 array stores this duplicate at 19, not 23: the
    // right diagonal out of the image is masked, so drl5 is unused.
    // For the other seven slabs:
    // Lane 23 is either the actual last pixel or unused. In either
    // case store the last pixel there, so pu4[23] replaces the two
    // 8-entry last-pixel caches without an extra read or any new mux.
    reg [7:0] xl4;
    wire [191:0] pwrite = {xl4,X[22:0]};
    always @(posedge clk) ps4 <= psw;
    farr8 u_px (.clk(clk), .we(ps4 & {10{v4 & ~join4}}), .wd(pwrite), .re(psr), .rd(prd), .re0(psn), .rd0(pg0));
    reg wf8, wg8;                                                       // v8 & ~h8, v8 & h8
    always @(posedge clk) if (rst) begin wf8 <= 0; wg8 <= 0; end else begin wf8 <= v7 & ~j7 & ~h7; wg8 <= v7 & ~j7 & h7; end
    farr14 u_mf (.clk(clk), .we(o8 & {8{wf8}}),            .wd(wmw), .re(sf4), .rd(mfr), .re0({sf4[6:0], 1'b0}), .rd0(mf0));
    farr14 u_mg (.clk(clk), .we(o8 & {8{wg8}}),            .wd(wmw), .re(sg4), .rd(mgr), .re0({sg4[6:0], 1'b0}), .rd0(mg0));
    farr7 u_kg (.clk(clk), .we(q9 & {8{v9 & h9}}),           .wd(wk), .re(sk4), .rd(kr), .re0(ok8), .rd0(k8), .re1(ok7), .rd1(k70));
    assign pg = prd;

    // ---------------------------------------------------------------- stage p -> 4: pixels, pixels of the previous row, both ends of the slab
    reg  [23:0][7:0] pu4;
    reg  [7:0]  xm4, lf4, rt4, p0;                         // last, last but one pixel; left / right neighbours
    reg         rj4, rk4;                                                 // join, lower lanes: the right neighbour comes from the image memory, now in stage 3
    reg         rn4;                                                 // the right neighbour is lane 0 of the op behind
    wire [23:0][7:0] pun = prd | (rr & {192{jfs}});
    reg  [7:0]  xln, xmn;
    always @* begin
        xln = 0; xmn = 0;
        for (i = 0; i < 24; i = i + 1) begin xln = xln | ({8{lnp[i]}} & Xp[i]); if (i > 0) xmn = xmn | ({8{lnp[i]}} & Xp[i-1]); end
    end
    always @(posedge clk) if (vp) begin
        X <= Xp; if (~(joinp & ip)) pu4 <= pun; xl4 <= xln; xm4 <= xmn;
        if (~(joinp & ip)) lf4 <= (sp == 3'd0) ? (dlp ? wq[23:16] : wq[15:8]) : xl4;     // join: both copies of a slab see the same left neighbour
        rt4 <= joinp ? pg0 : f0p ? p0 : wq[7:0]; rn4 <= joinp ? ip : sp != 3'd7; rj4 <= joinp & ~ip & jrs; rk4 <= joinp ? ~ip & ~jrs : sp == 3'd7;     // one-hot
    end

    // ---------------------------------------------------------------- stage 4 -> 5: pixel differences, old M and keys
    always @(posedge clk) if (v4 & s4 == 3'd0) p0 <= X[0];
    wire [7:0] lft0 = lf4;
    wire [7:0] rgtl = ({8{rn4}} & Xp[0]) | ({8{rj4}} & rr0) | ({8{rk4}} & rt4);
    reg  ev4; assign ev = ev4;                                       // slab 7 of a row with a new edge word; rt4 is the first pixel, computed or from the old word
    always @(posedge clk) if (rst) ev4 <= 0; else ev4 <= vp & ~joinp & elp & (sp == 3'd7);
    assign erow = row4; assign erec = {xm4, xl4, rt4};
    reg  [23:0][8:0]  cu6;                                         // {sign, difference}
    reg  [23:0][8:0]  dl5, dr5;                                    // {correction, complemented if negative}
    reg  [23:0] ci7;
    reg  [23:0][7:0]  ac7;                                           // own cost; join: G, whose high bits are needed for 12 lanes only
    reg  [11:0][5:0]  gh7;
    wire [23:0][13:0] ad7;
    generate for (g = 0; g < 24; g = g + 1) begin : AD assign ad7[g] = {gh7[g % 12], ac7[g]}; end endgenerate
    reg  [23:0][13:0] m5;
    reg  [23:0][6:0]  k5;
    reg  [23:0][7:0]  X5; reg [7:0] lf5, rg5;                        // pixels once more: the own cost is formed in stage 5
    reg  [8:0]  drl5;                                          // same for the last lane, whose right neighbour is in the next chunk
    reg  [13:0] mn5;                                                 // M right of the last lane
    generate for (g = 0; g < 24; g = g + 1) begin : D
        wire [7:0] pl = (g == 0) ? lft0 : X[(g + 23) % 24];
        wire [7:0] pr = X[(g + 1) % 24];                             // lane 23 is always handled as last lane
        always @(posedge clk) begin
            X5[g] <= X[g]; dl5[g] <= mag(pu4[g], pl); dr5[g] <= mag(pu4[g], pr);
            m5[g] <= mfr[g] | (mgr[g] & {14{~join4}});
        end
    end endgenerate
    always @(posedge clk) begin lf5 <= lft0; rg5 <= rgtl; drl5 <= mag(pu4[23], rgtl); mn5 <= mf0 | (mg0 & {14{~join4}}) | {{6{s4 == 3'd7}}, 8'd0};  // no right neighbour: larger than every own M (at most 63 * 255), so the right side never wins
    k5 <= kr; end

    // ---------------------------------------------------------------- stage 5 -> 6: candidate sums, key bits for ties
    reg  [23:0] ln5m; always @(posedge clk) ln5m <= ln4 & {24{v4}};   // for the last-lane selects only; a slab has at least 6 lanes
    reg  [13:0] mlp, ml; reg [6:0] klp, kl, klp2, kl2;               // last lane, last but one, of the slab before
    reg  [23:0] gt6, gt7, gt8, ge6, ge7, ge8; reg gp6, gp7;          // gp: the first gap of this slab against the last but one of the slab before
    reg  [5:0]  wa5, wb5, wa6, wb6;                                  // the stored wall key is compared apart: left wall gaps 1, 2, right wall gaps w-3, w-4
    wire [5:0]  sk6 = r6[23:18];
    wire        c1w = (lw6 ? sk6 : wa6) > (lw6 ? wa6 : sk6);
    wire        c2w = ~((lw6 ? sk6 : wb6) > (lw6 ? wb6 : sk6));
    always @* begin wa5 = {6{lw5}} & k5[1][6:1]; wb5 = {6{lw5}} & k5[2][6:1];
        for (i = 5; i < 24; i = i + 1) begin wa5 = wa5 | ({6{rw5 & ln5m[i]}} & k5[i-2][6:1]); wb5 = wb5 | ({6{rw5 & ln5m[i]}} & k5[i-3][6:1]); end end
    always @(posedge clk) begin
        wa6 <= wa5; wb6 <= wb5; gp6 <= k5[0][6:1] >= klp2[6:1]; gp7 <= gp6; gt8 <= gt7; ge8 <= ge7;
        for (i = 0; i < 24; i = i + 1) begin
            gt7[i] <= ((i == 1 & lw6) | (i < 23 & ln6[(i + 1) % 24] & rw6)) ? c1w : gt6[i];
            ge7[i] <= ((i == 1 & lw6) | (i < 22 & ln6[(i + 2) % 24] & rw6)) ? c2w : ge6[i];
        end
    end
    always @* begin ml = 0; kl = 0; kl2 = 0; for (i = 5; i < 24; i = i + 1) begin ml = ml | ({14{ln5m[i]}} & m5[i]); kl = kl | ({7{ln5m[i]}} & k5[i]); kl2 = kl2 | ({7{ln5m[i]}} & k5[i-1]); end end
    always @(posedge clk) if (v5 & keep5) begin mlp <= ml; klp <= kl; klp2 <= kl2; end
    reg  [23:0][13:0] su;
    reg  [23:0][13:0] sl, sr;                                        // at most 64 * 255: a straight path never costs more
    reg  hk5; always @(posedge clk) hk5 <= h4 & ~fwd;                // backward tie rule
    reg  [23:0] kl6, kr6, km6; reg nl6;  // compares of the low 4 bits with these tie bits, done in stage 5; the high bits follow in stage 6
    //                                  // tie rules of G: win bit of the gap left / right of the lane, of the larger one; no right / left neighbour
    reg  [23:0] fu6, fl6, fr6;                                       // forced direction
    wire [13:0] srl = adm(mn5, drl5);
    generate for (g = 0; g < 24; g = g + 1) begin : S
        wire hold = (g == 0 & lw5) | (ln5[g] & rw5);
        wire mv1  = (g > 4 && g < 23) & first5 & sh5 & rw5 & ln5[g];                     // the held last value moves one lane down with the layout
        wire z    = j5 | (first5 & ~h5) | hold;                      // no own cost: join, row 0, held lanes
        wire [13:0] mln = (g == 0) ? mlp : m5[(g + 23) % 24];
        wire [13:0] srn = adm(m5[(g + 1) % 24], dr5[g]);
        wire [13:0] slw = adm(mln, dl5[g]), srw = (g == 23 || (ln5[g] & ~first5)) ? srl : srn;
        wire        rl0 = srw[3:0] < slw[3:0], rl1 = srw[3:0] <= slw[3:0];
        wire [6:0]  kp  = (g == 0) ? klp : k5[(g + 23) % 24];
        wire        gt  = kp[6:1] > k5[g][6:1];
        always @(posedge clk) begin gt6[g] <= gt; ge6[g] <= k5[(g + 1) % 24][6:1] >= kp[6:1]; end   // the last lane uses gp
        always @(posedge clk) begin
            su[g] <= (m5[g] & {14{~first5 | (hold & ~mv1)}}) | (m5[(g + 1) % 24] & {14{mv1}});
            sl[g] <= slw;
            sr[g] <= srw;
            cu6[g] <= df((g == 0) ? lf5 : X5[(g + 23) % 24], (g == 23 || ln5[g]) ? rg5 : X5[(g + 1) % 24]) & {9{~z}};
            kl6[g] <= {slw[3:0], 1'b0} < {m5[g][3:0], hk5 & ~kp[0]}; kr6[g] <= {srw[3:0], 1'b0} < {m5[g][3:0], hk5 & k5[g][0]}; km6[g] <= gt ? rl0 | (rl1 & hk5 & kp[0]) : rl0 | (rl1 & hk5 & k5[g][0]);
            fr6[g] <= g == 1 & lw5 & ~first5;
            fl6[g] <= l25[g] & rw5 & ~first5;
            fu6[g] <= first5 | hold;
        end
    end endgenerate
    always @(posedge clk) begin nl6 <= s5 == 3'd0; for (i = 0; i < 24; i = i + 1) begin ac7[i] <= (cu6[i][7:0] ^ {8{cu6[i][8]}}) | (mgr[i][7:0] & {8{j6}}); if (i < 12) gh7[i] <= (i6 ? mgr[(i + 12) % 24][13:8] : mgr[i][13:8]) & {6{j6}}; ci7[i] <= cu6[i][8]; end end

    // ---------------------------------------------------------------- stage 6 -> 7: choose
    reg  [23:0][13:0] lr7, su7;                                      // smaller side candidate, own column
    wire [23:0][13:0] b7;
    reg  dnl7, dnr7;                                                 // direction of lane 0 once more, only for the key of the slab before
    reg  [23:0] sd7, dr7;                                            // side taken, it is the right one
    wire [23:0][1:0]  d7;
    generate for (g = 0; g < 24; g = g + 1) begin : C
        wire kL = (g == 0) & nl6, kR = 1'b0;
        wire lu = ({sl[g][13:4], 1'b0} < {su[g][13:4], kl6[g]}) & ~kL;
        wire ru = ({sr[g][13:4], 1'b0} < {su[g][13:4], kr6[g]}) & ~kR;
        wire rl = (({sr[g][13:4], 1'b0} < {sl[g][13:4], km6[g]}) | kL) & ~kR;
        wire pr = fr6[g] | (~fl6[g] & rl & ~(g == 0 & fu6[0]));
        wire normal = ~(fu6[g] | fl6[g] | fr6[g]);
        wire sel_l = fl6[g] | (normal & lu & ~rl);
        wire sel_r = fr6[g] | (normal & ru & rl);
        wire sel_u = ~(fl6[g] | fr6[g]) & (fu6[g] | (~lu & ~ru));
        // The minimum is a side iff either side beats U. Select its
        // three low bits before this cut so the next carry chain
        // need not wait for the sd7-controlled 14-bit mux.
        reg [2:0] low;
        if (g == 0) begin : N0 always @(posedge clk) begin dnl7 <= sel_l; dnr7 <= sel_r; end end
        always @(posedge clk) begin
            low <= ({3{sel_l}} & sl[g][2:0]) | ({3{sel_r}} & sr[g][2:0]) | ({3{sel_u}} & su[g][2:0]);
            lr7[g] <= pr ? sr[g][13:0] : sl[g][13:0]; su7[g] <= su[g]; dr7[g] <= pr;
            sd7[g] <= fl6[g] | fr6[g] | (~fu6[g] & (ru | lu));
        end
        assign b7[g] = {sd7[g] ? lr7[g][13:3] : su7[g][13:3],low};
        assign d7[g] = {sd7[g] & dr7[g], sd7[g] & ~dr7[g]};           // U = 0, L = 1, R = 2
    end endgenerate
    // the join uses the stage 8 registers: M (F + G from the own-cost adder), direction and key of 12 lanes
    reg  j8, i8, i9;
    reg  [23:0][6:0] k9;                                             // old keys of stage 8, one cycle later: also the key input of the join
    always @(posedge clk) if (rst) j8 <= 0; else j8 <= v7 & j7;
    always @(posedge clk) begin i8 <= i7; i9 <= i8; end
    assign mv = j8; assign mhi = i8; assign mhi7 = i7; assign ms = s8; assign ms7 = s7;
    generate for (g = 0; g < 12; g = g + 1) begin : J
        assign mf[15*g +: 15] = i8 ? wm8[g + 12] : wm8[g];
        assign md[2*g +: 2]   = i8 ? d8[g + 12] : d8[g];
        assign mk[7*g +: 7]   = {i9 ? k9[g + 12][6:1] : k9[g][6:1], (i9 ? k9[g + 12][0] : k9[g][0]) & ~fwd};     // seam 1: the left column wins
    end endgenerate

    // ---------------------------------------------------------------- stage 7 -> 8: new M, final directions, key maxima
    always @(posedge clk) begin if (vp) begin r4 <= wq; wtq <= wtp; end
        r5 <= h4 ? r4 : {7'd0, f16[15:13], 1'b0, f16[12:0]}; r6 <= r5; r7 <= r6; r8 <= {r7[23:17], r7[13:0]}; r9 <= r8; rk10 <= r9[20:14]; end
    function [3:0] pdec; input [2:0] c; case (c) 3'd0: pdec = {U, U}; 3'd1: pdec = {U, L}; 3'd2: pdec = {U, R}; 3'd3: pdec = {L, U}; 3'd4: pdec = {L, L}; 3'd5: pdec = {L, R}; 3'd6: pdec = {R, U}; default: pdec = {R, R}; endcase endfunction
    wire [3:0] rp7 = pdec(r7[16:14]);
    reg  [6:0]  klq9, k80;                                           // at stage 9: last key of the slab before, first key of the slab behind
    reg  [6:0]  klq, kl8, ga, gb, kk9, kk10;
    reg  [13:0] nw, nw9;                     // wall lane: lane 1 of an even slab, lane w-2 of an odd slab
    reg  [1:0]  dw, dw8;
    reg  [13:0] nl9;                         // lane 1 once more, for a slab with both kinds
    reg         chl9, chl10;                 // a start wall in a slab that also has an end wall
    wire left8 = ~tr8, wall8 = lw8 | rw8;
    generate for (g = 0; g < 24; g = g + 1) begin : N
        wire [15:0] wms = {1'b0, b7[g], ci7[g]} + {1'b0, ad7[g], ci7[g]};
        reg  wl8;                                                    // wall lane: the stored M is kept
        always @(posedge clk) begin wl8 <= (g == 1 & lw7) | q7[g]; wm8[g] <= wms[15:1]; end
        assign wmw[g] = wl8 ? r8[13:0] : wm8[g][13:0];
        always @(posedge clk) d8[g] <= ((g == 0 & lw7) | q7[g]) ? rp7[3:2] : ((g == 1 & lw7) | (ln7[g] & rw7)) ? rp7[1:0] : d7[g];
        always @(posedge clk) k9[g] <= k8[g];
    end endgenerate
    always @* begin
        nw = 0; dw = 0; kl8 = 0; ga = 0; gb = 0;
        for (i = 0; i < 24; i = i + 1) begin
            nw  = nw  | ({14{x8[i]}} & wm8[i][13:0]); dw = dw | ({2{x7[i]}} & d7[i]);
            kl8 = kl8 | ({7{ln8[i]}} & k8[i]);
            gb  = gb  | ({7{x8[i]}} & k8[i]);
            if (i > 0) ga = ga | ({7{x8[i]}} & k8[i-1]);
        end
    end
    always @(posedge clk) begin
        nw9 <= nw; nl9 <= wm8[1][13:0]; chl9 <= lw8 & tr8; chl10 <= chl9; dw8 <= dw;
        if (v8) klq <= kl8; klq9 <= klq; k80 <= k70;
        kk9 <= (wall8 ? rw8 : dw8 == L) ? ga : gb; kk10 <= kk9;      // check: gap to the inner neighbour; record: selected key
    end
    // slab 7 has 20 columns while fwd is set
    reg  [23:0] hi8; always @* for (i = 0; i < 24; i = i + 1) hi8[i] = (&wm8[i][13:8]) & (i < 20 | s8 != 3'd7);
    always @(posedge clk) if (rst) big <= 1'b0; else big <= v8 & |hi8;
    assign pv = v7 & ~j7; assign ps = s7; assign prow = row7; assign pm5 = m5r; assign pd = d8;

    // ---------------------------------------------------------------- stage 8 -> 9 -> 10: new keys
    // The winner of the old gaps between the two children. c1, c2: directions of the lanes left and right of the gap; a, b, n: old gap to the left, own,
    // to the right; x: a gap outside of the slab or the stored key of a wall; no old gap in between: a merge, seed.
    reg  fk8; always @(posedge clk) fk8 <= first7 | fwd;             // seed every key: first row, or any row of the forward first pass (no backward key exists yet and none is used)
    reg  in8; reg [23:0] nxt8;                                       // not the last slab; the right neighbour of the gap is lane 0 of the op behind
    always @(posedge clk) begin in8 <= s7 != 3'd7; for (i = 0; i < 24; i = i + 1) nxt8[i] <= (i == 23) | (ln7[i] & ~first7); end
    wire l2n = dnl7 & in8, r2n = dnr7 & in8;
    reg [5:0] rc9;
    always @(posedge clk) rc9 <= row8[5:0] | {6{first8}};
    wire [6:0] xk9 = rw9 ? r9[20:14] : k80;                          // the last lane of a slab with a right wall is held
    // Forward gaps: flag = the paths of both neighbours have not met since row 0. Old gaps between the two parents: OR of their flags, none: they met. Gaps outside of a wall: 0.
    reg  [23:0] uf [0:7]; reg [23:0] ufr; reg uf70, ufl; wire [23:0] ufn; wire ufk = |(ln8 & ufr);      // read at stage 8 (lane 0 of the slab behind: stage 7), written at its end
    always @* begin ufr = 0; uf70 = 0; for (i = 0; i < 8; i = i + 1) begin ufr = ufr | ({24{o8[i]}} & uf[i]); uf70 = uf70 | (o7[i] & uf[i][0]); end end
    always @(posedge clk) begin if (v8) ufl <= ufk; for (i = 0; i < 8; i = i + 1) if (o8[i] & wf8) uf[i] <= ufn; end
    assign us9 = s9;
    always @(posedge clk) if (rst) u9 <= 1'b0; else u9 <= j8 & i8;
    // flags of the slab at stage 9, from the registered keys: the read path of the keys has no extra load
    reg [23:0] ln9, ufr9; always @(posedge clk) begin ln9 <= ln8; ufr9 <= ufr; end
    wire [23:0] ug1; wire [23:0] e9 = ln9 | {1'b0, ln9[23:1]}; assign ugt9 = |(ug1 & e9); assign uft9 = |(ufr9 & e9);
    generate for (g = 0; g < 24; g = g + 1) begin : UG
        wire vl;                                                     // not one of the last two gaps
        if (g < 22) assign vl = |ln9[23:g+2]; else assign vl = 1'b0;
        assign ug1[g] = &k9[g][6:1]; assign ug9[g] = ug1[g] & vl; assign uf9[g] = ufr9[g] & vl;
    end endgenerate
    generate for (g = 0; g < 24; g = g + 1) begin : K
        wire ex  = (g == 0 & lw8) | ((ln8[g] | l28[g]) & rw8);       // outside of a wall: the key stays
        wire nxt = nxt8[g];
        wire l1 = d8[g] == L, r1 = d8[g] == R, l2 = nxt ? l2n : d8[(g + 1) % 24] == L, r2 = nxt ? r2n : d8[(g + 1) % 24] == R;
        wire ngt = nxt ? gt7[0] : gt8[(g + 1) % 24];                 // own beats right
        wire nge = nxt ? gp7 : ge8[g];                               // right beats left
        wire fa = (g == 0) ? ufl : ufr[(g + 23) % 24], fn = nxt ? uf70 : ufr[(g + 1) % 24];
        assign ufn[g] = ~ex & (first8 | (l1 & fa) | (~r1 & ~l2 & ufr[g]) | (r2 & fn));
        wire on = ~fk8 & ~ex;
        wire sa = on & l1 & (l2 | (gt8[g] & ~(r2 & nge)));
        wire sn = (first8 & ex & sh8 & rw8) | (on & r2 & (r1 | ((l1 & gt8[g]) ? nge : ~ngt)));     // first row: held keys move one lane down with the layout
        wire sd = fk8 ? ~ex : on & ((~l1 & ~r1 & l2) | (r1 & ~l2 & ~r2));     // R then L: only at a violated wall, the key stays
        wire xa = g == 1 & lw8;                                      // left gap is the stored key
        wire xn = nxt | (g < 22 & ln8[(g + 2) % 24] & rw8);          // right gap is the one of the next slab or the stored key
        reg  a9, b9, n9, x9, seed9, win9;
        always @(posedge clk) begin a9 <= sa & ~xa; n9 <= sn & ~xn; x9 <= (sa & xa) | (sn & xn); seed9 <= sd; win9 <= sd & ~first8 & r1; b9 <= ~(sa | sn | sd); end
        wire [6:0] a = (g == 0) ? klq9 : k9[(g + 23) % 24];
        wire [6:0] x = (g == 1) ? r9[20:14] : xk9;                   // lane 1 is never the last lane
        always @* wk[g] = ({7{a9}} & a) | ({7{b9}} & k9[g]) | ({7{n9}} & k9[(g + 1) % 24]) | ({7{x9}} & x) | {{6{seed9}} & rc9, win9};
    end endgenerate

    // ---------------------------------------------------------------- stage 9: wall record; 9 -> 10 -> 11: wall check
    reg  [1:0] wa, wb, o9, o10; reg [2:0] pr9; reg lta, eqa, ltb, eqb; wire lt10 = chl10 ? ltb : lta, eq10 = chl10 ? eqb : eqa;
    always @* begin wa = {2{left8}} & d8[0]; wb = {2{left8}} & d8[1]; for (i = 0; i < 24; i = i + 1) begin wa = wa | ({2{~left8 & l28[i]}} & d8[i]); wb = wb | ({2{~left8 & ln8[i]}} & d8[i]); end end
    always @(posedge clk) begin pr9 <= pc(wa, wb); o9 <= left8 ? wb : lw8 ? d8[1] : wa; o10 <= o9; lta <= nw9 < r9[13:0]; eqa <= nw9 == r9[13:0]; ltb <= nl9 < r9[13:0]; eqb <= nl9 == r9[13:0]; end
    // A record is written if the slab on the other side of the border is in the window too. Forward: start record (lane 1) in rd[15:0], end record (lane w-2) in rd[31:16],
    // {pair, M[12:0]}, M saturated at 8191. Backward: one record {key, pair, M} in rd[23:0].
    reg  rs9, re9; reg [2:0] pl9;
    always @(posedge clk) if (rst) begin rs9 <= 0; re9 <= 0; end
        else begin rs9 <= v8 & ~(fwd & h8) & tl8 & ~lw8; re9 <= v8 & ~(fwd & h8) & tr8 & ~rw8; end
    always @(posedge clk) pl9 <= pc(d8[0], d8[1]);
    wire [12:0] sat_s = nl9[12:0] | {13{nl9[13]}}, sat_e = nw9[12:0] | {13{nw9[13]}};
    assign rv = {re9, rs9}; assign rh = h9; assign rsl = s9; assign rrow = row9;
    assign rec = h9 ? {8'd0, kk9, pr9, nw9} : {pr9, sat_e, pl9, sat_s};
    wire inn = (o10 == (lw10 ? R : L));
    wire [6:0] zz = (o10 == U) ? kk10 : lw10 ? mx(rk10, kk10) : mx(kk10, rk10);
    reg  v11, h11, lw11, rw11, in11, eq11, lt11, kn11, zz11, or11, sa10, sa11;                    // sa: the stored M is saturated: unknown, so the window gets wider
    always @(posedge clk) if (rst) v11 <= 0; else v11 <= v10 & (lw10 | rw10) & ~first10;
    always @(posedge clk) begin h11 <= h10; lw11 <= lw10; rw11 <= rw10; in11 <= inn; eq11 <= eq10; lt11 <= lt10; kn11 <= kk10 != rk10; sa10 <= ~h9 & (&r9[12:0]); sa11 <= sa10; zz11 <= zz[0]; or11 <= o10 == R; end
    wire bad = sa11 | (in11 ? (~eq11 | (h11 & kn11)) :
               h11 ? (lt11 | (eq11 & (lw11 ? zz11 : ~zz11))) :
                     (lt11 | (eq11 & rw11 & or11)));
    always @(posedge clk) viol <= clrv ? 4'd0 : viol | ({4{v11 & bad}} & {h11 & rw11, h11 & lw11, ~h11 & rw11, ~h11 & lw11});
endmodule
// DP frontier storage: 8 slabs x 24 lanes x W bits. Selects are one-hot or zero (zero reads 0). wd is always a register output.
// Port 0 reads lane 0 only (farr8, farr14) or all lanes (farr7). A write at an edge is visible in the next cycle.
// One module per width: the course flow (read_file) builds default parameters only.
module farr14 #(parameter W = 14, P = 14) (
    input clk, input [7:0] we, input [24*W-1:0] wd,
    input [7:0] re, output [24*W-1:0] rd, input [7:0] re0, output [P-1:0] rd0);
    reg [24*W-1:0] mem [0:7];
    reg [24*W-1:0] a; reg [P-1:0] b; integer s;
    always @* begin a = 0; b = 0; for (s = 0; s < 8; s = s + 1) begin a = a | ({24*W{re[s]}} & mem[s]); b = b | ({P{re0[s]}} & mem[s][P-1:0]); end end
    assign rd = a; assign rd0 = b;
    // Slab 7 starts with twenty lanes and never grows.
    always @(posedge clk) begin
        for (s = 0; s < 7; s = s + 1) if (we[s]) mem[s] <= wd;
        if (we[7]) mem[7] <= {{4*W{1'b0}},wd[20*W-1:0]};
    end
endmodule
module farr8 #(parameter W = 8, P = 8) (
    input clk, input [9:0] we, input [24*W-1:0] wd,
    input [9:0] re, output [24*W-1:0] rd, input [9:0] re0, output [P-1:0] rd0);
    reg [24*W-1:0] mem [0:9];
    reg [24*W-1:0] a; reg [P-1:0] b; integer s;
    always @* begin a = 0; b = 0; for (s = 0; s < 10; s = s + 1) begin a = a | ({24*W{re[s]}} & mem[s]); b = b | ({P{re0[s]}} & mem[s][P-1:0]); end end
    assign rd = a; assign rd0 = b;
    always @(posedge clk) for (s = 0; s < 10; s = s + 1) if (we[s]) mem[s] <= wd;
endmodule
module farr7 #(parameter W = 7, P = 24*7) (
    input clk, input [7:0] we, input [24*W-1:0] wd,
    input [7:0] re, output [24*W-1:0] rd, input [7:0] re0, output [P-1:0] rd0,
    input [7:0] re1, output [W-1:0] rd1);
    reg [24*W-1:0] mem [0:7];
    reg [24*W-1:0] a; reg [P-1:0] b; reg [W-1:0] c; integer s;
    always @* begin a = 0; b = 0; c = 0; for (s = 0; s < 8; s = s + 1) begin a = a | ({24*W{re[s]}} & mem[s]); b = b | ({P{re0[s]}} & mem[s][P-1:0]); c = c | ({W{re1[s]}} & mem[s][W-1:0]); end end
    assign rd = a; assign rd0 = b; assign rd1 = c;
    // At most nineteen gaps in slab 7: no gap at the image edge.
    always @(posedge clk) begin
        for (s = 0; s < 7; s = s + 1) if (we[s]) mem[s] <= wd;
        if (we[7]) mem[7] <= {{5*W{1'b0}},wd[19*W-1:0]};
    end
endmodule
// Join tournament. f: forward plus backward cost of 12 lanes, contiguous runs of lanes. A key belongs to the gap AFTER its lane.
// Order between two columns of equal cost: the largest merge row in the gaps between them, the right-most gap on equal rows; its low bit = right one wins.
// The minimum cost needs no keys, so costs run one stage ahead: each stage registers "right is smaller" / "equal" and the
// lane, direction and keys of the same node follow one cycle later.
// Input: 16 consecutive ops (slab 0 low, 0 high, 1 low, ...). Last op sampled at edge n: done after n+5, ks/kl/kd after n+6 for ONE cycle.
// imp: ks/kl/kd changed at the last edge (a new running best), so a trace may start on them; the last imp of a join is the final winner.
// No reset port: v must be low for six cycles after power-up.
// Costs are split at bit 6: high minimum registered, low part selected after the register.
module meet(input clk, input v, input hi, input [2:0] s, input [4:0] w,
            input [179:0] f, input [23:0] d, input [83:0] k,
            output reg done, output reg imp, output [2:0] ks, output [4:0] kl, output [1:0] kd);
    genvar i;
    function [6:0] mx; input [6:0] a, b; mx = (b[6:1] >= a[6:1]) ? b : a; endfunction

    // key node: {dir[23:22], prefix valid[21], prefix (before the winner)[20:14], suffix (winner .. last gap)[13:7], all[6:0]}; returns {take b, node}
    function [24:0] kj;
        input lt, eq, vb; input [23:0] a, b;
        reg [6:0] btw; reg tk;
        begin
            btw = b[21] ? mx(a[13:7], b[20:14]) : a[13:7];
            tk = lt | (eq & btw[0]);
            kj = {tk, tk ? b[23:22] : a[23:22], tk | a[21],
                  tk ? (b[21] ? mx(a[6:0], b[20:14]) : a[6:0]) : a[20:14],
                  tk ? b[13:7] : (vb ? mx(a[13:7], b[6:0]) : a[13:7]),
                  vb ? mx(a[6:0], b[6:0]) : a[6:0]};
        end
    endfunction

    // ---- 0: inputs; 1: pair costs; 2: pair keys
    wire [14:0] c1 [0:5]; wire [5:0] v1; wire [23:0] n2 [0:5]; wire [5:0] o2;
    localparam T = 6;                                     // low bits of a cost
    generate for (i = 0; i < 6; i = i + 1) begin : P
        localparam [4:0] L = 2*i;
        wire [4:0] base = hi ? L + 5'd12 : L;
        reg va, vb, vc, hl, he, ll, le, vq, kc, odd, ltk, eqk;      // va, vb: set one cycle before the costs
        wire [14:0] ca = f[30*i +: 15], cb = f[30*i+15 +: 15]; reg [14:T] ch; reg [T-1:0] xa, xb;
        reg [1:0] da, db, dc, dd, dir;
        reg [6:0] kd_, ke, pre, suf, all; wire [6:0] ka = k[14*i +: 7], kb = k[14*i+7 +: 7];   // keys: one cycle after the costs
        wire l = vb & (cb[14:T] < ca[14:T]), lt = hl | (he & ll), eq = he & le, rt = ltk | (eqk & kd_[0]);
        wire [6:0] both = kc ? ke : kd_;
        always @(posedge clk) begin
            va <= w > base; vb <= w > (base + 5'd1);
            vc <= vb; ltk <= lt; eqk <= eq; da <= d[4*i +: 2]; db <= d[4*i+2 +: 2];
            ch <= l ? cb[14:T] : ca[14:T]; hl <= l; he <= vb & (cb[14:T] == ca[14:T]); xa <= ca[T-1:0]; xb <= cb[T-1:0]; ll <= cb[T-1:0] < ca[T-1:0]; le <= cb[T-1:0] == ca[T-1:0]; vq <= va;
            kc <= vc & (kb[6:1] >= ka[6:1]); kd_ <= ka; ke <= kb; dc <= da; dd <= db;
            odd <= rt; dir <= rt ? dd : dc; pre <= kd_; suf <= rt ? ke : both; all <= both;
        end
        assign c1[i] = {ch, lt ? xb : xa}; assign v1[i] = vq; assign n2[i] = {dir, odd, pre, suf, all}; assign o2[i] = odd;
    end endgenerate

    // ---- 2: quad costs; 3: quad keys
    wire [14:0] c2 [0:2]; wire [2:0] v2, v3; wire [23:0] n3 [0:2]; wire [1:0] l3 [0:2];
    generate for (i = 0; i < 3; i = i + 1) begin : Q
        reg [14:T] ch; reg [T-1:0] xa, xb; reg hl, he, ll, le, vq, vr, vr2, vs, vs2, ltk, eqk; reg [23:0] n; reg [1:0] ln;
        wire [14:0] a = c1[2*i], b = c1[2*i+1];
        wire l = v1[2*i+1] & (b[14:T] < a[14:T]), lt = hl | (he & ll), eq = he & le;
        wire [24:0] j = kj(ltk, eqk, vr2, n2[2*i], n2[2*i+1]);
        always @(posedge clk) begin
            ch <= l ? b[14:T] : a[14:T]; hl <= l; he <= v1[2*i+1] & (b[14:T] == a[14:T]); xa <= a[T-1:0]; xb <= b[T-1:0]; ll <= b[T-1:0] < a[T-1:0]; le <= b[T-1:0] == a[T-1:0]; vq <= v1[2*i]; vr <= v1[2*i+1];
            n <= j[23:0]; ln <= {j[24], j[24] ? o2[2*i+1] : o2[2*i]}; vs <= vq; vs2 <= vs; vr2 <= vr; ltk <= lt; eqk <= eq;
        end
        assign c2[i] = {ch, lt ? xb : xa}; assign v2[i] = vq; assign v3[i] = vs2; assign n3[i] = n; assign l3[i] = ln;
    end endgenerate

    // ---- 3: lanes 0..7 and 8..11; 4: keys of them, cost of all 12; 5: keys of all 12
    reg [14:T] h3, h4; reg [T-1:0] x3, y3, x4, y4; reg [14:0] c3b; reg hl3, he3, ll3, le3, hl4, he4, ll4, le4, v3a, v3b, v4a, v4b, v5, v4bk, v5p, lt3k, eq3k, lt4k, eq4k;
    reg [23:0] n4a, n4b, n5; reg [2:0] l4a; reg [1:0] l4b; reg [3:0] l5;
    wire lt3 = hl3 | (he3 & ll3), eq3 = he3 & le3, lt4 = hl4 | (he4 & ll4), eq4 = he4 & le4;
    wire [14:0] a2 = c2[0], b2 = c2[1], c3a = {h3, lt3 ? y3 : x3}, c4 = {h4, lt4 ? y4 : x4};
    wire la = v2[1] & (b2[14:T] < a2[14:T]), lb = v3b & (c3b[14:T] < c3a[14:T]);
    wire [24:0] ja = kj(lt3k, eq3k, v3[1], n3[0], n3[1]), jb = kj(lt4k, eq4k, v4bk, n4a, n4b);
    always @(posedge clk) begin
        h3 <= la ? b2[14:T] : a2[14:T]; hl3 <= la; he3 <= v2[1] & (b2[14:T] == a2[14:T]); x3 <= a2[T-1:0]; y3 <= b2[T-1:0]; ll3 <= b2[T-1:0] < a2[T-1:0]; le3 <= b2[T-1:0] == a2[T-1:0]; v3a <= v2[0]; c3b <= c2[2]; v3b <= v2[2];
        h4 <= lb ? c3b[14:T] : c3a[14:T]; hl4 <= lb; he4 <= v3b & (c3b[14:T] == c3a[14:T]); x4 <= c3a[T-1:0]; y4 <= c3b[T-1:0]; ll4 <= c3b[T-1:0] < c3a[T-1:0]; le4 <= c3b[T-1:0] == c3a[T-1:0]; v4a <= v3a; v4b <= v3b;
        n4a <= ja[23:0]; l4a <= {ja[24], ja[24] ? l3[1] : l3[0]}; n4b <= n3[2]; l4b <= l3[2];
        n5 <= jb[23:0]; l5 <= jb[24] ? {2'b10, l4b} : {1'b0, l4a}; v5p <= v4a; v5 <= v5p; v4bk <= v4b; lt3k <= lt3; eq3k <= eq3; lt4k <= lt4; eq4k <= eq4;
    end

    // ---- 5: running cost; 6: running lane and key since the winner
    reg [5:0] vp; reg [3:0] q4, q5, q6; reg lt5k, eq5k;                      // op index at stages 4, 5
    reg [14:T] hr; reg [T-1:0] xr, yr; reg hl5, he5, ll5, le5;
    wire lt5 = hl5 | (he5 & ll5), eq5 = he5 & le5; wire [T-1:0] cl = lt5 ? yr : xr;
    reg [2:0] rs; reg [4:0] rl; reg [1:0] rd; reg [6:0] rk;
    wire lc = (q4 == 4'd0) | (v4a & (c4[14:T] < hr));
    wire [6:0] xk = n5[21] ? mx(rk, n5[20:14]) : rk;
    wire tk = lt5k | (eq5k & xk[0]);
    always @(posedge clk) begin
        vp <= {vp[4:0], v}; imp <= vp[5] & tk; q4 <= (vp[2] & vp[3]) ? q4 + 4'd1 : 4'd0; q5 <= q4; q6 <= q5; lt5k <= lt5; eq5k <= eq5; done <= vp[4] & (&q5);
        if (lc) hr <= c4[14:T]; hl5 <= lc; he5 <= v4a & (c4[14:T] == hr); xr <= cl; yr <= c4[T-1:0]; ll5 <= c4[T-1:0] < cl; le5 <= c4[T-1:0] == cl;
        if (tk) begin rs <= q6[3:1]; rl <= {1'b0, l5} + (q6[0] ? 5'd12 : 5'd0); rd <= n5[23:22]; end
        rk <= tk ? n5[13:7] : v5 ? mx(rk, n5[6:0]) : rk;
    end
    assign ks = rs; assign kl = rl; assign kd = rd;
endmodule
// Five rows per pointer read.  Alternate F and G throughout the trace;
// the half issuing now is also the half in stages 1, 3 and 5.  Every
// burst is aligned at a multiple of five *steps from the join*.  Thus
// the bank permutation is constant until we leave the current group.
// FS, FE: slabs behind which / before which a forward window may start / end (stored walls); FM, GM: margins in columns, forward and backward
// Merge predictor. A wall path that has met the seam before the join row violates its wall as soon as the seam moves there, so a window ends where a gap
// that is still open since the first row lies between wall and seam. Output: slabs up to the nearest such gap on both sides of the join column.
module pred(input clk, input [23:0] ug, uf, input ugt, uft, input u, input [2:0] us, input [7:0] pos, input en, output reg [7:0] pf, pg);
    // per slab, from the join ops: x = open gap before the lane of an end wall, y = open gap behind the lane of a start wall
    reg [7:0] xg, yg, xf, yf;
    integer k; reg [23:0] lo;
    always @* for (k = 0; k < 24; k = k + 1) lo[k] = k < pos[4:0];
    always @(posedge clk) if (u) begin xg[us] <= |ug; yg[us] <= |ug[23:1] | ugt; xf[us] <= |uf; yf[us] <= |uf[23:1] | uft; end
    // l, l0: open gap in the slab of the join column between it and a start wall, before the wall; r, rt: the same on the right
    // suffix / prefix ORs: slab a loses if a gap is open between it and the join slab c. nl, nr: of the slabs strictly between; the slab next to a counts with one flag only
    function [7:0] span; input [7:0] x, y; input l, l0, r, rt; input [2:0] c; integer a; reg [7:0] lt, gt; reg sl, sr; begin
        for (a = 0; a < 8; a = a + 1) begin lt[a] = a < c; gt[a] = a > c; end span = 8'hff;
        sl = l; for (a = 7; a >= 0; a = a - 1) begin            // sl: l, or an open gap in a slab b with a + 1 < b < c
            if (a < 7) begin span[a] = span[a] & ~(lt[a] & (sl | (lt[a+1] & (l0 | y[a+1])))); sl = sl | (lt[a+1] & (x[a+1] | y[a+1])); end end
        sr = r; for (a = 0; a < 8; a = a + 1) begin
            if (a > 0) begin span[a] = span[a] & ~(gt[a] & (sr | (gt[a-1] & (rt | x[a-1])))); sr = sr | (gt[a-1] & (x[a-1] | y[a-1])); end end end endfunction
    // the slab of the join column stands still in the pipeline for many cycles before en: one register in this path (en is one cycle later)
    reg [3:0] eg, ef; always @(posedge clk) begin
        eg <= {|(ug[23:1] & lo[23:1]), ug[0] & lo[0], |(ug & ~lo), ugt}; ef <= {|(uf[23:1] & lo[23:1]), uf[0] & lo[0], |(uf & ~lo), uft}; end
    always @(posedge clk) begin
        pg <= {8{en}} & span(xg, yg, eg[3], eg[2], eg[1], eg[0], pos[7:5]);
        pf <= {8{en}} & span(xf, yf, ef[3], ef[2], ef[1], ef[0], pos[7:5]); end
endmodule
module bt #(parameter [7:0] FS = 8'h7e, FE = 8'h7e, parameter integer FM = 5, GM = 8)
         (input [7:0] pf, pg, output reg [7:0] pos, output pok,      // pf, pg: slabs that the predictor adds (0 until it is ready); pos: join column (seam 1: row 63), pok: valid
          input clk, input rst, input start, input [2:0] ks, input [4:0] kl,
          input [1:0] kd, input [39:0] w,
          output [4:0] pcen_n, output [49:0] pa_n, input [39:0] pq,
          output reg done, output reg [2:0] t, output [7:0] zf, zg,       // windows as slab masks: legal at both ends, two slabs or more per piece
          input fstep,
          input cf,      // seam 1, forward pointers in all rows: start = row 127, chain 1 walks down to row 63, then chain 0 starts there
           output [7:0] fpos,
          input gstep, output [7:0] gpos, input gfwd);

    function [4:0] wd;
        input [39:0] widths;
        input [2:0] slab_idx;
        integer i;
        begin
            wd = 0;
            for (i=0;i<8;i=i+1)
                wd = wd | ({5{slab_idx==i[2:0]}} & widths[i*5+:5]);
        end
    endfunction

    genvar b, j;
    // one step from p with the direction decoded; hi: width of the slab, prev_hi: last lane of the slab before; z: lane 0
    function plus1;                                              // l + 1 == hi (mod 32) without a carry chain: l + ~hi == -2
        input [4:0] l, hi; reg [4:0] x, g;
        begin x = l ^ ~hi; g = l & ~hi; plus1 = ~x[0] & (~x[1] == (l[0] | ~hi[0])) & (~x[2] == g[1]) & (~x[3] == g[2]) & (~x[4] == g[3]); end
    endfunction
    function [7:0] mstep;
        input [7:0] p; input [1:0] d; input z; input [4:0] hi, prev_hi;
        reg dn, up, e;
        begin
            e = plus1(p[4:0], hi);
            dn = d[0]; up = ~d[0] & d[1];
            mstep[7:5] = ({3{dn & z}} & (p[7:5] - 3'd1)) | ({3{up & e}} & (p[7:5] + 3'd1)) | ({3{~(dn & z) & ~(up & e)}} & p[7:5]);
            mstep[4:0] = ({5{dn & z}} & prev_hi) | ({5{dn & ~z}} & (p[4:0] - 5'd1)) | ({5{up & ~e}} & (p[4:0] + 5'd1)) | ({5{~dn & ~up}} & p[4:0]);
        end
    endfunction

    function [7:0] move;
        input [7:0] p;
        input [1:0] d;
        input [4:0] hi, prev_hi;
        reg [2:0] s;
        reg [4:0] l;
        begin
            s = p[7:5]; l = p[4:0];
            if (d[0]) move = l==0 ? {s-3'd1,prev_hi} : {s,l-5'd1};
            else if (d[1]) move = l==hi ? {s+3'd1,5'd0} : {s,l+5'd1};
            else move = p;
        end
    endfunction
    // Select the two slab bounds before moving. Rotate the bus rather
    // than inserting a subtract in front of the mux.
    wire [39:0] prev_w = {w[34:0],w[39:35]};
    reg [1:0] kd0;

    // One-hot group and lane within group.
    function [4:0] grp;
        input [4:0] l;
        begin
            grp = {l>=20, l>=15 && l<20, l>=10 && l<15, l>=5 && l<10, l<5};
        end
    endfunction
    function [4:0] slot;
        input [4:0] l;
        integer i;
        begin
            slot = 0;
            for (i=0; i<24; i=i+1) slot[i%5] = slot[i%5] | (l==i[4:0]);
        end
    endfunction
    function [4:0] base;
        input [4:0] g;
        begin
            base = ({5{g[1]}} & 5'd5) | ({5{g[2]}} & 5'd10) |
                   ({5{g[3]}} & 5'd15) | ({5{g[4]}} & 5'd20);
        end
    endfunction
    function [2:0] lane;
        input [4:0] x;
        begin lane = {x[4], x[3]|x[2], x[3]|x[1]}; end
    endfunction

    reg [7:0] join_g;
    reg [2:0] c;
    reg prefer_left;
    reg [7:0] fp,gp;
    reg phase;
    wire [7:0] p = phase ? gp : fp;
    reg prep, init, run, turn;
    reg sf, sg;                                    // no trace runs and phase is 0 / 1: decoded copies for the move path
    wire both;
    always @(posedge clk) begin sf <= ~rst & ~start & phase & ~(run & ~both); sg <= ~rst & ~start & ~phase & ~(run & ~both); end
    reg [2:0] slab [0:1];
    reg [4:0] group_id [0:1], seed [0:1], skip [0:1];
    // front/coming rotate with the request half; n5/n4 likewise
    // rotate with the oldest uncommitted burst of each half.
    reg [3:0] front, coming;
    reg [3:0] n4,n5;
    reg [1:0] final_burst;
    reg v0,v1,v2,v3,v4,v5;
    reg bseen;                                     // 0 from reset until the first burst returns: it is in v4 when bseen rises, so the registers behind stage 4 load real data with v5
    always @(posedge clk) if (rst) bseen <= 1'b0; else if (v3) bseen <= 1'b1;
    reg [4:0] end5, took5, visited5;
    reg left5;
    reg [9:0] dir5;
    wire [2:0] s = slab[turn];
    reg [2:0] s1;
    always @(posedge clk) s1 <= slab[~turn];
    wire [2:0] mvs = (ks & {3{start}}) | ({3{~start}} & ((s1 & {3{run}}) | (gp[7:5] & {3{sg}}) | (fp[7:5] & {3{sf}})));
    wire [4:0] g = group_id[turn];

    // Precompute the bounds and the possible new group on either
    // side before the retire/redirect cycle. MINW=6 guarantees
    // that every slab has at least one full group of five.
    // During replay the same width muxes serve the position mover.
    function [4:0] last_group;
        input [4:0] wid;
        begin last_group = {wid>20,wid>15&&wid<=20,wid>10&&wid<=15,wid<=10,1'b0}; end
    endfunction
    reg [4:0] hi2, prev2;
    reg [4:0] g2, g3, gl5, gr5;
    reg [2:0] s3;
    // A redirect squashes younger bursts. When v5 is valid
    // its group/slab are still the same as at stage 3.
    wire [2:0] s5 = s3;
    wire [4:0] g5 = g3;
    reg [4:0] seed_l5;
    reg cross_r5;
    always @(posedge clk) begin
        hi2 <= wd(w,mvs);          // start: for the step from row 64 to row 63 in the next cycle
        prev2 <= wd(prev_w,mvs);
        g2 <= group_id[turn];
        g3 <= {5{bseen}} & g2;
        s3 <= {3{bseen}} & slab[~turn];
        gl5 <= {5{bseen}} & (g2[0] ? last_group(prev2) : g2>>1);
        gr5 <= {5{bseen}} & (|(g2 & last_group(hi2)) ? 5'd1 : g2<<1);
        cross_r5 <= bseen & |(g2 & last_group(hi2));
        seed_l5 <= {5{bseen}} & (g2[0] ? slot(prev2-5'd1) : 5'b10000);
    end

    // On an exit, discard younger requests and retry the same burst
    // in its new group, skipping the already committed prefix.
    // If the fifth step caused the exit, retry at the next burst.
    reg exited5;
    wire miss = v5 & exited5;
    wire finish = v5 & (n5 == 12) & ~exited5;
    wire [3:0] req = miss ? n5+{3'b0,took5[4]} : front;
    wire [2:0] rty_s = left5 ? (g5[0] ? s5-3'd1 : s5) : (cross_r5 ? s5+3'd1 : s5);   // slab and group of a retry
    wire [4:0] rty_g = left5 ? gl5 : gr5;

    reg hold0, pre2;                               // cf: chain 0 waits for the end of chain 1
    assign pok = ~hold0;
    always @(posedge clk) if (start) pos <= {ks, kl}; else if (pre2) pos <= gp;
    wire issue = run & (miss | ((front < 13) & (turn | ~hold0)));
    assign pcen_n = {5{~issue}};

    // Bank k (for group zero) has distance 5*n+j, reflected for F.
    // Within a burst the top 4 bits are shared up to one carry:
    // rows = {upper, upper+1, five {carry, low[1:0]} fields}.
    // Prepare both the ahead and retry addresses before the redirect.
    function [22:0] rows;
        input [3:0] n;
        input half, down;                          // down: row 127 - distance
        reg [5:0] d;
        reg [2:0] low;
        integer k,offset;
        begin
            d = {n,2'b00}+{2'b00,n};
            rows[22:19] = d[5:2] ^ {4{~half}};
            rows[18:15] = (d[5:2]+4'd1) ^ {4{~half}};
            for(k=0;k<5;k=k+1) begin
                offset = half ? (k+6)%5 : down ? (7-k)%5 : (8-k)%5;
                low = {1'b0,n[1:0]} + offset[2:0];
                rows[3*k+:3] = low ^ {1'b0,{2{~half}}};
            end
        end
    endfunction
    wire [7:0] a3;
    wire up1 = ~turn & ~cf, dn1 = ~turn & cf;      // the half that issues next
    reg [22:0] ahead5,retry5;
    always @(posedge clk) begin
        ahead5 <= start ? rows(0,~cf,cf) : rows(coming,up1,dn1);
        retry5 <= {23{bseen}} & (|a3[4:0] ? rows(n4+4'd1,up1,dn1) : rows(n4,up1,dn1));
    end
    generate for (b=0;b<5;b=b+1) begin: addr           // both addresses side by side, the late miss selects at the end
        reg [2:0] la, lr;
        integer k;
        always @* begin
            la = 0; lr = 0;
            for (k=0;k<5;k=k+1) begin
                la = la | ({3{g[k]}} & ahead5[3*((b+5-k)%5)+:3]);
                lr = lr | ({3{rty_g[k]}} & retry5[3*((b+5-k)%5)+:3]);
            end
        end
        assign pa_n[10*b+:10] = {turn, miss ? {lr[2] ? retry5[18:15] : retry5[22:19],lr[1:0],rty_s} : {la[2] ? ahead5[18:15] : ahead5[22:19],la[1:0],s}};
    end endgenerate

    // Launch G immediately. During that request compute row 63 and
    // select its group, accounting for any boundary crossed by kd.
    // The step is made on the one-hot group and slot of row 64 (hi2, prev2: widths of its slab and of the slab before).
    wire [4:0] jl = join_g[4:0];
    wire xl = group_id[1][0] & seed[1][0], xr = plus1(jl, hi2);     // first, last lane of the slab
    wire [2:0] fs = kd0[0] ? join_g[7:5] - {2'b0,xl} : kd0[1] ? join_g[7:5] + {2'b0,xr} : join_g[7:5];
    wire [4:0] fg = kd0[0] ? (xl ? last_group(prev2) : seed[1][0] ? group_id[1] >> 1 : group_id[1]) :
                    kd0[1] ? (xr ? 5'd1 : seed[1][4] ? group_id[1] << 1 : group_id[1]) : group_id[1];
    wire [4:0] fd = kd0[0] ? (xl ? slot(prev2-5'd1) : {seed[1][0],seed[1][4:1]}) :
                    kd0[1] ? (xr ? 5'd1 : {seed[1][3:0],seed[1][4]}) : seed[1];
    wire       fp12 = kd0[0] ? (xl ? prev2 < 5'd13 : jl < 5'd13) : kd0[1] ? (xr | jl < 5'd11) : jl < 5'd12;
    reg [39:0] q;
    always @(posedge clk) begin
        q <= pq;
        if (start | rst) begin front <= 0; coming <= 0; end
        else if (run) begin
            front <= coming;
            coming <= miss ? (took5[4] ? n5+4'd2 : n5+4'd1) : issue ? front+4'd1 : front;
        end
        // Count committed bursts rather than carrying speculative tags.
        final_burst <= {final_burst[0],req==12};
        if (start | rst) begin n4 <= 0; n5 <= 0; end
        else begin
            n5 <= n4;
            n4 <= (v5 && took5[4]) ? n5+4'd1 : n5;
        end
        if (start) begin
            kd0 <= kd;
            join_g <= {ks,kl};
        end
        if (rst) begin slab[0] <= 0; slab[1] <= 0; group_id[0] <= 0; group_id[1] <= 0; skip[0] <= 0; skip[1] <= 0; seed[0] <= 0; seed[1] <= 0; end
        else if (start) begin
            slab[1] <= ks;
            group_id[1] <= grp(kl);
            seed[1] <= slot(kl);
            skip[0] <= 0; skip[1] <= 0;
        end else if (prep) begin
            c <= fs;
            prefer_left <= fp12;
            slab[0] <= fs;
            group_id[0] <= fg;
            seed[0] <= fd;
        end else if (pre2) begin                   // gp still holds the end of chain 1
            c <= gp[7:5];
            prefer_left <= gp[4:0]<12;
            slab[0] <= gp[7:5];
            group_id[0] <= grp(gp[4:0]);
            seed[0] <= slot(gp[4:0]);
        end else begin
            if (miss) begin
                slab[turn] <= rty_s;
                group_id[turn] <= rty_g;
                seed[turn] <= left5 ? seed_l5 : 5'd1;
                skip[turn] <= took5[4] ? 5'd0 : took5;
            end else if (v5) skip[turn] <= 0;
        end
    end

    // The top registers addresses at edge 0. SRAM samples at edge 1,
    // raw Q captured above at edge 2. Restore chronological order at 3.
    // Force a straight step for each of the two padding
    // slots in burst 12 and any prefix previously consumed on a miss.
    reg [39:0] bytes3;
    wire [4:0] force_u = (v3 ? 5'd0 : skip[turn]) | {final_burst[1],final_burst[1] & ~(cf & turn),3'd0};
    generate for (j=0; j<5; j=j+1) begin: rotate
        reg [4:0] sel;
        for (b=0;b<5;b=b+1) begin: bank
            always @(posedge clk)
                sel[b] <= !force_u[j] && (turn ? (cf ? group_id[1][(b+3+j)%5] : group_id[1][(b+6-j)%5]) :
                                                     group_id[0][(b+2+j)%5]);
        end
        integer k;
        reg [7:0] data;
        always @* begin
            data = 0;
            for (k=0; k<5; k=k+1)
                data = data | ({8{sel[k]}} & q[8*k+:8]);
        end
        always @(posedge clk) bytes3[8*j+:8] <= data;
    end endgenerate

    // {right,left} per lane. Pair codes 6/7 mean (R,U)/(R,R).
    function [3:0] pair_dirs;
        input [2:0] p;
        begin
            case (p)
                0: pair_dirs = 4'b0000;
                1: pair_dirs = 4'b0100;
                2: pair_dirs = 4'b1000;
                3: pair_dirs = 4'b0001;
                4: pair_dirs = 4'b0101;
                5: pair_dirs = 4'b1001;
                6: pair_dirs = 4'b0010;
                default: pair_dirs = 4'b1010;
            endcase
        end
    endfunction
    // Decode all possible lane routes in parallel. An exit produces
    // an all-zero token; masked (skipped) steps route straight ahead.
    function [14:0] routes;
        input [7:0] data;
        reg [9:0] d;
        integer i;
        begin
            d = {data[7:6],pair_dirs(data[5:3]),pair_dirs(data[2:0])};
            for (i=0;i<5;i=i+1) begin
                routes[i] = ~|d[2*i+:2];
                routes[i+5] = d[2*i];
                routes[i+10] = d[2*i+1];
            end
        end
    endfunction
    function [7:0] walk;
        input [4:0] x;
        input [14:0] d;
        input [4:0] valid;
        reg [4:0] l,r;
        begin
            l = d[9:5] & x;
            r = d[14:10] & x;
            walk = {l[0],|r,|l,(x & d[4:0]) | (l>>1) | ((r<<1)&valid)};
        end
    endfunction
    reg [4:0] valid3,seed3;
    reg first3;
    always @(posedge clk) begin
        seed3 <= seed[~turn];
        first3 <= ~v4;
    end
    generate for (j=0;j<5;j=j+1) begin: live
        reg ok;
        integer i;
        always @* begin
            ok = 0;
            for(i=0;i<5;i=i+1) ok = ok | (g2[i] && {27'd0,hi2}>i*5+j);
        end
        always @(posedge clk) valid3[j] <= ok;
    end endgenerate
    // The two walk stages execute 2 + 3 steps. The next burst
    // of this half consumes the result directly, with no queue.
    wire [4:0] x0 = first3 ? seed3 : end5;
    wire [7:0] a0 = walk(x0,routes(bytes3[7:0]),valid3);
    wire [7:0] a1 = walk(a0[4:0],routes(bytes3[15:8]),valid3);
    reg [4:0] x2,visited4,valid4;
    reg [1:0] took4;
    reg [3:0] dir4;
    reg left4;
    reg [14:0] r2; reg [7:0] byte3;
    reg [7:0] byte4;
    wire [7:0] a2 = walk(x2,r2,valid4);
    assign a3 = walk(a2[4:0],routes(byte3),valid4);
    wire [7:0] a4 = walk(a3[4:0],routes(byte4),valid4);
    always @(posedge clk) begin
        x2 <= a1[4:0]; visited4 <= x0 | a0[4:0]; valid4 <= valid3;
        took4 <= {|a0[4:0], |x0};
        dir4 <= {a1[6:5],a0[6:5]};
        left4 <= a1[7] | a0[7];
        r2 <= routes(bytes3[23:16]);
        byte3 <= bytes3[31:24];
        byte4 <= bytes3[39:32];

        end5 <= a4[4:0];
        exited5 <= bseen & ~|a4[4:0];
        visited5 <= visited4 | x2 | a2[4:0] | a3[4:0];
        left5 <= bseen & (left4 | a2[7] | a3[7] | a4[7]);
        took5 <= {5{bseen}} & {|a3[4:0], |a2[4:0], |x2, took4};
        dir5 <= {a4[6:5],a3[6:5],a2[6:5],dir4};
    end

    reg [1:0] complete;
    assign both = finish & complete[~turn];
    reg plan1, late, nc;                           // nc: no slab in both windows can lose the pixel; then the windows are joined to t, one cycle later
    wire [7:0] common;
    always @(posedge clk) begin
        if (rst | start) begin
            prep <= start & ~rst; init <= 0; run <= start & ~rst;
            turn <= 1; complete <= 0;
            v0 <= 0; v1 <= 0; v2 <= 0; v3 <= 0; v4 <= 0; v5 <= 0;
            hold0 <= cf; pre2 <= 0;
            plan1 <= 0; done <= 0; late <= 0;
        end else begin
            prep <= 0; init <= prep;
            pre2 <= finish & turn & hold0; if (pre2) hold0 <= 0;
            if (run) begin
                turn <= ~turn;
                if (finish) complete[turn] <= 1;
                if (both) run <= 0;
            end
            v0 <= issue; v1 <= v0; v2 <= v1 & ~miss;
            v3 <= v2; v4 <= v3 & ~miss; v5 <= v4;
            plan1 <= both; done <= (both & |common) | late; late <= both & ~|common;
        end
    end

    // One two-bit direction per edge of the seam. A retry preserves the committed prefix;
    // step masking and token extinction make prefix and suffix
    // bitwise disjoint, so they can simply be ORed.
    reg [9:0] partial [0:1];
    wire [9:0] merged = partial[turn] | dir5;
    always @(posedge clk) begin
        if (start) begin partial[0]<=0; partial[1]<=0; end
        else if (v5) partial[turn] <= took5[4] ? 10'd0 : merged;
    end
    // Two rings of thirteen words of five steps, word 0 written last. A trace pushes thirteen bursts, so nothing
    // of an older trace is left. The working word of a half holds the directions of its next steps, the next one lowest;
    // it starts with the last burst, whose first two slots are padding. Newest first: the next word is word 1, and twelve
    // turns bring the one after it there; five steps take at least 30 cycles. A G replay that starts at the join takes the
    // oldest word first: word 12, one turn per word.
    reg [129:0] path0, path1;
    reg forward;
    wire push = v5 & took5[4];
    wire [9:0] rev = {merged[1:0],merged[3:2],merged[5:4],merged[7:6],merged[9:8]};
    reg [9:0] word_f, word_g; reg [2:0] left_f, left_g; reg [3:0] rot_f, rot_g;      // working word, steps left in it, turns to go
    reg gfin;                                      // G trace ended: a top-to-bottom replay starts at the join (gfwd is valid long before)
    function [9:0] pairs; input [9:0] x; pairs = {x[1:0],x[3:2],x[5:4],x[7:6],x[9:8]}; endfunction
    wire last_f = left_f == 3'd1, last_g = left_g == 3'd1;
    wire oldest = gfin & (gfwd | cf);
    always @(posedge clk) begin
        if ((push & ~turn) | rot_f != 0) path0 <= {path0[119:0], (push & ~turn) ? rev : path0[129:120]};
        if ((push &  turn) | rot_g != 0) path1 <= {path1[119:0], (push &  turn) ? rev : path1[129:120]};
        if (rst) word_f <= 10'd0;
        else if (push & ~turn) begin word_f <= {4'd0,rev[9:4]}; left_f <= 3'd3; end
        else if (fstep) begin word_f <= last_f ? path0[19:10] : word_f >> 2; left_f <= last_f ? 3'd5 : left_f - 3'd1; end
        if (rst) word_g <= 10'd0;
        else if (oldest | (gstep & last_g)) begin word_g <= (oldest | forward) ? pairs(path1[129:120]) : path1[19:10]; left_g <= 3'd5; end
        else if (push & turn) begin word_g <= {4'd0,rev[9:4]}; left_g <= 3'd3; end
        else if (gstep) begin word_g <= word_g >> 2; left_g <= left_g - 3'd1; end
        if (rst | start) begin rot_f <= 0; rot_g <= 0; end
        else begin
            rot_f <= (fstep & last_f) ? 4'd12 : (rot_f != 0) ? rot_f - 4'd1 : 4'd0;
            rot_g <= oldest ? 4'd1 : (gstep & last_g) ? (forward ? 4'd1 : 4'd12) : (rot_g != 0) ? rot_g - 4'd1 : 4'd0;
        end
    end

    // The two replay streams share the move datapath, alternating
    // between them unconditionally. The next position is ready within four
    // clocks even if an incoming step just missed its turn.
    // After done, positions change on a step;
    // the next positions are prepared continuously between steps.
    assign fpos = fp;
    assign gpos = gp;
    reg [7:0] pos1,next2,held;
    // direction of the half whose position is in pos1; while a trace runs it is 0 and nobody uses next2 (hi2 and prev2 serve the trace then)
    reg z1;
    wire [1:0] mvd = ({2{sg}} & {word_f[0],word_f[1]}) | ({2{sf & forward}} & word_g[1:0]) | ({2{sf & ~forward}} & {word_g[0],word_g[1]});
    // With two clocks of latency the live value belongs to phase,
    // while held retains the other half's next position.
    wire [7:0] advance = next2;
    wire [7:0] nf = phase ? held : advance;
    wire [7:0] ng = phase ? advance : held;
    wire [7:0] final_pos = {s5,base(g5)+{2'b0,lane(end5)}};
    always @(posedge clk) begin
        if (start | rst) phase <= 0;
        else phase <= ~phase;
        pos1 <= p; z1 <= p[4:0] == 5'd0;
        next2 <= mstep(pos1,mvd,z1,hi2,prev2-5'd1);
        held <= advance;

        gfin <= finish & turn & ~start;
        if (rst) begin fp <= 0; gp <= 0; forward <= 1'b0; end
        else begin
        if (finish && !turn) begin fp <= final_pos; end
        else if (fstep) begin fp <= nf; end
        if (finish && turn) begin
            gp <= final_pos; forward <= 0;
        end else if (gfin) begin
            if (gfwd | cf) begin gp <= join_g; forward <= 1; end
        end else if (gstep) begin
            gp <= ng;
        end
        end
    end

    // Accumulate the zones touched and their margins. The walk is
    // contiguous, so any interior margin is already in the span.
    // Margin: GM columns for G, FM for F (F is in the stage before v5 while turn is 1).
    reg [4:0] near_lo,near_hi; reg at_end4; wire [4:0] at_end = {at_end4, ~valid3[4:1]};   // column j is at the end (or outside): no valid column j + 1
    generate for (j=0; j<5; j=j+1) begin: margin
        integer i;
        reg ml,mr;
        always @* begin
            ml=0; mr=0;
            for(i=0;i<5;i=i+1) begin
                ml=ml | (g2[i] && ((5*i+j<FM+2 && turn) || (5*i+j<GM+2 && ~turn)));
                mr=mr | (g2[i] && ((5*i+j+FM+3>hi2 && turn) || (5*i+j+GM+3>hi2 && ~turn)));
            end
        end
        always @(posedge clk) begin
            near_lo[j] <= ml;
            near_hi[j] <= mr;
        end
    end endgenerate
    integer ie; reg me4;
    always @* begin me4 = 0; for (ie = 0; ie < 5; ie = ie + 1) me4 = me4 | (g2[ie] && 5*ie+5>=hi2); end
    always @(posedge clk) at_end4 <= me4;
    // Windows. Forward: any run of two slabs or more is legal, so the slabs are collected as they are and pair() closes them at the end. Backward: whole zones.
    function [7:0] zone; input [7:0] m; zone = {{2{|m[7:6]}}, {2{|m[5:4]}}, {2{|m[3:2]}}, {2{|m[1:0]}}}; endfunction
    // one forward slab between two walls: the slab behind it is added (the last slab: the one before)
    function [7:0] pair; input [7:0] m; pair = m | ((m & ~(m << 1) & ~(m >> 1) & 8'h7f) << 1) | ((m & 8'h80) >> 1); endfunction
    wire full = (s5==0 && g5[0] && visited5[0]) ||
                (s5==7 && |(at_end & visited5));
    wire [7:0] sn1 = 8'b1 << slab[~turn];          // slab of the next cycle
    reg [7:0] own, lft, rgt, reach, reach1;        // of slab s5: its window part, the ones of its neighbours; slabs j that are within the queue depth of it; that need one write
    integer iw;
    always @(posedge clk) begin                    // the next cycle belongs to the other half
        own <= turn ? sn1 : zone(sn1); lft <= turn ? sn1 >> 1 : zone(sn1 >> 1); rgt <= turn ? sn1 << 1 : zone(sn1 << 1);
        for (iw=0;iw<8;iw=iw+1) begin reach[iw] <= |(sn1 & ((iw==0) ? 8'h07 : (8'h0f << (iw-1)))); reach1[iw] <= |(sn1 & (8'h03 << iw)); end
    end
    wire [7:0] extend_z = own | ({8{full}} & (turn ? 8'hc3 : 8'h81)) | ({8{|(near_lo & visited5)}} & lft) | ({8{|(near_hi & visited5)}} & rgt);
    reg [7:0] within_qd, within_1;
    reg [7:0] zm [0:1];                             // legal windows of the two halves
    always @(posedge clk) begin
        if (init) begin
            within_qd <= 8'hff; within_1 <= 8'hff; zm[0] <= 0; zm[1] <= 0;
        end else if (v5) begin
            within_qd <= within_qd & reach; within_1 <= within_1 & reach1;
        end
        // the predictor's slabs come once in a trace, always before its end
        if (~init) begin zm[0] <= zm[0] | pf | ({8{v5 & ~turn}} & extend_z); zm[1] <= zm[1] | zone(pg) | ({8{v5 & turn}} & extend_z); end
    end

    // TPOL=1. A slab j is within queue depth of the whole seam iff
    // every visited slab lies in [j-1,j+2]. Try both windows, then
    // distance alone, then all eligible slabs (rows that write three or more slabs).
    reg [7:0] eligible;
    wire [7:0] close, single;
    // Include the retiring burst so only the priority choice and
    // final bridge are left after the endpoint has been captured.
    wire [7:0] zcommon = (zm[0] | (turn ? 8'd0 : own)) &       // its slab only, not its margins: a smaller choice for t, never a wrong one
                         (zm[1] | (turn ? own : 8'd0));
    generate for (j=0; j<8; j=j+1) begin: allowed
        always @(posedge clk) eligible[j] <= w[5*j+:5] > 6;
        assign close[j] = eligible[j] & within_qd[j] & reach[j];
        assign common[j] = close[j] & zcommon[j];
        assign single[j] = common[j] & within_1[j] & reach1[j];
    end endgenerate
    reg [7:0] candidates;
    always @(posedge clk)
        if (both) begin
            nc <= ~|common;
            candidates <= |single ? single : |common ? common : |close ? close : eligible;
        end

    // Priority around row 63's slab c: c,c-1,c+1,c-2,c+2,... .
    // The lower slab wins ties, so b<j beats j exactly when c
    // is at or below their midpoint. Swap c and c-1 below HL.
    wire [7:0] win;
    generate for (j=0;j<8;j=j+1) begin: pref
        wire [7:0] better;
        for (b=0;b<8;b=b+1) begin: other
            localparam [2:0] mid = (b+j)/2;
            if (b==j) begin: self
                assign better[b] = 0;
            end else if (b<j) begin: lower
                assign better[b] = c<=mid || (j==b+1 && c==j && prefer_left);
            end else begin: higher
                assign better[b] = c>mid && !(b==j+1 && c==b && prefer_left);
            end
        end
        assign win[j] = candidates[j] & ~|(candidates & better);
    end endgenerate
    // t in both windows: nothing to join. Else all slabs from the join slab to t are added.
    function [7:0] br; input [2:0] a, b; integer i; for (i=0;i<8;i=i+1) br[i] = (i >= a && i <= b) || (i <= a && i >= b); endfunction
    wire [2:0] chosen = {|win[7:4],|(win & 8'hcc),|(win & 8'haa)};
    always @(posedge clk)
        if (rst) t <= 3'd0; else if (plan1) t <= chosen;
    assign zf = pair(zm[0] | ({8{nc}} & br(c, t)));
    assign zg = zm[1] | ({8{nc}} & zone(br(join_g[7:5], t)));
endmodule
