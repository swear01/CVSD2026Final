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
    localparam S_IN = 3'd0, S_SCAN = 3'd1, S_DRN = 3'd2, S_JOIN = 3'd3, S_MEET = 3'd4, S_BT = 3'd5, S_OUT = 3'd7;
    wire clk = i_clk;
    wire rst = i_rst;                                    // synchronous reset, straight from the pin (TA ruling: no register in front)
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
    reg         out;                                     // st == S_OUT (never left)

    // ---------------------------------------------------------------- input
    reg  [31:0] inr;
    reg         inv, rdy;
    reg  [2:0]  igrp, islab;                             // word in slab, slab
    reg  [6:0]  irow;                                    // rows completely queued (saturates in indone)
    reg         indone;
    reg  [7:0]  ip0;
    wire        ilast = (igrp == 3'd5) | (islab == 3'd7 & igrp == 3'd4);
    wire        ieor  = ilast & (islab == 3'd7);
    assign o_in_ready = rdy;
    always @(posedge clk) begin inr <= i_in_data; if (inv & igrp == 0 & islab == 0) ip0 <= inr[31:24]; end
    always @(posedge clk)
        if (rst) begin inv <= 0; rdy <= 0; igrp <= 0; islab <= 0; irow <= 0; indone <= 0; end
        else begin
            rdy <= ~(indone | (inv & ieor & (&irow))); inv <= i_in_valid & rdy & ~indone;
            if (inv) begin
                igrp <= ilast ? 3'd0 : igrp + 3'd1;
                if (ilast) islab <= islab + 3'd1;
                if (ieor) begin irow <= irow + 7'd1; if (&irow) indone <= 1'b1; end
            end
        end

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
    wire scan = (st == S_IN) | (st == S_SCAN);
    // conditions of the cold pass, one cycle old: the input word counter must be near the start of a slab, so a burst never fills the queues
    wire cfd = (indone | (irow > {nf6, nf} & islab != 3'd7)) & (indone | igrp == 3'd1) & ~fhv & ~ghv & ~epend & (tmf == 0);
    wire cgd = indone & ~ghv & ~fhv & ~epend;
    reg  ccf, ccg, rdf, rdg, rmf, rmg;                   // cold pass ready; row spacing done; room in the write-back queue
    wire start, pick;
    always @(posedge clk)
        if (rst) begin ccf <= 0; ccg <= 0; rdf <= 0; rdg <= 0; end
        else begin
            ccf <= ~cold | cfd; ccg <= ~cold | cgd;
            rdf <= (wfn < 4'd3) & ~(dns & bv) & ~(start & ~pick) & (tmf[2:1] == 0) & (~phf | fc == 0);
            rdg <= (wfn < 4'd3) & ~(dns & bv) & ~(start &  pick) & (tmg[2:1] == 0) & (~phg | gc == 0);
        end
    wire condf = act[0] & ccf, condg = act[1] & ccg;
    assign pick = (nx ? condg : condf) ? nx : ~nx;
    assign start = scan & ~bv & (pick ? condg & rdg & rmg : condf & rdf & rmf);
    wire bok = ~bnp | (bh ? ~gc[1] | (gpq & ~gc[0]) : ~fc[1] | (fpq & ~fc[0]));
    wire inp = bv ? bnp : (pick ? npg : npf) & shift & ~out, ins = bv ? bns : (pick ? phg : phf) & ~out;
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
    // op register: the memory port sees an op one cycle after it was chosen
    reg        ov_, oh_, ofs; reg [2:0] os_; reg [6:0] orw_; reg [3:0] oz_;
    always @(posedge clk) if (rst) ov_ <= 0; else ov_ <= iss;
    always @(posedge clk) begin oh_ <= ih; os_ <= isl; orw_ <= irw; ofs <= ifst; oz_ <= out ? 4'hf : bv ? bz : pick ? zmg : zmf; end
    wire olst = os_[0] & ~|(oz_ & (4'he << os_[2:1]));
    wire olw = ~os_[0] & (os_ != 3'd0) & ~oz_[os_[2:1] - 2'd1];
    wire orw = os_[0] & (os_ != 3'd7) & ~oz_[os_[2:1] + 2'd1];

    function [2:0] nwr; input [2:0] s, tt; reg [3:0] d; begin d = (s <= tt) ? {1'b0, tt} - {1'b0, s} + 4'd1 : {1'b0, s} - {1'b0, tt}; nwr = (d[3:2] != 0 | &d[1:0]) ? 3'b101 : {1'b0, d[1:0]}; end endfunction   // {three or more, entries}
    wire [2:0] nwf = nwr(fpos[7:5], t), nwg = nwr(gpos[7:5], t);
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
    wire wfree = ~iss & ~out;
    reg  fpr, gpr, frr, grr; reg [7:0] ugr;
    wire fok = fhv & ~(ghv & clash & nx), gok = ghv & ~(fhv & clash & ~nx);
    wire fer = wfree & fok, ger = wfree & gok;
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
    for (g = 0; g < 8; g = g + 1) begin : IADG always @(posedge clk) ia[g] <= ov_ ? {orw_, os_} : ugn[g] ? ga[gdp] : fa[rdp]; end
    for (g = 0; g < 24; g = g + 1) begin : IADR
        always @(posedge clk) if (rst) icen[g] <= 1'b1; else icen[g] <= ~(ov_ | (fpr & fm[frr][g]) | (gpr & gm[grr][23-g]));
    end endgenerate
    always @(posedge clk) if (v1) qr <= iq;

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
    reg  [23:0] chg2, chg3, lo3;
    reg         f64;                                     // row 64 of the forward DP: reads the F registers, writes the G registers
    always @(posedge clk) if (v2) f64 <= fwd & h2 & r2[5:0] == 0;
    reg         left3, rg3, sh3, dl3, el3; reg [7:0] sel3;
    always @* for (i = 0; i < 24; i = i + 1)
        chg2[i] = ((lreg & (~hit2 | i >= ap[4:0])) | (rreg & (~hit2 | i <= ap[4:0]))) & (i <= wl2) & ~(teq2 & i == wl2);
    generate for (g = 0; g < 24; g = g + 1) begin : MIR assign a2[g] = h2 ? qr[23-g] : qr[g]; end endgenerate
    always @(posedge clk) if (v2) begin
        rr <= a2; chg3 <= chg2; lo3 <= dec(wl2); left3 <= lreg; rg3 <= lreg | rreg; sh3 <= sh_ & teq2; sel3 <= 8'd1 << s2;
        dl3 <= sh_ & (ap[7:5] == 3'd7) & (ap[4:0] == wtop);
        el3 <= sh_ & (ap == 8'd0 | (ap[7:5] == 3'd7 & (ap[4:0] == wtop | ap[4:0] == wtm)));
    end

    // ---------------------------------------------------------------- stage 3 -> p: close the hole (or load row 64 for the join)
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
        assign xn[g] = jv ? pg[g] : ~chg3[g] ? rr[g] : left3 ? lsh : rsh;
    end endgenerate
    reg [7:0] polx;
    always @* begin polx = 0; for (i = 0; i < 24; i = i + 1) polx = polx | ({8{lo3[i]}} & rr[i]); end
    reg  [23:0] jln; reg [2:0] jss; reg [4:0] jwl;       // current join slab and its last lane; js is stable for two cycles
    always @(posedge clk) begin jwl <= w[js]; if (~jv | jhi) begin jss <= js; jln <= dec(jwl - 5'd1); end end
    reg  [4:0] wl3; always @(posedge clk) if (v2) wl3 <= wl2;
    wire [4:0] wc3 = wl3 + {4'd0, ~sh3};                 // pixels of the slab after the removal
    always @(posedge clk) if (rst) begin vp <= 0; joinp <= 0; end else begin vp <= adv3 | jv; joinp <= jv; end
    wire [7:0]  jsn = (st != S_JOIN) ? 8'd0 : ~jv ? 8'd1 : jhi ? jsel << 1 : jsel;
    always @(posedge clk) sgr <= jsn | (sel3 & {8{adv3 & h3 & ~f64 & ~jv}});     // backward op at stage p, or join op at stage 3
    always @(posedge clk) if (adv3 | jv) begin
        Xp <= xn; pol <= polx; ip <= jhi;
        hp <= h3 & ~jv; sp <= jv ? jss : s3; rp <= r3; lwp <= lw3 & ~jv; rwp <= rw3 & ~jv; f0p <= f03; dlp <= dl3; elp <= el3; shp <= sh3 & ~jv; rgp <= rg3 & ~jv; npp <= np3 & ~jv;
        lnp <= jv ? jln : sh3 ? {1'b0, lo3[23:1]} : lo3;
        sfp <= jv ? jsel : sel3 & {8{~h3 | f64}};
        wmp <= out ? {4'd0, wl3 - {3'd0, 1'b1, sh3}, wl3 - {3'd0, sh3, ~sh3}, wl3 - {4'd0, sh3}, wc3} : chg3;     // output pass (it removes the last seam): width - 3, - 2, - 1, width
    end

    // queues
    // decided at stage 3, so the queue enables come straight from flops. shift and out do not change while an op is in stage 3 or p
    reg  wrf, wrg, rlf, rlg;                             // write of the F / G half (a full queue must not see the other half's data); reserved but nothing to write
    wire wr3 = adv3 & ~jv & (out | (shift & |chg3)), rl3 = adv3 & ~jv & shift & ~out & ~|chg3 & (np3 | rg3);
    always @(posedge clk) if (rst) begin wrf <= 0; wrg <= 0; rlf <= 0; rlg <= 0; end
        else begin wrf <= wr3 & (~h3 | out); wrg <= wr3 & h3 & ~out; rlf <= rl3 & ~h3; rlg <= rl3 & h3; end
    assign fpush = (ipush & ~irow[6]) | wrf;
    assign gpush = (ipush &  irow[6]) | wrg;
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
        if (fpush) begin fm[fwp] <= qm; fa[fwp] <= qa; end
        if (gpush) begin gm[gwp] <= qm; ga[gwp] <= qa; end
    end
    // bank tests: a new entry against the entries of the other half; every entry (also the one that is just written) against the read that is chosen now
    wire [7:0] wf3 = g3(wmp), wg3 = g3m(wmp), f30 = g3(fm[0]), f31 = g3(fm[1]), g30 = g3m(gm[0]), g31 = g3m(gm[1]);
    always @(posedge clk) begin
        if (fpush) cl[fwp] <= {2{ipush}} | {|(wf3 & g31), |(wf3 & g30)};
        if (gpush) begin cl[0][gwp] <= ipush | |(wg3 & f30); cl[1][gwp] <= ipush | |(wg3 & f31); end
    end
    // reserved entries: the sums are ready early, the start decision only selects
    wire [1:0] fcb = fc - {1'b0, fpq} - {1'b0, rlf}, gcb = gc - {1'b0, gpq} - {1'b0, rlg};
    wire [1:0] fc1 = fcb + 2'd1, gc1 = gcb + 2'd1, fck = fcb + kf, gck = gcb + kg;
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
        rmf <= (st != S_SCAN) | ~shift | ((fpop | rlf) ? ({1'b0, fc} + {1'b0, kf} <= (fpq ? 3'd4 : 3'd3)) : ({1'b0, fc} + {1'b0, kf} <= (fpq ? 3'd3 : 3'd2)));
        rmg <= (st != S_SCAN) | ~shift | ((gpop | rlg) ? ({1'b0, gc} + {1'b0, kg} <= (gpq ? 3'd4 : 3'd3)) : ({1'b0, gc} + {1'b0, kg} <= (gpq ? 3'd3 : 3'd2)));
    end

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
    // after a violation the widened window stays the minimum of that half for the next 3 passes (while the new window meets it): the same violation tends to repeat
    reg  [3:0] stf, stg; reg [1:0] scf, scg;
    reg  [3:0] stfq, stgq; always @(posedge clk) begin stfq <= stf & {4{scf != 0}}; stgq <= stg & {4{scg != 0}}; end      // 0 when the count is 0; stable long before S_BT ends
    wire kpf = |(zf & stfq), kpg = |(zg & stgq);
    wire [3:0] zfk = kpf ? zf | stfq : zf, zgk = kpg ? zg | stgq : zg;
    wire [2:0] sfk = kpf ? fsl(zf | stfq) : fsl(zf), sgk = kpg ? fsl(zg | stgq) : fsl(zg);
    wire mhi; wire [2:0] pm5;
    wire big;
    always @(posedge clk) if (rst) ovf <= 1'b0; else ovf <= fwd & (ovf | big | (indone & sl1));
    dp u_dp (.clk(clk), .rst(rst), .sgr(sgr), .jv(jv), .pg(pg),
        .vp(vp & ~out & ~npp), .hp(hp), .fwd(fwd), .big(big), .firstp(hp ? &rp[5:0] & ~fwd : ~|rp[5:0] & ~joinp), .lwp(lwp), .rwp(rwp), .joinp(joinp), .ip(ip), .shp(shp), .sp(sp), .rowp(rp),
        .sfp(sfp), .lnp(lnp), .f0p(f0p), .dlp(dlp), .elp(elp), .Xp(Xp), .wq(wq), .mv(mv), .mhi(mhi), .ms(ms), .ms7(ms7), .mf(mf), .md(md), .mk(mk),
        .pv(pv), .ps(ps), .prow(prow), .pm5(pm5), .pd(pd), .rv(rv), .ridx(ridx), .rrow(rrow), .rec(rec), .ev(ev), .erow(erow), .erec(erec), .clrv(clrv), .viol(viol));

    // ---------------------------------------------------------------- join, backtrace, plan
    wire md_, bdone; wire [2:0] ks; wire [4:0] kl; wire [1:0] kd;
    wire [4:0] btc; wire [49:0] bta; wire [39:0] pq;
    always @(posedge clk) mw <= w[ms7];
    wire btgo; reg gfw;                                      // gfw: the last seam was found, bt replays it top to bottom
    meet u_meet (.clk(clk), .v(mv), .hi(mhi), .s(ms), .w(mw), .f(mf), .d(md), .k(mk), .done(md_), .imp(btgo), .ks(ks), .kl(kl), .kd(kd));
    // every new running best of the join starts a trace, the last one stays; no start in S_IN or S_SCAN (an op of a stopped join or of a reset)
    bt u_bt (.clk(clk), .rst(rst), .start(btgo & (st[2] | st[1])), .ks(ks), .kl(kl), .kd(kd), .w(w), .pcen_n(btc), .pa_n(bta), .pq(pq), .done(bdone), .t(t), .zf(zf), .zg(zg),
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
    reg         hv; reg [4:0] rem; reg hle4, hlt4; reg [23:0] hoh;       // head (idd) valid, pixels left, one-hot next pixel
    reg  [31:0] od, oa; reg [2:0][7:0] oq; reg [6:1] om; reg ov, ova;   // om: pixels that oa holds (1, 2, 3), and per byte 'from oa', one-hot in front of the output flops
    wire [23:0][7:0] qh = fd[frp];
    // hle4, hlt4: rem <= 4, rem < 4
    wire        need2 = hv & hlt4;
    wire        emit = hv & (~need2 | fhv);
    wire        hend = emit & hle4;
    assign wd_ld = out & fhv & (~hv | hle4);
    reg  [31:0] an, on; reg [4:0] fw;
    wire [4:0]  rem4 = rem - 5'd4, rn = ~need2 ? fw : (rem[1:0] == 2'd3) ? fm[frp][9:5] : (rem[1:0] == 2'd2) ? fm[frp][14:10] : fm[frp][19:15];
    always @* begin
        an = 0; for (i = 0; i < 96; i = i + 1) if (i / 4 + i % 4 < 24) an[8*(3 - i % 4) +: 8] = an[8*(3 - i % 4) +: 8] | (idd[i / 4 + i % 4] & {8{hoh[i / 4]}});
        fw = fm[frp][4:0];
        on[31:24] = oa[31:24];                           // the missing bytes come from the next chunk
        on[23:16] = ({8{om[4]}} & oa[23:16]) | ({8{om[1]}} & oq[0]);
        on[15:8]  = ({8{om[5]}} & oa[15:8])  | ({8{om[1]}} & oq[1]) | ({8{om[2]}} & oq[0]);
        on[7:0]   = ({8{om[6]}} & oa[7:0])   | ({8{om[1]}} & oq[2]) | ({8{om[2]}} & oq[1]) | ({8{om[3]}} & oq[0]);
    end
    always @(posedge clk) begin
        oa <= an; oq <= qh[2:0]; om <= {rem != 5'd1 & rem != 5'd2 & rem != 5'd3, rem != 5'd1 & rem != 5'd2, rem != 5'd1, rem == 5'd3, rem == 5'd2, rem == 5'd1}; od <= on;
        if (wd_ld) begin rem <= rn; hle4 <= rn[4:3] == 0 & (~rn[2] | rn[1:0] == 0); hlt4 <= rn[4:2] == 0; hoh <= ~need2 ? 24'd1 : 24'd16 >> rem[1:0]; end
        else if (emit) begin rem <= rem4; hle4 <= rem4[4:3] == 0 & (~rem4[2] | rem4[1:0] == 0); hlt4 <= rem4[4:2] == 0; hoh <= hoh << 4; end
    end
    always @(posedge clk) if (rst) begin hv <= 0; ova <= 0; ov <= 0; end else begin ova <= emit; ov <= ova; hv <= wd_ld | (hv & ~hend); end
    assign o_out_data = od; assign o_out_valid = ov;

    // ---------------------------------------------------------------- main FSM
    reg  [3:0] dc;
    reg  [4:0] wt0, wt1; reg [7:0] tq; reg wup;          // new width of slab t, two cycles after w[t]; t one-hot; write w[t] (dc == 3)
    always @(posedge clk) begin wt0 <= w[t]; wt1 <= wt0 - 5'd1; tq <= 8'd1 << t; wup <= ~rst & st == S_DRN & dc == 4'd2 & shift; end
    reg  idle; always @(posedge clk) idle <= ~fhv & ~ghv & ~fpr & ~gpr & ~wne & ~|ep;      // all memory writes done, one cycle old (nothing new can start where it is used); icen must load nothing but its macro

    reg  dend;                                           // last cycle of S_DRN (dc == 5)
    always @(posedge clk) if (rst) dend <= 1'b0; else dend <= st == S_DRN & dc == 4'd4;
    reg  vany, rpl;                                      // a wall check failed; replay the violated halves (st stays in S_JOIN / S_MEET for the cycle in between)
    always @(posedge clk) vany <= |viol | ovf;
    always @(posedge clk) if (rst) rpl <= 1'b0; else rpl <= ((st == S_JOIN & js[2] & (js[1] | js[0])) | st == S_MEET) & (|viol | ovf) & idle & ~rpl;
    assign clrv = (st == S_BT) | (st == S_IN) | (st == S_SCAN & dc == 4'd14);
    always @(posedge clk) begin
        if (inv & igrp == 0 & islab == 0 & irow == 0) seam <= i_seam_num[5:0]; else if (st == S_MEET & md_ & ~vany) seam <= seam - 6'd1;
        sl1 <= seam == 6'd1;
    end
    always @(posedge clk)
        if (rst) begin
            st <= S_IN; cold <= 1; fwd <= 1; nf6 <= 0; shift <= 0; phf <= 0; phg <= 0; act <= 2'b01; nf <= 0; ng <= 0; tmf <= 0; tmg <= 0; nx <= 0; bv <= 0; dc <= 0;
            zmf <= 4'hf; zmg <= 4'hf; s0f <= 0; s0g <= 0; jv <= 0; jhi <= 0; js <= 0; jsel <= 0; gfw <= 0; scf <= 0; scg <= 0; out <= 0; orow <= 0; osl <= 0; oact <= 0;
            for (i = 0; i < 7; i = i + 1) w[i] <= 5'd24; w[7] <= 5'd20;
        end else begin
            if (tmf != 0) tmf <= tmf - 3'd1;
            if (tmg != 0) tmg <= tmg - 3'd1;
            jsel <= jsn;
            for (i = 0; i < 8; i = i + 1) if (wup & tq[i]) w[i] <= wt1;      // dc == 3: all ops have read it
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
                    shift <= 1; nx <= 0; nf <= 0; ng <= 0; act <= 2'b11;
                    zmf <= zfk; fwd <= 0; zmg <= fwd ? 4'hf : zgk; s0f <= sfk; s0g <= fwd ? 3'd0 : sgk;
                    scf <= kpf ? scf - 2'd1 : 2'd0; scg <= kpg ? scg - 2'd1 : 2'd0;
                    if (gfw) begin st <= S_OUT; out <= 1; act <= 0; oact <= 1; end else st <= S_SCAN;
                end
                S_OUT: if (oiss) begin osl <= osl + 3'd1; if (&osl) begin orow <= orow + 7'd1; if (&orow) oact <= 0; end end
            endcase
            if (rpl) begin       // replay the violated halves
                dc <= 4'd14; act <= {vg | fwd, vf}; fwd <= 0; st <= S_SCAN; jv <= 0; js <= 0; jhi <= 0; nx <= 0;
                zmf <= wzf; zmg <= wzg; s0f <= fsl(wzf); s0g <= fsl(wzg);
                if (vf) begin stf <= wzf; scf <= 2'd3; end
                if (vg) begin stg <= wzg; scg <= 2'd3; end
            end
        end
endmodule
// v7 DP datapath: 24 lanes shared by the forward half (h=0, rows 0..63) and the backward half (h=1, rows 127..64).
// Stages: p = pixels in Xp, pixels of the row before read, 4 = pixels in X, old M and keys read, 5 = pixel differences, 6 = candidate sums,
// 7 = choice made, new M formed, old keys read again, 8 = new M written, 9 = wall record, new keys written, 10 = wall check.
// Keys are compared once, at stage 5: gt = left gap beats own gap, ge = right gap beats (or ties) left gap; stage 8 decodes, stage 9 only selects.
// A new row of the same half may start 6 cycles after the last one.
module dp (
    input                clk, rst,
    input                fwd,                                       // forward DP through row 127: rows 64.. use the G registers with the tie rule of F
    output reg           big,                                       // a forward cost of 16128 or more: one more row (at most 255) could wrap
    // join: row 64 pixels are read from the G array and come back as Xp
    input        [7:0]   sgr, input jv, output [23:0][7:0] pg,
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
    output               mv, mhi,
    output       [2:0]   ms, ms7,                                   // ms7: ms one cycle earlier
    output       [179:0] mf,                                        // F + G
    output       [23:0]  md,
    output       [83:0]  mk,
    // pointer write (stage 8 values)
    output               pv, output [2:0] ps, output [6:0] prow, output [2:0] pm5, output [47:0] pd,
    // wall record write (stage 9 values)
    output               rv, output [2:0] ridx, output [6:0] rrow, output [23:0] rec,
    // edge record write (stage 4)
    output               ev, output [6:0] erow, output [23:0] erec,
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
        x8 <= x7; x7 <= s6[0] ? {1'b0, ln6[23:1]} : 24'd2;
    end
    wire [23:0] l25 = {1'b0, ln5[23:1]}, l28 = {1'b0, ln8[23:1]};   // lane w-2
    wire        keep5 = ~(j5 & ~i5);          // join: both copies of a slab see the same left neighbour

    reg [23:0] r4, r5, r6, r7; reg [20:0] r8, r9; reg [6:0] rk10;        // wall word; later {key, M}

    // ---------------------------------------------------------------- frontier storage
    reg  [7:0]  sf4, sg4, sk4, o7, o8, q9;                               // one-hot slab selects
    wire [23:0][7:0]  pfr, pgr;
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
    end
    // The slab-7 array stores this duplicate at 19, not 23: the
    // right diagonal out of the image is masked, so drl5 is unused.
    // For the other seven slabs:
    // Lane 23 is either the actual last pixel or unused. In either
    // case store the last pixel there, so pu4[23] replaces the two
    // 8-entry last-pixel caches without an extra read or any new mux.
    reg [7:0] xl4;
    wire [191:0] pwrite = {xl4,X[22:0]};
    farr8 u_pf (.clk(clk), .we(sf4 & {8{v4 & ~h4 & ~join4}}), .wd(pwrite), .re(sfp), .rd(pfr), .re0(8'd0), .rd0());
    farr8 u_pg (.clk(clk), .we((sg4 | sf4) & {8{v4 & h4}}),           .wd(pwrite), .re(sgr), .rd(pgr), .re0({sfp[6:0], 1'b0}), .rd0(pg0));
    farr14 u_mf (.clk(clk), .we(o8 & {8{v8 & ~h8}}),            .wd(wmw), .re(sf4), .rd(mfr), .re0({sf4[6:0], 1'b0}), .rd0(mf0));
    farr14 u_mg (.clk(clk), .we(o8 & {8{v8 & h8}}),            .wd(wmw), .re(sg4), .rd(mgr), .re0({sg4[6:0], 1'b0}), .rd0(mg0));
    farr7 u_kg (.clk(clk), .we(q9 & {8{v9 & h9}}),           .wd(wk), .re(sk4), .rd(kr), .re0(o8), .rd0(k8), .re1(o7), .rd1(k70));
    assign pg = pgr;

    // ---------------------------------------------------------------- stage p -> 4: pixels, pixels of the previous row, both ends of the slab
    reg  [23:0][7:0] pu4;
    reg  [7:0]  xm4, lf4, rt4, p0;                         // last, last but one pixel; left / right neighbours
    reg         rn4;                                                 // the right neighbour is lane 0 of the op behind
    wire [23:0][7:0] pun = pfr | (pgr & {192{~joinp}});
    reg  [7:0]  xln, xmn;
    always @* begin
        xln = 0; xmn = 0;
        for (i = 0; i < 24; i = i + 1) begin xln = xln | ({8{lnp[i]}} & Xp[i]); if (i > 0) xmn = xmn | ({8{lnp[i]}} & Xp[i-1]); end
    end
    always @(posedge clk) if (vp) begin
        X <= Xp; pu4 <= pun; xl4 <= xln; xm4 <= xmn;
        if (~(joinp & ip)) lf4 <= (sp == 3'd0) ? (dlp ? wq[23:16] : wq[15:8]) : xl4;     // join: both copies of a slab see the same left neighbour
        rt4 <= joinp ? pg0 : f0p ? p0 : wq[7:0]; rn4 <= ~joinp & (sp != 3'd7);
    end

    // ---------------------------------------------------------------- stage 4 -> 5: pixel differences, old M and keys
    always @(posedge clk) if (v4 & s4 == 3'd0) p0 <= X[0];
    wire [7:0] lft0 = lf4;
    wire [7:0] rgtl = rn4 ? Xp[0] : rt4;
    reg  ev4; assign ev = ev4;                                       // slab 7 of a row with a new edge word; rt4 is the first pixel, computed or from the old word
    always @(posedge clk) if (rst) ev4 <= 0; else ev4 <= vp & ~joinp & elp & (sp == 3'd7);
    assign erow = row4; assign erec = {xm4, xl4, rt4};
    reg  [23:0][8:0]  cu5, cu6;                                    // {sign, difference}
    reg  [23:0][8:0]  dl5, dr5;                                    // {correction, complemented if negative}
    reg  [23:0] ci7;
    reg  [23:0][7:0]  ac7;                                           // own cost; join: G, whose high bits are needed for 12 lanes only
    reg  [11:0][5:0]  gh7;
    wire [23:0][13:0] ad7;
    generate for (g = 0; g < 24; g = g + 1) begin : AD assign ad7[g] = {gh7[g % 12], ac7[g]}; end endgenerate
    reg  [23:0][13:0] m5;
    reg  [23:0][6:0]  k5;
    reg  [8:0]  cul5, drl5;                                          // same for the last lane, whose right neighbour is in the next chunk
    reg  [13:0] mn5;                                                 // M right of the last lane
    generate for (g = 0; g < 24; g = g + 1) begin : D
        wire [7:0] pl = (g == 0) ? lft0 : X[(g + 23) % 24];
        wire [7:0] pr = X[(g + 1) % 24];                             // lane 23 is always handled as last lane
        always @(posedge clk) begin
            cu5[g] <= df(pl, pr); dl5[g] <= mag(pu4[g], pl); dr5[g] <= mag(pu4[g], pr) & {9{~first4}};
            m5[g] <= mfr[g] | (mgr[g] & {14{~join4}});
        end
    end endgenerate
    always @(posedge clk) begin cul5 <= df(xm4, rgtl); drl5 <= mag(pu4[23], rgtl); mn5 <= mf0 | (mg0 & {14{~join4}}); k5 <= kr; end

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
    reg  [23:0] kl6, kr6, km6, nr6; reg nl6;                                  // tie rules of G: win bit of the gap left / right of the lane, of the larger one; no right / left neighbour
    reg  [23:0] fu6, fl6, fr6;                                       // forced direction
    wire [13:0] srl = adm(mn5, drl5);
    generate for (g = 0; g < 24; g = g + 1) begin : S
        wire hold = (g == 0 & lw5) | (ln5[g] & rw5);
        wire mv1  = first5 & sh5 & rw5 & ln5[g];                     // the held last value moves one lane down with the layout
        wire z    = j5 | (first5 & ~h5) | hold;                      // no own cost: join, row 0, held lanes
        wire [13:0] mln = (g == 0) ? mlp : m5[(g + 23) % 24];
        wire [13:0] srn = adm(m5[(g + 1) % 24], dr5[g]);
        wire [6:0]  kp  = (g == 0) ? klp : k5[(g + 23) % 24];
        wire        gt  = kp[6:1] > k5[g][6:1];
        always @(posedge clk) begin gt6[g] <= gt; ge6[g] <= k5[(g + 1) % 24][6:1] >= kp[6:1]; end   // the last lane uses gp
        always @(posedge clk) begin
            su[g] <= m5[g] & {14{~first5 | hold}};
            sl[g] <= adm(mln, dl5[g]);
            sr[g] <= (g == 23 || (ln5[g] & ~first5)) ? srl : srn;
            cu6[g] <= ((g == 23 || ln5[g]) ? cul5 : cu5[g]) & {9{~z}};
            kl6[g] <= hk5 & ~kp[0]; kr6[g] <= hk5 & k5[g][0]; km6[g] <= hk5 & (gt ? kp[0] : k5[g][0]); nr6[g] <= ln5[g] & (s5 == 3'd7);
            fr6[g] <= mv1 | (g == 1 & lw5 & ~first5);
            fl6[g] <= l25[g] & rw5 & ~first5;
            fu6[g] <= (first5 | hold) & ~mv1;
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
        wire kL = (g == 0) & nl6, kR = nr6[g];
        wire lu = ({sl[g], 1'b0} < {su[g], kl6[g]}) & ~kL;
        wire ru = ({sr[g], 1'b0} < {su[g], kr6[g]}) & ~kR;
        wire rl = (({sr[g], 1'b0} < {sl[g], km6[g]}) | kL) & ~kR;
        wire pr = fr6[g] | (~fl6[g] & rl);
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
    reg  j8, i8;
    always @(posedge clk) if (rst) j8 <= 0; else j8 <= v7 & j7;
    always @(posedge clk) i8 <= i7;
    assign mv = j8; assign mhi = i8; assign ms = s8; assign ms7 = s7;
    generate for (g = 0; g < 12; g = g + 1) begin : J
        assign mf[15*g +: 15] = i8 ? wm8[g + 12] : wm8[g];
        assign md[2*g +: 2]   = i8 ? d8[g + 12] : d8[g];
        assign mk[7*g +: 7]   = {i8 ? k8[g + 12][6:1] : k8[g][6:1], (i8 ? k8[g + 12][0] : k8[g][0]) & ~fwd};     // seam 1: the left column wins
    end endgenerate

    // ---------------------------------------------------------------- stage 7 -> 8: new M, final directions, key maxima
    always @(posedge clk) begin if (vp) r4 <= wq; r5 <= r4; r6 <= r5; r7 <= r6; r8 <= {r7[23:17], r7[13:0]}; r9 <= r8; rk10 <= r9[20:14]; end
    function [3:0] pdec; input [2:0] c; case (c) 3'd0: pdec = {U, U}; 3'd1: pdec = {U, L}; 3'd2: pdec = {U, R}; 3'd3: pdec = {L, U}; 3'd4: pdec = {L, L}; 3'd5: pdec = {L, R}; 3'd6: pdec = {R, U}; default: pdec = {R, R}; endcase endfunction
    wire [3:0] rp7 = pdec(r7[16:14]);
    reg  [23:0][6:0] k9;
    reg  [6:0]  klq9, k80;                                           // at stage 9: last key of the slab before, first key of the slab behind
    reg  [6:0]  klq, kl8, ga, gb, kk9, kk10;
    reg  [13:0] nw, nw9;                     // wall lane: lane 1 of an even slab, lane w-2 of an odd slab
    reg  [1:0]  dw, dw8;
    wire left8 = ~s8[0], wall8 = lw8 | rw8;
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
        nw9 <= nw; dw8 <= dw;
        if (v8) klq <= kl8; klq9 <= klq; k80 <= k70;
        kk9 <= (wall8 ? rw8 : dw8 == L) ? ga : gb; kk10 <= kk9;      // check: gap to the inner neighbour; record: selected key
    end
    // slab 7 has 20 columns while fwd is set
    reg  [23:0] hi8; always @* for (i = 0; i < 24; i = i + 1) hi8[i] = (&wm8[i][13:8]) & (i < 20 | s8 != 3'd7);
    always @(posedge clk) if (rst) big <= 1'b0; else big <= v8 & |hi8;
    assign pv = v8; assign ps = s8; assign prow = row8; assign pm5 = m5r; assign pd = d8;

    // ---------------------------------------------------------------- stage 8 -> 9 -> 10: new keys
    // The winner of the old gaps between the two children. c1, c2: directions of the lanes left and right of the gap; a, b, n: old gap to the left, own,
    // to the right; x: a gap outside of the slab or the stored key of a wall; no old gap in between: a merge, seed.
    reg  in8; reg [23:0] nxt8;                                       // not the last slab; the right neighbour of the gap is lane 0 of the op behind
    always @(posedge clk) begin in8 <= s7 != 3'd7; for (i = 0; i < 24; i = i + 1) nxt8[i] <= (i == 23) | (ln7[i] & ~first7); end
    wire l2n = dnl7 & in8, r2n = dnr7 & in8;
    reg [5:0] rc9;
    always @(posedge clk) rc9 <= row8[5:0] | {6{first8}};
    wire [6:0] xk9 = rw9 ? r9[20:14] : k80;                          // the last lane of a slab with a right wall is held
    generate for (g = 0; g < 24; g = g + 1) begin : K
        wire ex  = (g == 0 & lw8) | ((ln8[g] | l28[g]) & rw8);       // outside of a wall: the key stays
        wire nxt = nxt8[g];
        wire l1 = d8[g] == L, r1 = d8[g] == R, l2 = nxt ? l2n : d8[(g + 1) % 24] == L, r2 = nxt ? r2n : d8[(g + 1) % 24] == R;
        wire ngt = nxt ? gt7[0] : gt8[(g + 1) % 24];                 // own beats right
        wire nge = nxt ? gp7 : ge8[g];                               // right beats left
        wire on = ~first8 & ~ex;
        wire sa = on & l1 & (l2 | (gt8[g] & ~(r2 & nge)));
        wire sn = (first8 & ex & sh8 & rw8) | (on & r2 & (r1 | ((l1 & gt8[g]) ? nge : ~ngt)));     // first row: held keys move one lane down with the layout
        wire sd = first8 ? ~ex : on & ((~l1 & ~r1 & l2) | (r1 & ~l2 & ~r2));     // R then L: only at a violated wall, the key stays
        wire xa = g == 1 & lw8;                                      // left gap is the stored key
        wire xn = nxt | (g < 22 & ln8[(g + 2) % 24] & rw8);          // right gap is the one of the next slab or the stored key
        reg  a9, b9, n9, x9, seed9, win9;
        always @(posedge clk) begin a9 <= sa & ~xa; n9 <= sn & ~xn; x9 <= (sa & xa) | (sn & xn); seed9 <= sd; win9 <= sd & ~first8 & r1; b9 <= ~(sa | sn | sd); end
        wire [6:0] a = (g == 0) ? klq9 : k9[(g + 23) % 24];
        wire [6:0] x = (g == 1) ? r9[20:14] : xk9;                   // lane 1 is never the last lane
        always @* wk[g] = ({7{a9}} & a) | ({7{b9}} & k9[g]) | ({7{n9}} & k9[(g + 1) % 24]) | ({7{x9}} & x) | {{6{seed9}} & rc9, win9};
    end endgenerate

    // ---------------------------------------------------------------- stage 9: wall record; 9 -> 10 -> 11: wall check
    reg  [1:0] wa, wb, o9, o10; reg [2:0] pr9; reg lt10, eq10;
    always @* begin wa = {2{left8}} & d8[0]; wb = {2{left8}} & d8[1]; for (i = 0; i < 24; i = i + 1) begin wa = wa | ({2{~left8 & l28[i]}} & d8[i]); wb = wb | ({2{~left8 & ln8[i]}} & d8[i]); end end
    always @(posedge clk) begin pr9 <= pc(wa, wb); o9 <= left8 ? wb : wa; o10 <= o9; lt10 <= nw9 < r9[13:0]; eq10 <= nw9 == r9[13:0]; end
    reg  rv9; assign rv = rv9;
    always @(posedge clk) if (rst) rv9 <= 0; else rv9 <= v8 & ~(fwd & h8) & ~(lw8 | rw8) & (s8 != 3'd0) & (s8 != 3'd7);
    assign ridx = ~s9[0] ? {1'b0, s9[2:1]} : 3'd4 + s9[2:1];
    assign rrow = row9; assign rec = {kk9, pr9, nw9};
    wire inn = (o10 == (lw10 ? R : L));
    wire [6:0] zz = (o10 == U) ? kk10 : lw10 ? mx(rk10, kk10) : mx(kk10, rk10);
    reg  v11, h11, lw11, rw11, in11, eq11, lt11, kn11, zz11, or11;
    always @(posedge clk) if (rst) v11 <= 0; else v11 <= v10 & (lw10 | rw10) & ~first10;
    always @(posedge clk) begin h11 <= h10; lw11 <= lw10; rw11 <= rw10; in11 <= inn; eq11 <= eq10; lt11 <= lt10; kn11 <= kk10 != rk10; zz11 <= zz[0]; or11 <= o10 == R; end
    wire bad = in11 ? (~eq11 | (h11 & kn11)) :
               h11 ? (lt11 | (eq11 & (lw11 ? zz11 : ~zz11))) :
                     (lt11 | (eq11 & rw11 & or11));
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
    input clk, input [7:0] we, input [24*W-1:0] wd,
    input [7:0] re, output [24*W-1:0] rd, input [7:0] re0, output [P-1:0] rd0);
    reg [24*W-1:0] mem [0:7];
    reg [24*W-1:0] a; reg [P-1:0] b; integer s;
    always @* begin a = 0; b = 0; for (s = 0; s < 8; s = s + 1) begin a = a | ({24*W{re[s]}} & mem[s]); b = b | ({P{re0[s]}} & mem[s][P-1:0]); end end
    assign rd = a; assign rd0 = b;
    // Store the last pixel from lane 23 in lane 19 of slab 7.
    always @(posedge clk) begin
        for (s = 0; s < 7; s = s + 1) if (we[s]) mem[s] <= wd;
        if (we[7]) mem[7] <= {{4*W{1'b0}},wd[24*W-1:23*W],wd[19*W-1:0]};
    end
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
    generate for (i = 0; i < 6; i = i + 1) begin : P
        localparam [4:0] L = 2*i;
        wire [4:0] base = hi ? L + 5'd12 : L;
        reg va, vb, lt, eq, vq, kc, odd;
        reg [14:0] ca, cb, co;
        reg [1:0] da, db, dc, dd, dir;
        reg [6:0] ka, kb, kd_, ke, pre, suf, all;
        wire l = vb & (cb < ca), rt = lt | (eq & kd_[0]);
        wire [6:0] both = kc ? ke : kd_;
        always @(posedge clk) begin
            va <= w > base; vb <= w > (base + 5'd1);
            ca <= f[30*i +: 15]; cb <= f[30*i+15 +: 15]; da <= d[4*i +: 2]; db <= d[4*i+2 +: 2]; ka <= k[14*i +: 7]; kb <= k[14*i+7 +: 7];
            co <= l ? cb : ca; lt <= l; eq <= vb & (cb == ca); vq <= va;
            kc <= vb & (kb[6:1] >= ka[6:1]); kd_ <= ka; ke <= kb; dc <= da; dd <= db;
            odd <= rt; dir <= rt ? dd : dc; pre <= kd_; suf <= rt ? ke : both; all <= both;
        end
        assign c1[i] = co; assign v1[i] = vq; assign n2[i] = {dir, odd, pre, suf, all}; assign o2[i] = odd;
    end endgenerate

    // ---- 2: quad costs; 3: quad keys
    wire [14:0] c2 [0:2]; wire [2:0] v2, v3; wire [23:0] n3 [0:2]; wire [1:0] l3 [0:2];
    generate for (i = 0; i < 3; i = i + 1) begin : Q
        reg [14:0] co; reg lt, eq, vq, vr, vs; reg [23:0] n; reg [1:0] ln;
        wire l = v1[2*i+1] & (c1[2*i+1] < c1[2*i]);
        wire [24:0] j = kj(lt, eq, vr, n2[2*i], n2[2*i+1]);
        always @(posedge clk) begin
            co <= l ? c1[2*i+1] : c1[2*i]; lt <= l; eq <= v1[2*i+1] & (c1[2*i+1] == c1[2*i]); vq <= v1[2*i]; vr <= v1[2*i+1];
            n <= j[23:0]; ln <= {j[24], j[24] ? o2[2*i+1] : o2[2*i]}; vs <= vq;
        end
        assign c2[i] = co; assign v2[i] = vq; assign v3[i] = vs; assign n3[i] = n; assign l3[i] = ln;
    end endgenerate

    // ---- 3: lanes 0..7 and 8..11; 4: keys of them, cost of all 12; 5: keys of all 12
    reg [14:0] c3a, c3b, c4; reg lt3, eq3, lt4, eq4, v3a, v3b, v4a, v4b, v5;
    reg [23:0] n4a, n4b, n5; reg [2:0] l4a; reg [1:0] l4b; reg [3:0] l5;
    wire la = v2[1] & (c2[1] < c2[0]), lb = v3b & (c3b < c3a);
    wire [24:0] ja = kj(lt3, eq3, v3[1], n3[0], n3[1]), jb = kj(lt4, eq4, v4b, n4a, n4b);
    always @(posedge clk) begin
        c3a <= la ? c2[1] : c2[0]; lt3 <= la; eq3 <= v2[1] & (c2[1] == c2[0]); v3a <= v2[0]; c3b <= c2[2]; v3b <= v2[2];
        c4 <= lb ? c3b : c3a; lt4 <= lb; eq4 <= v3b & (c3b == c3a); v4a <= v3a; v4b <= v3b;
        n4a <= ja[23:0]; l4a <= {ja[24], ja[24] ? l3[1] : l3[0]}; n4b <= n3[2]; l4b <= l3[2];
        n5 <= jb[23:0]; l5 <= jb[24] ? {2'b10, l4b} : {1'b0, l4a}; v5 <= v4a;
    end

    // ---- 5: running cost; 6: running lane and key since the winner
    reg [5:0] vp; reg [3:0] q4, q5;                      // op index at stages 4, 5
    reg [14:0] cr; reg lt5, eq5;
    reg [2:0] rs; reg [4:0] rl; reg [1:0] rd; reg [6:0] rk;
    wire lc = (q4 == 4'd0) | (v4a & (c4 < cr));
    wire [6:0] xk = n5[21] ? mx(rk, n5[20:14]) : rk;
    wire tk = lt5 | (eq5 & xk[0]);
    always @(posedge clk) begin
        vp <= {vp[4:0], v}; imp <= vp[5] & tk; q4 <= (vp[3] & vp[4]) ? q4 + 4'd1 : 4'd0; q5 <= q4; done <= vp[4] & (&q4);
        if (lc) cr <= c4; lt5 <= lc; eq5 <= v4a & (c4 == cr);
        if (tk) begin rs <= q5[3:1]; rl <= {1'b0, l5} + (q5[0] ? 5'd12 : 5'd0); rd <= n5[23:22]; end
        rk <= tk ? n5[13:7] : v5 ? mx(rk, n5[6:0]) : rk;
    end
    assign ks = rs; assign kl = rl; assign kd = rd;
endmodule
// Five rows per pointer read.  Alternate F and G throughout the trace;
// the half issuing now is also the half in stages 1, 3 and 5.  Every
// burst is aligned at a multiple of five *steps from the join*.  Thus
// the bank permutation is constant until we leave the current group.
module bt(input clk, input rst, input start, input [2:0] ks, input [4:0] kl,
          input [1:0] kd, input [39:0] w,
          output [4:0] pcen_n, output [49:0] pa_n, input [39:0] pq,
          output reg done, output reg [2:0] t, output reg [3:0] zf, zg,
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

    genvar b, j, h;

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
    reg [4:0] jhi, jprev;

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

    // The join mover is used twice. Initially kd selects row 63.
    // During replay it computes row 65 from the first G pointer,
    // so gfwd may change up to the first gstep without a read bubble.
    reg [7:0] center, join_g;
    reg [2:0] c;
    reg prefer_left;
    reg [7:0] fp,gp;
    reg phase;
    wire [7:0] p = phase ? gp : fp;
    reg prep, init, run, turn;
    reg [2:0] slab [0:1];
    reg [4:0] group_id [0:1], seed [0:1], skip [0:1];
    // front/coming rotate with the request half; n5/n4 likewise
    // rotate with the oldest uncommitted burst of each half.
    reg [3:0] front, coming;
    reg [3:0] n4,n5;
    reg [1:0] final_burst;
    reg v0,v1,v2,v3,v4,v5;
    reg [4:0] end5, took5, visited5;
    reg left5;
    reg [9:0] dir5;
    wire [2:0] s = slab[turn];
    reg [2:0] s1;
    always @(posedge clk) s1 <= slab[~turn];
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
        hi2 <= wd(w,run ? s1 : p[7:5]);
        prev2 <= wd(prev_w,run ? s1 : p[7:5]);
        g2 <= group_id[turn];
        g3 <= g2;
        s3 <= slab[~turn];
        gl5 <= g2[0] ? last_group(prev2) : g2>>1;
        gr5 <= |(g2 & last_group(hi2)) ? 5'd1 : g2<<1;
        cross_r5 <= |(g2 & last_group(hi2));
        seed_l5 <= g2[0] ? slot(prev2-5'd1) : 5'b10000;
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
        retry5 <= |a3[4:0] ? rows(n4+4'd1,up1,dn1) : rows(n4,up1,dn1);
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
    wire [129:0] path [0:1];
    wire [7:0] fcenter = move(join_g,kd0,jhi-5'd1,jprev-5'd1);
    reg [39:0] q;
    always @(posedge clk) begin
        q <= pq;
        if (start) begin front <= 0; coming <= 0; end
        else if (run) begin
            front <= coming;
            coming <= miss ? (took5[4] ? n5+4'd2 : n5+4'd1) : issue ? front+4'd1 : front;
        end
        // Count committed bursts rather than carrying speculative tags.
        final_burst <= {final_burst[0],req==12};
        if (start) begin n4 <= 0; n5 <= 0; end
        else begin
            n5 <= n4;
            n4 <= (v5 && took5[4]) ? n5+4'd1 : n5;
        end
        if (start) begin
            jhi <= wd(w,ks);
            jprev <= wd(prev_w,ks);
            kd0 <= kd;
            join_g <= {ks,kl};
        end else kd0 <= path[1][1:0];
        center <= fcenter;
        if (start) begin
            slab[1] <= ks;
            group_id[1] <= grp(kl);
            seed[1] <= slot(kl);
            skip[0] <= 0; skip[1] <= 0;
        end else if (prep) begin
            c <= fcenter[7:5];
            prefer_left <= fcenter[4:0]<12;
            slab[0] <= fcenter[7:5];
            group_id[0] <= grp(fcenter[4:0]);
        end else if (pre2) begin                   // gp still holds the end of chain 1
            c <= gp[7:5];
            prefer_left <= gp[4:0]<12;
            slab[0] <= gp[7:5];
            group_id[0] <= grp(gp[4:0]);
            seed[0] <= slot(gp[4:0]);
        end else if (init) begin
            seed[0] <= slot(center[4:0]);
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
    reg [14:0] r2,r3;
    reg [7:0] byte4;
    wire [7:0] a2 = walk(x2,r2,valid4);
    assign a3 = walk(a2[4:0],r3,valid4);
    wire [7:0] a4 = walk(a3[4:0],routes(byte4),valid4);
    always @(posedge clk) begin
        x2 <= a1[4:0]; visited4 <= x0 | a0[4:0]; valid4 <= valid3;
        took4 <= {|a0[4:0], |x0};
        dir4 <= {a1[6:5],a0[6:5]};
        left4 <= a1[7] | a0[7];
        r2 <= routes(bytes3[23:16]);
        r3 <= routes(bytes3[31:24]);
        byte4 <= bytes3[39:32];

        end5 <= a4[4:0];
        exited5 <= ~|a4[4:0];
        visited5 <= visited4 | x2 | a2[4:0] | a3[4:0];
        left5 <= left4 | a2[7] | a3[7] | a4[7];
        took5 <= {|a3[4:0], |a2[4:0], |x2, took4};
        dir5 <= {a4[6:5],a3[6:5],a2[6:5],dir4};
    end

    reg [1:0] complete;
    wire both = finish & complete[~turn];
    reg plan1;
    always @(posedge clk) begin
        if (rst | start) begin
            prep <= start & ~rst; init <= 0; run <= start & ~rst;
            turn <= 1; complete <= 0;
            v0 <= 0; v1 <= 0; v2 <= 0; v3 <= 0; v4 <= 0; v5 <= 0;
            hold0 <= cf; pre2 <= 0;
            plan1 <= 0; done <= 0;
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
            plan1 <= both; done <= plan1;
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
    generate for (h=0; h<2; h=h+1) begin: store
        for (j=0; j<13; j=j+1) begin: chunk
            reg [9:0] word;
            always @(posedge clk)
                if (v5 && turn==h && n5==j)
                    word <= merged;
            assign path[h][10*j+:10] = word;
        end
    end endgenerate

    // The two replay streams share the move datapath, alternating
    // between them unconditionally. The next position is ready within four
    // clocks even if an incoming step just missed its turn.
    // Cursor = {burst, slot}. After done, positions change on a step;
    // the next positions are prepared continuously between steps.
    reg [6:0] fi,gi;
    reg gfirst, forward;
    assign fpos = fp;
    assign gpos = gp;
    reg gfin;                                      // G trace ended: a top-to-bottom replay starts at the join (gfwd is valid long before)
    reg [7:0] pos1,minus2,plus2,held;
    reg [1:0] dir2;
    reg [9:0] word1;
    wire [6:0] cursor = phase ? gi : fi;
    reg [2:0] slot1;
    reg [9:0] read_word;
    integer r;
    always @* begin
        read_word=0;
        for(r=0;r<13;r=r+1) begin
            if (!phase && fi[6:3]==r[3:0]) read_word = read_word | path[0][10*r+:10];
            if ( phase && gi[6:3]==r[3:0]) read_word = read_word | path[1][10*r+:10];
        end
    end
    wire [1:0] code1 = word1[2*slot1+:2];
    function [6:0] dec;
        input [6:0] x;
        begin dec = x[2:0]==0 ? {x[6:3]-4'd1,3'd4} : {x[6:3],x[2:0]-3'd1}; end
    endfunction
    function [6:0] inc;
        input [6:0] x;
        begin inc = x[2:0]==4 ? {x[6:3]+4'd1,3'd0} : {x[6:3],x[2:0]+3'd1}; end
    endfunction
    // With two clocks of latency the live value belongs to phase,
    // while held retains the other half's next position.
    wire [7:0] advance = dir2[0] ? minus2 : dir2[1] ? plus2 : p;
    wire [7:0] nf = phase ? held : advance;
    wire [7:0] ng = phase ? advance : held;
    wire [7:0] final_pos = {s5,base(g5)+{2'b0,lane(end5)}};
    always @(posedge clk) begin
        if (start) phase <= 0;
        else phase <= ~phase;
        word1 <= read_word;
        slot1 <= cursor[2:0];
        pos1 <= p;
        minus2 <= move(pos1,2'd1,hi2-5'd1,prev2-5'd1);
        plus2 <= move(pos1,2'd2,hi2-5'd1,prev2-5'd1);
        dir2 <= !phase && forward ? code1 : {code1[0],code1[1]};
        held <= advance;

        gfin <= finish & turn & ~start;
        if (finish && !turn) begin fp <= final_pos; fi <= {4'd12,3'd2}; end
        else if (fstep) begin fp <= nf; fi <= dec(fi); end
        if (finish && turn) begin
            gp <= final_pos; gi <= {4'd12,3'd2}; gfirst <= 0; forward <= 0;
        end else if (gfin) begin
            gfirst <= gfwd | cf; if (gfwd | cf) gp <= join_g;
        end else if (gstep) begin
            gp <= gfirst ? center : ng;
            gi <= gfirst ? 7'd1 : forward ? inc(gi) : dec(gi);
            if (gfirst) forward <= 1;
            gfirst <= 0;
        end
    end

    // Accumulate the zones touched and their margins. The walk is
    // contiguous, so any interior margin is already in the span.
    // Margin: 12 columns for G, 8 for F (F is in the stage before v5 while turn is 1).
    reg [4:0] near_lo,near_hi,at_end;
    generate for (j=0; j<5; j=j+1) begin: margin
        integer i;
        reg ml,mr,me;
        always @* begin
            ml=0; mr=0; me=0;
            for(i=0;i<5;i=i+1) begin
                ml=ml | (g2[i] && (5*i+j<10 || (5*i+j<14 && ~turn)));
                mr=mr | (g2[i] && (5*i+j+11>hi2 || (5*i+j+15>hi2 && ~turn)));
                me=me | (g2[i] && (5*i+j+1>=hi2));
            end
        end
        always @(posedge clk) begin
            near_lo[j] <= ml;
            near_hi[j] <= mr;
            at_end[j] <= me;
        end
    end endgenerate
    wire [3:0] zone = 4'b1 << s5[2:1];
    wire full = (s5==0 && g5[0] && visited5[0]) ||
                (s5==7 && |(at_end & visited5));
    wire [3:0] extend_z = zone | (full ? 4'h9 : 4'h0) |
                         (!s5[0] && |(near_lo & visited5) ? zone>>1 : 4'h0) |
                         ( s5[0] && |(near_hi & visited5) ? zone<<1 : 4'h0);
    wire [7:0] reach;
    reg [7:0] within_qd;
    reg [3:0] zm [0:1];
    always @(posedge clk) begin
        if (init) begin
            within_qd <= 8'hff; zm[0] <= 0; zm[1] <= 0;
        end else if (v5) begin
            within_qd <= within_qd & reach;
            zm[turn] <= zm[turn] | extend_z;
        end
    end

    // TPOL=1. A slab j is within queue depth of the whole seam iff
    // every visited slab lies in [j-1,j+2]. Try both windows, then
    // distance alone, then all eligible slabs (rows that write three or more slabs).
    reg [7:0] eligible;
    wire [7:0] close, common;
    // Include the retiring burst so only the priority choice and
    // final bridge are left after the endpoint has been captured.
    wire [3:0] zcommon = (zm[0] | (turn ? 4'd0 : extend_z)) &
                         (zm[1] | (turn ? extend_z : 4'd0));
    generate for (j=0; j<8; j=j+1) begin: allowed
        localparam [7:0] allowed_s = (j==0) ? 8'h07 : (8'h0f << (j-1));
        assign reach[j] = allowed_s[s5];
        always @(posedge clk) eligible[j] <= w[5*j+:5] > 6;
        assign close[j] = eligible[j] & within_qd[j] & reach[j];
        assign common[j] = close[j] & zcommon[j/2];
    end endgenerate
    reg [7:0] candidates;
    always @(posedge clk)
        if (both) begin
            candidates <= |common ? common : |close ? close : eligible;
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
    // Both halves include their join position. Connect t to that zone
    // (not to a possible disjoint edge added by the full flag).
    function [3:0] bridge_oh;
        input [3:0] a;
        input [1:0] b;
        integer i;
        begin
            for (i=0;i<4;i=i+1)
                bridge_oh[i] = (|(a & (4'hf>>(3-i))) && i[1:0]<=b) || (b<=i[1:0] && |(a>>i));
        end
    endfunction
    wire [3:0] zone_pick = {|win[7:6],|win[5:4],|win[3:2],|win[1:0]};
    wire [2:0] chosen = {|win[7:4],|(win & 8'hcc),|(win & 8'haa)};
    always @(posedge clk)
        if (plan1) begin
            t <= chosen;
            zf <= zm[0] | bridge_oh(zone_pick,c[2:1]);
            zg <= zm[1] | bridge_oh(zone_pick,join_g[7:6]);
        end
endmodule
