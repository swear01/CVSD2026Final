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
    localparam S_IN = 3'd0, S_SCAN = 3'd1, S_DRN = 3'd2, S_JOIN = 3'd3, S_MEET = 3'd4, S_BT = 3'd5, S_OUT = 3'd7;
    wire clk = i_clk;
    wire rst = i_rst;                                    // synchronous reset, straight from the pin (TA ruling: no register in front)
`ifdef DBG
    reg dbg_on; initial dbg_on = 1'b0;
    always @(posedge clk) if (rst) dbg_on <= 1'b1;
`endif
    genvar g;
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
    wire [3:0]  zf, zg;
    reg  [3:0]  dc;                                      // cycles in S_DRN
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

`ifdef DBG
    always @(negedge clk) if (~rst & dbg_on & (il !== ((igrp == 3'd5) | (islab == 3'd7 & igrp == 3'd4)) | is7 !== (islab == 3'd7) | (inv & il & irf !== &irow))) begin if (dbg_on) begin $display("PORTCHK OVERFLOW INPUT FLAGS il %b is7 %b irf %b igrp %0d islab %0d irow %0d at %0t", il, is7, irf, igrp, islab, irow, $time); $finish; end end
`endif

    // ---------------------------------------------------------------- write-back / input / output queues, one per half, 2 entries
    reg  [1:0][23:0][7:0] fd, gd;
    reg  [1:0][23:0]      fm, gm;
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
    reg  [3:0]       zmf, zmg;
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
    // In these passes the wall reads leave less than one free port cycle per edge word: one free cycle after every burst (list proved with scratch_e1/portmc.cpp)
    function dnf; input [3:0] a, b;                      // a = zones 1 and 3 and b without two neighbour zones; a = zone 3 and b = zone 3 or 2 with zone 0
        dnf = (a == 4'b1010 & ~|(b[3:1] & b[2:0])) | (a == 4'b1000 & (b == 4'b0101 | b == 4'b1001)); endfunction
    reg              dns; always @(posedge clk) dns <= dnf(zmf, zmg) | dnf(zmg, zmf);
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
            rdf <= (wfn < 4'd3) & ~(dns & bv & (ecm | epend)) & ~(start & ~pick) & (tmf[2:1] == 0) & (~phf | fc == 0);
            rdg <= (wfn < 4'd3) & ~(dns & bv & (ecm | epend)) & ~(start &  pick) & (tmg[2:1] == 0) & (~phg | gc == 0);
        end
    // Pixel store: 5 slots of one zone. The forward half uses slot = zone; a zone that both halves have goes to slot 4 or a free slot for the backward half.
    // More than five zones: first all forward rows, then the backward rows. Fixed for a scan, stable long before its first op is in stage 3.
    reg  [1:0]       ran;                                // halves of this scan
    reg              seq;
    reg  [3:0]       pfv, pgv;                           // zones whose row 63 / row 64 is still in the store at the join
    reg  [3:0][4:0]  gmap;                               // slot of a zone of the backward half, one-hot
    wire [3:0]       zcf = zmf & {4{&ran}} & zmg, zfr = ~(zmf | zmg);
    wire [2:0]       zn1 = {1'b0, zmf[0] + zmf[1] + 2'd0} + {1'b0, zmf[2] + zmf[3] + 2'd0}, zn2 = {1'b0, zmg[0] + zmg[1] + 2'd0} + {1'b0, zmg[2] + zmg[3] + 2'd0};
    wire [3:0]       zfr1 = zfr & (~zfr + 4'd1);
    always @(posedge clk) begin
        seq <= &ran & ({1'b0, zn1} + {1'b0, zn2} > 4'd5) & ~fwd;
        pfv <= zmf & {4{ran[0] & ~seq & ~fwd}}; pgv <= zmg & {4{ran[1] & ~fwd}};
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
    reg  [2:0] s0f, s0g;                                 // first slab of each window
    reg  [3:0] bz;                                       // window of the running burst
    wire [2:0] isl = out ? osl : bv ? bs : pick ? s0g : s0f;
    wire [6:0] irw = out ? orow : bv ? brow : pick ? {1'b1, ~ng} : {nf6, nf};
    wire ifst = out ? (osl == 3'd0) : ~bv;
    wire [3:0] bup = bz & (4'he << bs[2:1]);             // window zones after the one of bs
    wire blst = bs[0] & ~|bup;
    wire [2:0] bnx = ~bs[0] ? {bs[2:1], 1'b1} : bup[1] ? 3'd2 : bup[2] ? 3'd4 : 3'd6;
    function [2:0] fsl; input [3:0] z; fsl = z[0] ? 3'd0 : z[1] ? 3'd2 : z[2] ? 3'd4 : 3'd6; endfunction
    // Join reads: 16 slots in a row, for every slab row 64 and then row 63, unless the row is in the pixel store. The first one is in stage 3 when the join starts.
    reg        jq, jrun; reg [3:0] jc; reg [2:0] jqs; reg jqo; reg jr_, jr0, jr1, jr2;
    wire       jgo = st == S_DRN & dc == 4'd0;
    wire [3:0] jcn = jgo ? 4'd0 : jc + 4'd1;
    always @(posedge clk) if (rst) begin jrun <= 1'b0; jq <= 1'b0; jr_ <= 1'b0; jr0 <= 1'b0; jr1 <= 1'b0; jr2 <= 1'b0; end
        else begin
            jrun <= (jgo | (jrun & ~&jc)) & ~rpl_;
            jq <= (jgo | (jrun & ~&jc)) & ~rpl_ & ~(jcn[0] ? pfv[jcn[3:2]] : pgv[jcn[3:2]]);
            jr_ <= jq; jr0 <= jr_; jr1 <= jr0; jr2 <= jr1;
        end
    always @(posedge clk) begin jc <= jcn; jqs <= jcn[3:1]; jqo <= jcn[0]; end
    // op register: the memory port sees an op one cycle after it was chosen
    reg        ov_, oh_, ofs; reg [2:0] os_; reg [6:0] orw_; reg [3:0] oz_;
    always @(posedge clk) if (rst) ov_ <= 0; else ov_ <= iss;
    always @(posedge clk) begin oh_ <= jq ? ~jqo : ih; os_ <= jq ? jqs : isl; orw_ <= jq ? {~jqo, {6{jqo}}} : irw; ofs <= ifst; oz_ <= out ? 4'hf : bv ? bz : pick ? zmg : zmf; end
    wire olst = os_[0] & ~|(oz_ & (4'he << os_[2:1]));
    wire olw = ~os_[0] & (os_ != 3'd0) & ~oz_[os_[2:1] - 2'd1];
    wire orw = os_[0] & (os_ != 3'd7) & ~oz_[os_[2:1] + 2'd1];

    function [2:0] nwr; input [2:0] s, tt; reg [3:0] d; begin d = (s <= tt) ? {1'b0, tt} - {1'b0, s} + 4'd1 : {1'b0, s} - {1'b0, tt}; nwr = (d[3:2] != 0 | &d[1:0]) ? 3'b101 : {1'b0, d[1:0]}; end endfunction   // {three or more, entries}
    assign nwf = nwr(fpos[7:5], t); wire [2:0] nwg = nwr(gpos[7:5], t);
    always @(posedge clk) begin
        {npf, kf} <= nwf & {3{~phf}}; {npg, kg} <= nwg & {3{~phg}};
        if (start) begin bs <= {isl[2:1], 1'b1}; bz <= pick ? zmg : zmf; bh <= pick | nf6; brow <= irw; bnp <= inp; bns <= ins; end else if (bv & bok) bs <= bnx;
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
    reg  [23:0]     icen;
    reg  [23:0]     iwen;
    reg  [23:0][7:0] idd;
    wire [23:0][7:0] iq;
    reg  [23:0][7:0] qr;
    function [7:0] g3; input [23:0] m; integer k; for (k = 0; k < 8; k = k + 1) g3[k] = |m[3*k +: 3]; endfunction          // groups of 3 banks
    function [7:0] g3m; input [23:0] m; integer k; for (k = 0; k < 8; k = k + 1) g3m[k] = |m[21-3*k +: 3]; endfunction      // same for a mask of the G half
    wire [7:0] ggr = g3m(gm[grp_]);                      // groups that the oldest G entry writes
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
    wire [7:0] usf = ug(w[{s0f[2:1], 1'b1}]), usg = mir(ug(w[{s0g[2:1], 1'b1}])), usn = ug(w[bnx]);
    always @(posedge clk) if (start) urd <= pick ? usg : usf; else if (bv & bok) urd <= bh ? mir(usn) : usn;
    wire [7:0] fgr = g3(fm[frp]);
    wire bsd = bv & ~bnp & ~out;                         // burst 1 may pause: not used
    wire fbs = bsd & ~|(fgr & urd), gbs = bsd & ~|(ggr & urd);
    wire fer = (wfree | fbs) & fhv & ~(ghv & clash & nx & (wfree | gbs)), ger = (wfree | gbs) & ghv & ~(fhv & clash & ~nx & (wfree | fbs));
    reg  [7:0] ufr; always @(posedge clk) ufr <= {8{fer}} & fgr;       // groups that F writes
    wire rdp = out ? frp : frr, gdp = grr;
    wire [7:0] ugn = ugr;                                // groups that belong to G
    assign fpop = out ? wd_ld : fer;
    assign gpop = ger;
    always @(posedge clk) begin frr <= frp; grr <= grp_; ugr <= {8{ger}} & ggr; end
    always @(posedge clk) if (rst) begin fpr <= 0; gpr <= 0; end else begin fpr <= fer; gpr <= ger; end
    generate for (g = 0; g < 24; g = g + 1) begin : IMG
        sram_1024x8_t13 u_img (.Q(iq[g]), .CLK(i_clk), .CEN(icen[g]), .WEN(iwen[g]), .A(ia[g/3]), .D(idd[g]));
        always @(posedge clk) begin
            iwen[g] <= ~((fpr & fm[frr][g]) | (gpr & gm[grr][23-g])) | out;
            if (out ? fpop : (fpr | gpr)) idd[g] <= (ugn[g/3] & ~out) ? gd[gdp][23-g] : fd[rdp][g];
        end
    end
    for (g = 0; g < 8; g = g + 1) begin : IADG always @(posedge clk) ia[g] <= ((ov_ | jr_) & ~ugr[g] & ~ufr[g]) ? {orw_, os_} : ugn[g] ? ga[gdp] : fa[rdp]; end
    for (g = 0; g < 24; g = g + 1) begin : IADR
        always @(posedge clk) if (rst) icen[g] <= 1'b1; else icen[g] <= ~(ov_ | jr_ | (fpr & fm[frr][g]) | (gpr & gm[grr][23-g]));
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
    reg  [23:0] lnp, wmp;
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
    reg  [23:0] jln; reg [2:0] jss; reg [4:0] jwl;       // current join slab and its last lane; js is stable for two cycles
    always @(posedge clk) begin jwl <= w[js]; if (~jv | jhi) begin jss <= js; jln <= dec(jwl - 5'd1) & 24'hffffe0; end end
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
    wire [7:0]  pfs = {{2{pfv[3]}}, {2{pfv[2]}}, {2{pfv[1]}}, {2{pfv[0]}}}, pgs = {{2{pgv[3]}}, {2{pgv[2]}}, {2{pgv[1]}}, {2{pgv[0]}}};
    wire [7:0]  jnx = {jsel[6:0], 1'b0};
    always @(posedge clk) begin
        // Four sources that never overlap, so no decoding of st: a scan op (v3), row 63 of a join slab (jsel is 0 outside the join), row 64 of the next slab
        // (psn holds just that while jhi is 1), row 64 of slab 0 (needed in the cycle before jv rises; in other cycles without an op nobody uses the read)
        psr <= pss & {10{v3 & nf3}} | {2'b00, jsel & pfs & {8{~jhi}}} | psn & {10{jhi}} | {10{~v3 & ~jv}} & {5{1'b0, pgv[0]}} & {1'b0, gmap[0][4], 1'b0, gmap[0][3], 1'b0, gmap[0][2], 1'b0, gmap[0][1], 1'b0, gmap[0][0]};
        psw <= pss;
        psn <= slot(jnx & pgs, gmap); jgs <= |(jsn & ~pgs); jfs <= jv & |(jsel & ~pfs); jrs <= |(jnx & ~pgs);
    end
`ifdef DBG
    reg [9:0] psr_o; reg psr_u; wire first3o = h3 ? &r3[5:0] & ~fwd : ~|r3[5:0];      // the former input of psr; compared whenever the read is used
    always @(posedge clk) begin psr_o <= (st == S_JOIN) ? ((jv & ~jhi) ? {2'b00, jsel & pfs} : slot(jsn & pgs, gmap)) : pss & {10{~first3o}};
        psr_u <= adv3 | jv | st == S_JOIN; if (~rst & psr_u & (psr !== psr_o)) begin if (dbg_on) begin if (dbg_on) begin $display("PORTCHK OVERFLOW PSR %b, former logic %b at %0t", psr, psr_o, $time); $finish; end end end end
`endif
    always @(posedge clk) sgr <= jsn | (sel3 & {8{adv3 & h3 & ~f64 & ~jv}});     // backward op at stage p, or join op at stage 3
    always @(posedge clk) if (adv3 | (jv & ~jhi)) Xp <= xn;
    always @(posedge clk) if (adv3 | jv) begin
        pol <= polx; ip <= jhi;
        hp <= h3 & ~jv; sp <= jv ? jss : s3; rp <= r3; lwp <= lw3 & ~jv; rwp <= rw3 & ~jv; f0p <= f03; dlp <= dl3; elp <= el3; shp <= sh3 & ~jv; rgp <= rg3 & ~jv; npp <= np3 & ~jv;
        lnp <= (jv ? jln : sh3 ? {1'b0, lo3[23:1]} : lo3) & 24'hffffe0;      // lanes 0 to 4: constant
        sfp <= jv ? jsel : sel3 & {8{~h3 | f64}};
        wmp <= out ? {19'd0, wc3} : cw3;     // output pass (it removes the last seam): pixels of the slab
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
    wire [23:0] qm = ipush ? 24'hffffff : wmp;
    wire [9:0]  qa = ipush ? {irow, islab} : {rp, sp};
    always @(posedge clk) begin
        if (rst) fa <= 0; else if (fld) fa[fwp] <= qa;
        if (fld) fm[fwp] <= qm;
        if (gld) begin gm[gwp] <= qm; ga[gwp] <= qa; end
    end
    // bank tests: a new entry against the entries of the other half; every entry (also the one that is just written) against the read that is chosen now
    wire [7:0] wf3 = g3(wmp), wg3 = g3m(wmp), f30 = g3(fm[0]), f31 = g3(fm[1]), g30 = g3m(gm[0]), g31 = g3m(gm[1]);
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

`ifdef DBG
    reg [23:0] skp; integer nskip = 0;                  // lanes of stage p that are not written although the row shifts them
    always @(posedge clk) begin if (adv3 | jv) skp <= jv ? 24'd0 : chg3 & ~cw3; if ((wrf | wrg) & ~out) nskip <= nskip + $countones(skp); end
    always @(posedge out) $display("SKIPPED %0d words, all equal to the SRAM", nskip);
    generate for (g = 0; g < 24; g = g + 1) begin : SKC
        always @(posedge clk) if (~rst & ~out & ((wrf === 1'b1 & skp[g] !== 1'b0 & IMG[g].u_img.mem[{rp, sp}] !== Xp[g]) | (wrg === 1'b1 & skp[23-g] !== 1'b0 & IMG[g].u_img.mem[{rp, sp}] !== Xp[23-g])))
            begin if (dbg_on) begin $display("STALE PIXEL row %0d slab %0d bank %0d at %0t", rp, sp, g, $time); $finish; end end
    end endgenerate
`endif
    // ---------------------------------------------------------------- wall / edge memory: 24-bit words, address {row, idx}
    reg  [9:0]  wa; reg wcen, wwen; reg [23:0] wdd; wire [23:0] wqi; reg [23:0] wq;
    wire        rv, ev; wire [2:0] ridx; wire [6:0] rrow, erow; wire [23:0] rec, erec;
    reg  [1:0]  ep; reg [1:0][5:0] era; reg [1:0][23:0] erd;     // waiting edge words, one per half
    reg  [7:0][33:0] wf; reg [2:0] wfw, wfr;
    reg        wrd;                                      // the op in stage 1 reads the wall memory, at index wri; decided at stage 0
    reg  [2:0] wri;
    always @(posedge clk) if (rst) wrd <= 1'b0; else wrd <= v0 & ((s0 == 3'd0) | (s0 == 3'd7 & ~f00) | lw0 | rw0) & ~out & ~np0;
    always @(posedge clk) wri <= (s0 == 3'd0 | s0 == 3'd7) ? 3'd0 : s0[0] ? 3'd4 + s0[2:1] : {1'b0, s0[2:1]};
    wire eh = ~ep[0];                                    // half of the edge word that goes next
    wire epop = |ep & ~wrd, wpop = ~wrd & ~|ep & wne;
    assign epend = |ep;
    wire iev = inv & ieor;
    always @(posedge clk) begin
        wq <= wqi;
        for (i = 0; i < 2; i = i + 1)                    // the input and an edge write of a pass never come together
            if (iev & irow[6] == i[0]) begin era[i] <= irow[5:0]; erd[i] <= {inr[15:0], (igrp == 0) ? inr[31:24] : ip0}; end
            else if (ev & erow[6] == i[0]) begin era[i] <= erow[5:0]; erd[i] <= erec; end
        if (rv) wf[wfw] <= {rrow, ridx, rec};
        wwen <= wrd;
        if (wrd | (|ep) | wne) wa <= wrd ? {r1, wri} : (|ep) ? {eh, era[eh], 3'd0} : wf[wfr][33:24];
        if (epop | wpop) wdd <= (|ep) ? erd[eh] : wf[wfr][23:0];
    end
    always @(posedge clk)
        if (rst) begin ep <= 0; wfw <= 0; wfr <= 0; wfn <= 0; wne <= 0; wcen <= 1; end
        else begin
            for (i = 0; i < 2; i = i + 1) ep[i] <= (iev & irow[6] == i[0]) | (ev & erow[6] == i[0]) | (ep[i] & ~(epop & eh == i[0])); wcen <= ~(wrd | epop | wpop);
            if (rv) wfw <= wfw + 3'd1; if (wpop) wfr <= wfr + 3'd1; if (rv & ~wpop) wfn <= wfn + 4'd1; else if (~rv & wpop) wfn <= wfn - 4'd1; wne <= rv | (|wfn[3:1]) | (wne & ~wpop);
        end
    generate for (g = 0; g < 3; g = g + 1) begin : WAL
        sram_1024x8_t13 u_wal (.Q(wqi[8*g +: 8]), .CLK(i_clk), .CEN(wcen), .WEN(wwen), .A(wa), .D(wdd[8*g +: 8]));
    end endgenerate

    // ---------------------------------------------------------------- DP
    wire mv; wire [2:0] ms, ms7; reg [4:0] mw; wire [179:0] mf; wire [23:0] md; wire [83:0] mk;
    wire pv; wire [2:0] ps; wire [6:0] prow; wire [47:0] pd;
    wire [3:0] viol; wire vf = |viol[1:0], vg = |viol[3:2];
    wire clrv;
    // window of a replay: one more zone on every violated side
    wire [3:0] wzf = zmf | (zmf >> 1 & {4{viol[0]}}) | (zmf << 1 & {4{viol[1]}}), wzg = zmg | (zmg >> 1 & {4{viol[2]}}) | (zmg << 1 & {4{viol[3]}});
    wire [3:0] zfk = zf, zgk = zg; wire [2:0] sfk = fsl(zf), sgk = fsl(zg);
    wire mhi; wire [2:0] pm5;
    wire big;
    always @(posedge clk) if (rst) ovf <= 1'b0; else ovf <= fwd & (ovf | big | (indone & sl1));
    dp u_dp (.clk(clk), .rst(rst), .sgr(sgr), .jv(jv), .pg(pg), .psr(psr), .psw(psw), .psn(psn), .rr({polx, rr[22:0]}), .rr0(rr[0]), .jfs(jfs), .jrs(jrs),
        .vp(vp & ~out & ~npp), .hp(hp), .fwd(fwd), .big(big), .firstp(hp ? &rp[5:0] & ~fwd : ~|rp[5:0] & ~joinp), .lwp(lwp), .rwp(rwp), .joinp(joinp), .ip(ip), .shp(shp), .sp(sp), .rowp(rp),
        .sfp(sfp), .lnp(lnp), .f0p(f0p), .dlp(dlp), .elp(elp), .Xp(Xp), .wq(wq), .mv(mv), .mhi(mhi), .ms(ms), .ms7(ms7), .mf(mf), .md(md), .mk(mk),
        .pv(pv), .ps(ps), .prow(prow), .pm5(pm5), .pd(pd), .rv(rv), .ridx(ridx), .rrow(rrow), .rec(rec), .ev(ev), .erow(erow), .erec(erec), .clrv(clrv), .viol(viol));

    // ---------------------------------------------------------------- join, backtrace, plan
    wire md_; wire [2:0] ks; wire [4:0] kl; wire [1:0] kd;
    wire [4:0] btc; wire [49:0] bta; wire [39:0] pq;
    always @(posedge clk) mw <= w[ms7];
    wire btgo; reg gfw;                                      // gfw: the last seam was found, bt replays it top to bottom
    meet u_meet (.clk(clk), .v(mv), .hi(mhi), .s(ms), .w(mw), .f(mf), .d(md), .k(mk), .done(md_), .imp(btgo), .ks(ks), .kl(kl), .kd(kd));
    // every new running best of the join starts a trace, the last one stays; no start in S_IN or S_SCAN (an op of a stopped join or of a reset)
    reg         fwide; always @(posedge clk) if (rst) fwide <= 1'b0; else if (rpl_ & vf) fwide <= 1'b1; else if (st == S_IN) fwide <= 1'b0;      // the forward half had a violation in this image
    reg         gwide; always @(posedge clk) if (rst) gwide <= 1'b0; else if (rpl_ & vg) gwide <= 1'b1; else if (st == S_IN) gwide <= 1'b0;      // the backward half had a violation in this image
    bt u_bt (.gwide(gwide), .fwide(fwide), .clk(clk), .rst(rst), .start(btgo & (st[2] | st[1])), .ks(ks), .kl(kl), .kd(kd), .w(w), .pcen_n(btc), .pa_n(bta), .pq(pq), .done(bdone), .t(t), .zf(zf), .zg(zg), 
        .cf(fwd), .fstep(fstep), .fpos(fpos), .gstep(gstep), .gpos(gpos), .gfwd(gfw));

    // pointer memory: 5 macros, group g of a row in macro (g + row) mod 5
    function [2:0] pc; input [1:0] a, b; pc = (a == 2'd1) ? 3'd3 + {1'b0, b} : (a == 2'd2) ? {2'b11, |b} : {1'b0, b}; endfunction
    wire [4:0][7:0] pb;
    generate for (g = 0; g < 5; g = g + 1) begin : PE
        if (g < 4) assign pb[g] = {pd[10*g+8 +: 2], pc(pd[10*g+4 +: 2], pd[10*g+6 +: 2]), pc(pd[10*g +: 2], pd[10*g+2 +: 2])};
        else       assign pb[g] = {2'b00,           pc(pd[10*g+4 +: 2], pd[10*g+6 +: 2]), pc(pd[10*g +: 2], pd[10*g+2 +: 2])};
    end endgenerate
    reg  [4:0][9:0] pad; reg [4:0] pcn; reg pwn; reg [4:0][7:0] pdd;
    generate for (g = 0; g < 5; g = g + 1) begin : PTR
        always @(posedge clk) begin
            pad[g] <= pv ? {prow, ps} : bta[10*g +: 10];
            case (pm5) 3'd0: pdd[g] <= pb[g]; 3'd1: pdd[g] <= pb[(g+4)%5]; 3'd2: pdd[g] <= pb[(g+3)%5]; 3'd3: pdd[g] <= pb[(g+2)%5]; default: pdd[g] <= pb[(g+1)%5]; endcase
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
            zmf <= 4'hf; zmg <= 4'hf; s0f <= 0; s0g <= 0; jv <= 0; jhi <= 0; js <= 0; jsel <= 0; gfw <= 0; out <= 0; orow <= 0; osl <= 0; oact <= 0;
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
                S_IN, S_SCAN: begin dc <= 0; if (act == 0 & ~bv) st <= S_DRN; end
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
                S_BT: if (bdone) begin                         // a trace takes longer than the join: no start can come with its end
                    shift <= 1; nx <= 0; nf <= 0; ng <= 0; act <= 2'b11; ran <= 2'b11;
                    zmf <= zfk; fwd <= 0; zmg <= fwd ? 4'hf : zgk; s0f <= sfk; s0g <= fwd ? 3'd0 : sgk;
                    if (gfw) begin st <= S_OUT; out <= 1; act <= 0; oact <= 1; end else st <= S_SCAN;
                end
                S_OUT: if (oiss) begin osl <= osl + 3'd1; if (&osl) begin orow <= orow + 7'd1; if (&orow) oact <= 0; end end
            endcase
            if (rpl) begin       // replay the violated halves
                dc <= 4'd14; act <= {vg | fwd, vf}; ran <= {vg | fwd, vf}; fwd <= 0; st <= S_SCAN; jv <= 0; js <= 0; jhi <= 0; nx <= 0;
                zmf <= wzf; zmg <= wzg; s0f <= fsl(wzf); s0g <= fsl(wzg);
            end
        end
`ifdef DBG
    // one line per pass: SEAM n t zf zg so : d0 .. d127 (slab*32 + lane)
    reg [7:0] dd [0:127]; reg [3:0] zfd, zgd; always @(posedge clk) if (bdone) begin zfd <= zf; zgd <= zg; end
    integer q; reg [6:0] dlast;
    always @(posedge clk) begin
        if (v2 & shift) dd[r2] <= ap;
        if ((st == S_DRN & dc == 4'd4 & shift) | (out & vp & rp == 7'd127 & sp == 3'd7)) begin
            $write("SEAM %0d %0d %0d %0d %0d :", seam, t, zfd, zgd, 0); for (q = 0; q < 128; q = q + 1) $write(" %0d", dd[q]); $write("\n"); end
        if (rpl & vany !== (|viol | ovf)) begin if (dbg_on) begin $display("VIOL LATE at %0t", $time); $finish; end end
        if (st == S_MEET & md_ & vany !== (|viol | ovf)) begin if (dbg_on) begin $display("VIOL LATE MEET at %0t", $time); $finish; end end
        if (bdone & btgo) begin if (dbg_on) begin $display("DONE WITH START at %0t", $time); $finish; end end
        if (rpl) $display("REPLAY after seam %0d viol %b ovf %b", seam, viol, ovf);
        if ((ev & ep[erow[6]] & ~(epop & eh == erow[6])) | (iev & ep[irow[6]])) begin if (dbg_on) begin $display("EDGE LOST at %0t", $time); $finish; end end
        if ((fpush & ~fpop & fo2) | (gpush & ~gpop & go2) | wfn > 8) begin if (dbg_on) begin $display("OVERFLOW f %b g %b wfn %0d at %0t", fo2, go2, wfn, $time); $finish; end end
    end
`endif
`ifdef FORCEQ
    reg fqa = 0; reg [2:0] fqb, fqt; reg [3:0] fqm, fqf, fqg; reg [7:0] fqp, fqq; integer fqn = 0, fqi, fqs = 32'd7; wire [7:0] fqz;
    task fqnew; begin
        fqb = (0 + ($unsigned($random(fqs)) % 7)); fqt = (0 + ($unsigned($random(fqs)) % 8)); fqm = 0;
        for (fqi = 0; fqi < 8; fqi = fqi + 1) if ((fqi >= fqb | fqi >= fqt) & (fqi <= fqb + 1 | fqi <= fqt)) fqm[fqi / 2] = 1'b1;
        fqf = fqm | ($random(fqs) & $random(fqs)); fqg = fqm | ($random(fqs) & $random(fqs)); fqp = {fqb + 3'($random(fqs) & 1), 5'd3}; fqq = {fqb + 3'($random(fqs) & 1), 5'd3}; end endtask
    integer fqk = 0, fqw = 0, fqh [0:3], fqd = 0; reg fqx = 0, fql = 0; initial begin for (fqi = 0; fqi < 4; fqi = fqi + 1) fqh[fqi] = 0; fqs = `FQSEED; end
    // worst case for the last F writes: F first, then 64 - x G rows that read all slabs and write nothing (seam at the last pixel of slab t), so no cycle is free
    `ifdef FQTRACE
    always @(posedge clk) if (fqa & fqx & fqk > 1 & fqk < 6 & (nf > 6'd61 | ~act[0]) & (st == S_SCAN | st == S_DRN)) $display("FQT %0t st%0d act%b bv%b bh%b bs%0d start%b | rdf%b rmf%b rdg%b rmg%b npg%b | F wait %0d G wait %0d fc%0d gc%0d | wrf%b any%b popF%b popG%b | nf%0d ng%0d t%0d fpos %0d.%0d gpos %0d.%0d w%0d", $time, st, act, bv, bh, bs, start, rdf, rmf, rdg, rmg, npg, {1'b0,fo1}+{1'b0,fo2}, {1'b0,go1}+{1'b0,go2}, fc, gc, wrf, any, fpop, gpop, nf, ng, t, fpos[7:5], fpos[4:0], gpos[7:5], gpos[4:0], w[t]);
`endif
    always @(posedge clk) begin fql <= fqa & fqx & st == S_SCAN; if (fql & st == S_DRN & dc == 0) fqh[{1'b0, fo1} + {1'b0, fo2}] = fqh[{1'b0, fo1} + {1'b0, fo2}] + 1; end
    always @(negedge clk) begin
        if (fqd > 0) begin fqd = fqd - 1; if (fqd == 0) begin release bdone; st = S_SCAN; end end      // the new case is stable for 6 cycles first, as after a real trace
        else if (fqk < 6000 & ~rst & ((~fqa & st == S_SCAN & shift) | (fqa & st == S_JOIN & idle & ~jq & ~jrun & ~jr_ & ~jr0 & ~jr1 & ~jr2))) begin
            fqnew; if (fqk % 4 != 0) begin fqt = (fqk % 8 < 4) ? fqb + 3'd2 : fqb - 3'd1; if (fqb == 6 & fqk % 8 < 4) fqt = 3'd5; if (fqb == 0 & fqk % 8 >= 4) fqt = 3'd2;
                fqm = 0; for (fqi = 0; fqi < 8; fqi = fqi + 1) if ((fqi >= fqb | fqi >= fqt) & (fqi <= fqb + 1 | fqi <= fqt)) fqm[fqi / 2] = 1'b1; fqf = fqm; fqg = fqm; end
            fqx = fqk % 3 == 1; if (fqx) begin fqt = (3 + ($unsigned($random(fqs)) % 4)); fqf = 4'hf; fqg = 4'hf; fqq = {fqt, w[fqt] - 5'd1}; fqp = {fqt - 3'd1, 5'd12}; end      // every F row writes slabs t-1 and t, in the middle lanes
            fqa = 1; fqn = fqn + 1; fqk = fqk + 1;
            force zmf = fqf; force zmg = fqg; force s0f = fsl(fqf); force s0g = fsl(fqg); force t = fqt; force fpos = fqp; force gpos = fqq; force wup = 1'b0; force rpl = 1'b0;
            force bdone = 1'b0; fqd = 6; st = S_BT; act = 2'b11; ran = 2'b11; nf = 6'd50 + ($random(fqs) & 7); ng = 6'd50 + ($random(fqs) & 7); nx = 0; phf = 0; phg = 0; jv = 0; js = 0; jhi = 0; dc = 0; shift = 1; end
        else if (fqa & fqk == 6000 & st == S_JOIN & idle & ~jq & ~jrun) begin if (dbg_on) begin $display("PORTCHK forced scans %0d, F-then-G scans that end with 0/1/2 F entries waiting %0d/%0d/%0d, wall records %0d", fqn, fqh[0], fqh[1], fqh[2], wmx); $finish; end end
    end
    always @(posedge clk) if (fqa) begin if (fstep & ~fqx) fqp <= {fqb + 3'($random(fqs) & 1), 5'd3}; if (gstep & ~fqx) fqq <= {fqb + 3'($random(fqs) & 1), 5'd3}; end
`endif
`ifdef DBG
    // PORTCHK
    wire [9:0] iaj = {~jqo, {6{jqo}}, jqs}; reg [9:0] iak; reg jrk; integer pk, wmx = 0, jrw = 0;
    always @(posedge clk) begin iak <= {orw_, os_}; jrk <= jr_ & ~rst; if (wfn > wmx) wmx = wfn; if (~rst & jq & (fo1 | go1)) jrw = jrw + 1;
        if (~rst & jq & ((fo1 & fa[frp] == iaj) | (fo2 & fa[~frp] == iaj) | (go1 & ga[grp_] == iaj) | (go2 & ga[~grp_] == iaj) | (wrf & {rp, sp} == iaj) | (wrg & {rp, sp} == iaj))) begin if (dbg_on) begin $display("PORTCHK OVERFLOW join read of a row with a waiting write %0h at %0t", iaj, $time); $finish; end end
        if (~rst & jq & (iss | fer | ger)) begin if (dbg_on) begin $display("PORTCHK OVERFLOW join read together with a read or a write at %0t", $time); $finish; end end
        if (~rst & jq & seq & fo1) begin if (dbg_on) begin $display("PORTCHK OVERFLOW LAST F WRITES: a forward entry still waits at a join read after F-then-G at %0t", $time); $finish; end end
        if (~rst & jrk) for (pk = 0; pk < 24; pk = pk + 1) if (icen[pk] !== 1'b0 | iwen[pk] !== 1'b1 | ia[pk/3] !== iak) begin if (dbg_on) begin $display("PORTCHK OVERFLOW join read lost bank %0d at %0t", pk, $time); $finish; end end
    end
    always @(posedge out) $display("PORTCHK max wall records %0d, join reads while writes wait %0d", wmx, jrw);
`endif
`ifdef DBG
    // PIXCHK (pixel store): reference copy of the last row of both halves (as the two arrays of v72_ak4); every previous-row pixel that a scan op
    // or a join op uses is compared with it. Also: before the first image read of a row 63 that was rewritten in this scan, all forward writes are done.
    reg [23:0][7:0] pcf [0:7], pcg [0:7]; reg [2:0] rplx; reg [23:0][7:0] pcr, pcs; reg pcb; reg pcl;
    integer pi, pl, ncs = 0, ncj = 0, nsq = 0, nlate = 0;
    always @(posedge clk) begin
        rplx <= {rplx[1:0], rpl};
        if (~rst & vp & ~joinp & ~out & ~npp) begin                                          // scan op in stage p
            pcr = (hp & ~(fwd & rp == 7'd64)) ? pcg[sp] : pcf[sp]; pcb = 0; pl = 0;
            if (~(hp ? rp == 7'd127 & ~fwd : rp == 7'd0)) begin
                for (pi = 0; pi < 24; pi = pi + 1) if (lnp[pi]) pl = pi;
                for (pi = 0; pi <= pl; pi = pi + 1) if (u_dp.pun[pi] !== pcr[pi]) pcb = 1;
                if (u_dp.pun[23] !== pcr[pl]) pcb = 1;
                ncs = ncs + 1; if (pcb) begin if (dbg_on) begin $display("PIXCHK scan pixel wrong, row %0d slab %0d at %0t", rp, sp, $time); $finish; end end end
            if (hp) pcg[sp] <= Xp; else pcf[sp] <= Xp; end
        if (~rst & u_dp.join4 & ~fwd & ~(rpl | (|rplx))) begin                               // join op in stage 4
            pcr = pcf[u_dp.s4]; pcs = pcg[u_dp.s4]; pcb = 0; pl = 0;
            for (pi = 0; pi < 24; pi = pi + 1) if (u_dp.ln4[pi]) pl = pi;
            for (pi = 0; pi <= pl; pi = pi + 1) if (u_dp.pu4[pi] !== pcr[pi] | u_dp.X[pi] !== pcs[pi]) pcb = 1;
            if (u_dp.pu4[23] !== pcr[pl] | u_dp.xl4 !== pcs[pl]) pcb = 1;
            pcs = pcg[u_dp.s4 + 3'd1]; if (u_dp.s4 != 3'd7 & (u_dp.i4 == (pl >= 12)) & u_dp.rgtl !== pcs[0]) pcb = 1;
            ncj = ncj + 1; if (pcb) begin if (dbg_on) begin $display("PIXCHK join pixel wrong, slab %0d upper %0d at %0t", u_dp.s4, u_dp.i4, $time); $finish; end end end
        if (~rst & jq & jqo & ran[0] & zmf[jqs[2:1]]) begin nsq = nsq + 1;                   // only after a scan with the forward half first
            pcl = fo1 | (|fc) | wrf | (v3 & ~h3) | (v2 & ~h2) | (v1 & ~h1) | (v0 & ~h0) | (ov_ & ~oh_);
            if (pcl) begin if (dbg_on) begin $display("PIXCHK forward writes not finished, slab %0d at %0t", jqs, $time); $finish; end end end
    end
    always @(posedge out) $display("PIXCHK ok: scan ops %0d, join ops %0d, row 63 reads after a forward-first scan %0d", ncs, ncj, nsq);
`endif
endmodule
