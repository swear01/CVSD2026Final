// v7 DP datapath: 24 lanes shared by the forward half (h=0, rows 0..63) and the backward half (h=1, rows 127..64).
// Stages: p = pixels in Xp, pixels of the row before read, 4 = pixels in X, old M and keys read, 5 = pixel differences, 6 = candidate sums,
// 7 = choice made, new M formed, old keys read again, 8 = new M written, 9 = wall record, new keys written, 10 = wall check.
// Keys are compared once, at stage 5: gt = left gap beats own gap, ge = right gap beats (or ties) left gap; stage 8 decodes, stage 9 only selects.
// A new row of the same half may start 6 cycles after the last one.
module dp #(parameter [7:0] FS = 8'h7e, FE = 8'h7e, GS = 8'h54, GE = 8'h2a) (    // slabs with a start wall (lane 1) / an end wall (lane w-2), per half
    input                clk, rst,
    input                fwd,                                       // forward DP through row 127: rows 64.. use the G registers with the tie rule of F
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
    output       [143:0] mf,                                        // F + G
    output       [23:0]  md,
    output       [83:0]  mk,
    // pointer write (stage 8 values)
    output               pvn, hpn,                                  // a pointer write comes in the next cycle; its half
    output               pv, output [2:0] ps, output [6:0] prow, output [4:0] pm5, output [47:0] pd,      // pm5, pd: one cycle before the write, in front of their flops
    // wall record write (stage 9 values)
    input        [1:0]   wtp,                                       // forward record read by this op: which two macros hold it
    output       [1:0]   rv, output rh, output [2:0] rsl, output [6:0] rrow, output [31:0] rec,
    // edge record write (stage 4)
    output               ev, output [6:0] erow, output [23:0] erec,
    output       [23:0]  ug9, uf9, output ugt9, uft9, output reg u9, output [2:0] us9,     // gaps of slab us9 whose two paths have not met since the first row, backward and forward, and of the last two gaps, behind an end wall (or); u9: upper op of a join slab
    input                clrv,
    input                dd, input j2, input [3:0] hm, output [11:0] mbad,   // slow pass; second join; smallest high digit; a half of this column is saturated
    output reg   [3:0]   viol,                                      // wall violated {G right, G left, F right, F left}
    // forward wall whose stored path comes from inside and whose cost would be higher now: the record stays (a lower bound), the place is marked. frw: end wall; slab and eight rows of it
    output               fup, output frw, output reg [2:0] fus, output reg [2:0] fuk
);
    // synopsys sync_set_reset "rst"
    localparam N = 11;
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
    function [N:0] adm; input [N:0] m; input [8:0] d; reg [N+1:0] t; begin t = {m, d[8]} + {{(N-7){1'b0}}, d[7:0], d[8]}; adm = t[N+1:1]; end endfunction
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
    reg [4:0] m7; reg [5:0] y6;                                          // m7: row mod 5, one-hot
    reg tr7, tr8, tl7, tl8;                                              // slab with an end wall / a start wall
    reg [23:0] x7, x8;                                                   // wall lane: lane 1 of an even slab, lane w-2 of an odd slab
    reg [23:0] q7;                                                   // lane w-2 of a slab with a right wall
    reg [23:0] ln5, ln6, ln7, ln8, ln9;
    reg [1:0] php; always @(posedge clk) if (rst | ~dd) php <= 2'd0; else if (vp & ~joinp & sp == 3'd7) php <= php + 2'd1;      // pass of this row
    reg [1:0] ph4, ph5, ph6, ph7; reg a04, a14, a34, a05, a15, aw5, a35, a06, a08, jm5, jm6, p34;
    always @(posedge clk) begin ph4 <= php & {2{dd & ~joinp}}; ph5 <= ph4; ph6 <= ph5; ph7 <= ph6; a14 <= dd & ~joinp & php == 2'd1; a34 <= dd & ~joinp & php[0]; p34 <= ~dd | (php == 2'd2);
        a05 <= dd & ~join4 & ph4 == 2'd0; a15 <= a14; aw5 <= ph4[1]; a35 <= &ph4; a06 <= a05; a08 <= dd & ph7 == 2'd0; jm5 <= join4 & j2; jm6 <= jm5; end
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
        row5 <= row4; row6 <= row5; row7 <= row6; row8 <= row7; row9 <= row8; y6 <= msum(row5); for (i = 0; i < 5; i = i + 1) m7[i] <= y6 == i | y6 == i + 5 | y6 == i + 10 | y6 == i + 15 | y6 == i + 20 | y6 == i + 25 | y6 == i + 30;
        ln5 <= ln4; ln6 <= ln5; ln7 <= ln6; ln8 <= ln7; ln9 <= ln8; q7 <= {1'b0, ln6[23:1]} & {24{rw6}};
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
    wire [23:0][N-1:0] mfr, mgr;
    wire [23:0][6:0]  wkd;                                           // key write data; in a slow pass flags of the lane
    wire [23:0][6:0]  kr, k8;                                        // old keys at stage 4 and again at stage 8
    wire [6:0]  k70;                                                 // key of lane 0 at stage 7
    wire [7:0]  pg0;
    wire [N-1:0] mf0, mg0, mf0a, mg0a; wire [23:0][6:0] kra;
    reg  [23:0][N:0] wm8;
    wire [23:0][N-1:0] wmw;                                           // what the arrays store
    reg  [23:0][7:0]  X;
    reg  [23:0][6:0]  wk;
    reg  [23:0][1:0]  d8; wire [23:0][1:0] d8n;
    wire [7:0] sk_next = joinp ? sfp : dd ? 8'd1 << sp : sgr;
    // Capture the next key bypass alongside q9, sk4, v9 and h9. dd stays live.
    reg key_hit;
    always @(posedge clk) key_hit <= ~rst & v8 & h8 & (|(o8 & sk_next));
    always @(posedge clk) begin
        sf4 <= (dd & ~joinp) ? (8'd1 << sp) & {8{~php[0]}} : sfp & {8{~(joinp & fwd & ~j2)}}; sk4 <= sk_next;
        sg4 <= ((dd ? (8'd1 << sp) & {8{php[0]}} : sgr) & {8{~jv & ~joinp}}) | ({8{j5}} & 8'd1 << s5);              // join: G is read at stage 6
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
    farr8 u_px (.clk(clk), .we(ps4 & {10{v4 & ~join4 & p34}}), .wd(pwrite), .re(psr), .rd(prd), .re0(psn), .rd0(pg0));
    reg [5:0] ddl; always @(posedge clk) ddl <= {6{dd}};                 // write side: 0..3 saturation masks of six lanes each, 4 flag data, 5 write enable of the keys
    reg wf8, wg8;                                                       // v8 & ~h8, v8 & h8
    always @(posedge clk) if (rst) begin wf8 <= 0; wg8 <= 0; end else begin wf8 <= v7 & ~j7 & (dd ? ph7 == 2'd2 : ~h7); wg8 <= v7 & ~j7 & (dd ? ph7 == 2'd3 : h7); end
    farr14 u_mf (.clk(clk), .we(o8 & {8{wf8}}),            .wd(wmw), .re(sf4), .rd(mfr), .re0({sf4[6:0], 1'b0}), .rd0(mf0a));
    farr14 u_mg (.clk(clk), .we(o8 & {8{wg8}}),            .wd(wmw), .re(sg4), .rd(mgr), .re0({sg4[6:0], 1'b0}), .rd0(mg0a));
    farr7 u_kg (.clk(clk), 
        .we((q9 & {8{v9 & h9 & ~ddl[5]}}) | (o8 & {8{v8 & ddl[5]}})),           .wd(wkd), .re(sk4), .rd(kra), .re0(ok8), .rd0(k8), .re1(ok7), .rd1(k70));
    // row spacing 5: lane 0 of the slab behind is in stage 8 (M), the own slab in stage 9 (keys) of the row before; both are written at the end of this cycle
    wire byf = |(o8 & {sf4[6:0], 1'b0}) & wf8, byg = |(o8 & {sg4[6:0], 1'b0}) & wg8, byk = key_hit & ~dd;
    assign mf0 = byf ? wmw[0] : mf0a; assign mg0 = byg ? wmw[0] : mg0a;
    generate for (g = 0; g < 24; g = g + 1) begin : BY assign kr[g] = byk ? wk[g] : kra[g]; end endgenerate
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
        X <= Xp & {192{~(dd & ~joinp & php[0])}}; if (~(joinp & ip)) pu4 <= pun; xl4 <= xln; xm4 <= xmn;
        if (~(joinp & ip)) lf4 <= (sp == 3'd0) ? (dlp ? wq[23:16] : wq[15:8]) : xl4;     // join: both copies of a slab see the same left neighbour
        rt4 <= joinp ? pg0 : f0p ? p0 : wq[7:0]; rn4 <= joinp ? ip : sp != 3'd7; rj4 <= joinp & ~ip & jrs; rk4 <= joinp ? ~ip & ~jrs : sp == 3'd7;     // one-hot
    end

    // ---------------------------------------------------------------- stage 4 -> 5: pixel differences, old M and keys
    always @(posedge clk) if (v4 & s4 == 3'd0) p0 <= X[0];
    wire [7:0] lft0 = lf4 & {8{~a34}};
    wire [7:0] rgtl = {8{~a34}} & (({8{rn4}} & Xp[0]) | ({8{rj4}} & rr0) | ({8{rk4}} & rt4));
    wire [7:0] rgta = {8{~a34}} & (({8{rn4}} & Xp[0]) | ({8{rk4}} & rt4));      // rgtl without the late join case, for drl5
    reg  ev4; assign ev = ev4;                                       // slab 7 of a row with a new edge word; rt4 is the first pixel, computed or from the old word
    always @(posedge clk) if (rst) ev4 <= 0; else ev4 <= vp & ~joinp & elp & (sp == 3'd7);
    assign erow = row4; assign erec = {xm4, xl4, rt4};
    reg  [23:0][8:0]  cu6;                                         // {sign, difference}
    reg  [23:0][8:0]  dl5, dr5;                                    // {correction, complemented if negative}
    reg  [23:0] ci7; reg [11:0] nm, nm7; always @* for (i = 0; i < 12; i = i + 1) nm[i] = jm6 & ((i6 ? mgr[(i + 12) % 24][3:0] : mgr[i][3:0]) != hm); always @(posedge clk) nm7 <= nm;

    reg  [23:0][7:0]  ac7;                                           // own cost; join: G, whose high bits are needed for 12 lanes only
    reg  [11:0][N-9:0]  gh7;
    wire [23:0][N-1:0] ad7;
    generate for (g = 0; g < 24; g = g + 1) begin : AD assign ad7[g] = {gh7[g % 12], ac7[g]}; end endgenerate
    reg  [23:0][N-1:0] m5;
    reg  [23:0][6:0]  k5;
    reg  [23:0][7:0]  X5; reg [7:0] lf5, rg5;                        // pixels once more: the own cost is formed in stage 5
    wire crl = kra[23][4];                                           // slow pass only (no bypass): the flag of the last lane is written into lane 23, which is the last one or not used
    // drk5, mnk5: the same for the last lane, whose right neighbour is in the next chunk
    generate for (g = 0; g < 24; g = g + 1) begin : D
        wire [7:0] pl = (g == 0) ? lft0 : X[(g + 23) % 24];
        wire [7:0] pr = X[(g + 1) % 24];                             // lane 23 is always handled as last lane
        always @(posedge clk) begin
            X5[g] <= X[g]; dl5[g] <= mag(pu4[g], pl) | {a14 & kra[g][3], 8'd0}; dr5[g] <= mag(pu4[g], pr) | {a14 & kra[g][4], 8'd0};
            m5[g] <= mfr[g] | (mgr[g] & {N{~join4}});
        end
    end endgenerate
    always @(posedge clk) begin lf5 <= lft0; rg5 <= rgtl;
    k5 <= kr; end

    // ---------------------------------------------------------------- stage 5 -> 6: candidate sums, key bits for ties
    reg  [23:0] ln5m; always @(posedge clk) ln5m <= ln4 & {24{v4}};   // for the last-lane selects only; a slab has at least 6 lanes
    reg  [N-1:0] mlp, ml; reg [6:0] klp, kl, klp2, kl2;               // last lane, last but one, of the slab before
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
    always @* begin ml = 0; kl = 0; kl2 = 0; for (i = 5; i < 24; i = i + 1) begin ml = ml | ({N{ln5m[i]}} & m5[i]); kl = kl | ({7{ln5m[i]}} & k5[i]); kl2 = kl2 | ({7{ln5m[i]}} & k5[i-1]); end end
    always @(posedge clk) if (v5 & keep5) begin mlp <= ml; klp <= kl; klp2 <= kl2; end
    reg  [23:0][N-1:0] su;
    reg  [23:0][N:0] sl, sr;                                        // at most 64 * 255: a straight path never costs more
    reg  hk5; always @(posedge clk) hk5 <= h4 & ~fwd;                // backward tie rule
    reg  [23:0] kl6, kr6, km6; reg nl6;  // compares of the low 4 bits with these tie bits, done in stage 5; the high bits follow in stage 6
    //                                  // tie rules of G: win bit of the gap left / right of the lane, of the larger one; no right / left neighbour
    reg  [23:0] fu6, fl6, fr6;                                       // forced direction
    // sum of the last lane: four full copies of flops and adder (lanes 5..9, 10..14, 15..19, 20..23), not merged in the synthesis
    reg  [3:0][8:0] drk5; reg [3:0][N:0] mnk5; wire [3:0][N:0] srk;
    wire [8:0] drn = ({9{rn4 & ~a34}} & mag(pu4[23], Xp[0])) | ({9{rk4 & ~a34}} & mag(pu4[23], rt4)) | ({9{rj4 & ~a34}} & mag(pu4[23], rr0)) | ({9{a34 | ~(rn4 | rk4 | rj4)}} & {1'b0, pu4[23]}) | {a14 & crl, 8'd0}; wire [N:0] mnn = {s4 == 3'd7, mf0 | (mg0 & {N{~join4}})};  // no right neighbour: larger than every own M, so the right side never wins
    generate for (g = 0; g < 4; g = g + 1) begin : LK
        always @(posedge clk) begin drk5[g] <= drn; mnk5[g] <= mnn; end
        assign srk[g] = adm(mnk5[g], drk5[g]);
    end endgenerate
    reg  [23:0] ln5s; always @(posedge clk) ln5s <= ln4;             // = ln5, only for the selects of this sum
    generate for (g = 0; g < 24; g = g + 1) begin : S
        localparam LG = g < 10 ? 0 : g < 15 ? 1 : g < 20 ? 2 : 3;
        wire last = (g > 4) & ln5[g];                                      // a slab has at least 6 lanes
        wire hold = (g == 0 & lw5) | (last & rw5);
        wire mv1  = (g > 4 && g < 23) & first5 & sh5 & rw5 & ln5[g];                     // the held last value moves one lane down with the layout
        wire z    = j5 | (first5 & ~h5) | hold | a05;                      // no own cost: join, row 0, held lanes
        wire [N-1:0] mln = (g == 0) ? mlp : m5[(g + 23) % 24];
        wire [N:0] srn = adm({1'b0, m5[(g + 1) % 24]}, dr5[g]);
        wire [N:0] slw = adm({1'b0, mln}, dl5[g]), srw = (g == 23 || (g > 4 & ln5s[g] & ~first5)) ? srk[LG] : srn;
        wire [3:0]  srx = srw[3:0];
        wire        rl0 = srx < slw[3:0], rl1 = srx <= slw[3:0];
        wire [6:0]  kp  = (g == 0) ? klp : k5[(g + 23) % 24];
        wire        gt  = kp[6:1] > k5[g][6:1];
        always @(posedge clk) begin gt6[g] <= gt; ge6[g] <= k5[(g + 1) % 24][6:1] >= kp[6:1]; end   // the last lane uses gp
        always @(posedge clk) begin
            su[g] <= (m5[g] & {N{~first5 | (hold & ~mv1)}}) | (m5[(g + 1) % 24] & {N{mv1}});
            sl[g] <= slw;
            sr[g] <= srw;
            cu6[g] <= df((g == 0) ? lf5 : X5[(g + 23) % 24], (g == 23 || last) ? rg5 : X5[(g + 1) % 24]) & {9{~z}} | {9{a35 & k5[g][2]}};
            kl6[g] <= {slw[3:0], 1'b0} < {m5[g][3:0], (hk5 & ~kp[0]) | (a15 & k5[g][0])}; kr6[g] <= {srx, 1'b0} < {m5[g][3:0], (hk5 & k5[g][0]) | (a15 & k5[g][1])}; km6[g] <= gt ? rl0 | (rl1 & hk5 & kp[0]) | (rl1 & a15 & k5[g][2]) : rl0 | (rl1 & hk5 & k5[g][0]) | (rl1 & a15 & k5[g][2]);
            fr6[g] <= (g == 1 & lw5 & ~first5) | (aw5 & k5[g][1]);
            fl6[g] <= (l25[g] & rw5 & ~first5) | (aw5 & k5[g][0]);
            fu6[g] <= first5 | hold | a05 | jm5 | (aw5 & ~|k5[g][1:0]);
        end
    end endgenerate
    always @(posedge clk) begin nl6 <= s5 == 3'd0; for (i = 0; i < 24; i = i + 1) begin ac7[i] <= (cu6[i][7:0] ^ {8{cu6[i][8]}}) | (mgr[i][7:0] & {8{j6 & ~jm6}}); if (i < 12) gh7[i] <= (i6 ? mgr[(i + 12) % 24][N-1:8] : mgr[i][N-1:8]) & {(N-8){j6 & ~jm6}}; ci7[i] <= cu6[i][8]; end end

    // ---------------------------------------------------------------- stage 6 -> 7: choose
    reg  [23:0][N:0] lr7; reg [23:0][N-1:0] su7;                                      // smaller side candidate, own column
    wire [23:0][N:0] b7;
    reg  dnl7, dnr7;                                                 // direction of lane 0 once more, only for the key of the slab before
    reg  [23:0] sd7, dr7;                                            // side taken, it is the right one
    wire [23:0][1:0]  d7;
    generate for (g = 0; g < 24; g = g + 1) begin : C
        wire kL = (g == 0) & nl6, kR = 1'b0;
        wire lu = ({sl[g][N] & ~a06, sl[g][N-1:4], 1'b0} < {1'b0, su[g][N-1:4], kl6[g]}) & ~kL;
        wire ru = ({sr[g][N] & ~a06, sr[g][N-1:4], 1'b0} < {1'b0, su[g][N-1:4], kr6[g]}) & ~kR;
        wire rl = (({sr[g][N] & ~a06, sr[g][N-1:4], 1'b0} < {sl[g][N] & ~a06, sl[g][N-1:4], km6[g]}) | kL) & ~kR;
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
            lr7[g] <= pr ? sr[g] : sl[g]; su7[g] <= su[g]; if (a06) su7[g][7:3] <= {sr[g][N], sl[g][N], rl, ru, lu}; dr7[g] <= pr;
            sd7[g] <= fl6[g] | fr6[g] | (~fu6[g] & (ru | lu));
        end
        assign b7[g] = {sd7[g] ? lr7[g][N:3] : {nm7[g % 12], su7[g][N-1:3]},low};
        assign d7[g] = {sd7[g] & dr7[g], sd7[g] & ~dr7[g]};           // U = 0, L = 1, R = 2
    end endgenerate
    // the join uses the stage 8 registers: M (F + G from the own-cost adder), direction and key of 12 lanes
    reg  j8, i8, i9; reg [5:0] i8x;                                  // i8x: copies of i8, two columns each
    reg  [23:0][6:0] k9;                                             // old keys of stage 8, one cycle later: also the key input of the join
    always @(posedge clk) if (rst) j8 <= 0; else j8 <= v7 & j7;
    always @(posedge clk) begin i8 <= i7; i8x <= {6{i7}}; i9 <= i8; end
    assign mv = j8; assign mhi = i8; assign mhi7 = i7; assign ms = s8; assign ms7 = s7;
    generate for (g = 0; g < 12; g = g + 1) begin : J
        assign mf[12*g +: 12] = i8x[g / 2] ? wm8[g + 12] : wm8[g];
        assign md[2*g +: 2]   = i8x[g / 2] ? d8[g + 12] : d8[g];
        assign mk[7*g +: 7]   = {i9 ? k9[g + 12][6:1] : k9[g][6:1], (i9 ? k9[g + 12][0] : k9[g][0]) & ~fwd};     // seam 1: the left column wins
    end endgenerate

    // ---------------------------------------------------------------- stage 7 -> 8: new M, final directions, key maxima
    always @(posedge clk) begin if (vp) begin r4 <= wq; wtq <= wtp; end
        r5 <= h4 ? {r4[23:14], {(14-N){1'b0}}, r4[N-1:0]} : {7'd0, f16[15:13], {(14-N){1'b0}}, f16[N-1:0]}; r6 <= r5; r7 <= r6; r8 <= {r7[23:17], r7[13:0]}; r9 <= r8; rk10 <= r9[20:14]; end
    function [3:0] pdec; input [2:0] c; case (c) 3'd0: pdec = {U, U}; 3'd1: pdec = {U, L}; 3'd2: pdec = {U, R}; 3'd3: pdec = {L, U}; 3'd4: pdec = {L, L}; 3'd5: pdec = {L, R}; 3'd6: pdec = {R, U}; default: pdec = {R, R}; endcase endfunction
    reg  [3:0] rp7; always @(posedge clk) rp7 <= pdec(r6[16:14]);       // stored pair; sa7, sb7: lanes that take its left / right half
    reg  [23:0] sa7, sb7; always @(posedge clk) begin sa7 <= ({1'b0, ln6[23:1]} & {24{rw6}}) | {23'd0, lw6}; sb7 <= (ln6 & {24{rw6}}) | {22'd0, lw6, 1'b0}; end
    reg  [6:0]  klq9, k80;                                           // at stage 9: last key of the slab before, first key of the slab behind
    reg  [6:0]  kl9, ga, gb, kk9, kk10;
    reg  [N:0] nw; reg [13:0] nw9; function [N-1:0] sat; input [N:0] x; sat = x[N-1:0] | {N{x[N]}}; endfunction                     // wall lane: lane 1 of an even slab, lane w-2 of an odd slab
    reg  [1:0]  dw, dw8;
    reg  [13:0] nl9;                         // lane 1 once more, for a slab with both kinds
    reg         chl9, chl10;                 // a start wall in a slab that also has an end wall
    wire left8 = ~tr8, wall8 = lw8 | rw8;
    reg  ks9; reg [23:0] xw9;                                        // the wall key is selected in stage 9, from k9
    always @* kk9 = ks9 ? ga : gb;
    generate for (g = 0; g < 24; g = g + 1) begin : NN
        wire [N+1:0] wms = {b7[g], ci7[g]} + {1'b0, ad7[g], ci7[g]};
        reg  wl8;                                                    // wall lane: the stored M is kept
        always @(posedge clk) begin wl8 <= (g == 1 & lw7) | q7[g]; wm8[g] <= wms[N+1:1]; end
        assign wmw[g] = wl8 ? r8[N-1:0] : (wm8[g][N-1:0] | {N{wm8[g][N] & ~ddl[g / 6]}});
        assign d8n[g] = sa7[g] ? rp7[3:2] : sb7[g] ? rp7[1:0] : d7[g];
        always @(posedge clk) d8[g] <= d8n[g];
        always @(posedge clk) k9[g] <= k8[g];
    end endgenerate
    always @* begin
        nw = 0; dw = 0; kl9 = 0; ga = 0; gb = 0;
        for (i = 0; i < 24; i = i + 1) begin
            nw  = nw  | ({(N+1){x8[i]}} & wm8[i]); dw = dw | ({2{x7[i]}} & d7[i]);
            kl9 = kl9 | ({7{ln9[i]}} & k9[i]);
            gb  = gb  | ({7{xw9[i]}} & k9[i]);
            if (i > 0) ga = ga | ({7{xw9[i]}} & k9[i-1]);
        end
    end
    always @(posedge clk) begin
        nw9 <= sat(nw); nl9 <= sat(wm8[1]); chl9 <= lw8 & tr8; chl10 <= chl9; dw8 <= dw;
        if (v9) klq9 <= kl9; k80 <= k70;
        ks9 <= wall8 ? rw8 : dw8 == L; xw9 <= x8; kk10 <= kk9;      // check: gap to the inner neighbour; record: selected key
    end
    assign pvn = v6 & ~j6 & (~dd | (&ph6)); assign hpn = h6;
    assign pv = v7 & ~j7 & (~dd | (&ph7)); assign ps = s7; assign prow = row7; assign pm5 = m7; assign pd = d8n;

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
    reg  [23:0] uf [0:7]; reg [23:0] ufr, ufp; reg ufl; wire uf70 = ufp[0]; wire [23:0] ufn; wire ufk = |(ln8 & ufr);      // read at stage 7 into ufr, written at the end of stage 8: two ops of one slab never follow each other directly
    always @* begin ufp = 0; for (i = 0; i < 8; i = i + 1) ufp = ufp | ({24{o7[i]}} & uf[i]); end
    always @(posedge clk) ufr <= ufp;
    always @(posedge clk) begin if (v8) ufl <= ufk; for (i = 0; i < 8; i = i + 1) if (o8[i] & wf8) uf[i] <= ufn; end
    assign us9 = s9;
    always @(posedge clk) if (rst) u9 <= 1'b0; else u9 <= j8 & i8;
    // flags of the slab at stage 9, from the registered keys: the read path of the keys has no extra load
    reg [23:0] ufr9; always @(posedge clk) ufr9 <= ufr;
    reg  [23:0] ug1; reg [21:0] vl9;                             // both loaded with k9
    wire [23:0] e9 = ln9 | {1'b0, ln9[23:1]}; assign ugt9 = |(ug1 & e9); assign uft9 = |(ufr9 & e9);
    generate for (g = 0; g < 24; g = g + 1) begin : UG
        wire vl;                                                     // not one of the last two gaps
        if (g < 22) begin : V always @(posedge clk) vl9[g] <= |ln8[23:g+2]; assign vl = vl9[g]; end else assign vl = 1'b0;
        always @(posedge clk) ug1[g] <= &k8[g][6:1];
        assign ug9[g] = ug1[g] & vl; assign uf9[g] = ufr9[g] & vl;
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
        reg  a9, n9, x9, seed9, win9; wire b9 = ~(a9 | n9 | x9 | seed9);
        always @(posedge clk) begin a9 <= sa & ~xa; n9 <= sn & ~xn; x9 <= (sa & xa) | (sn & xn); seed9 <= sd; win9 <= sd & ~first8 & r1; end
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
        else begin rs9 <= v8 & ~dd & ~(fwd & h8) & tl8 & ~lw8; re9 <= v8 & ~dd & ~(fwd & h8) & tr8 & ~rw8; end
    always @(posedge clk) pl9 <= pc(d8[0], d8[1]);
    wire [12:0] sat_s = nl9[12:0] | {13{nl9[13]}}, sat_e = nw9[12:0] | {13{nw9[13]}};
    assign rv = {re9, rs9}; assign rh = h9; assign rsl = s9; assign rrow = row9;
    assign rec = h9 ? {8'd0, kk9, pr9, nw9} : {pr9, sat_e, pl9, sat_s};
    wire inn = (o10 == (lw10 ? R : L));
    wire [6:0] zz = (o10 == U) ? kk10 : lw10 ? mx(rk10, kk10) : mx(kk10, rk10);
    reg  [2:0] s10, k10; reg xo9, xo10, xo11;                    // xo: the lane inside of the wall points at the wall
    reg  v11, h11, lw11, rw11, in11, eq11, lt11, kn11, zz11, or11, sa10, sa11;                    // sa: the stored M is 2047 (clamped): its pointer may be out of date although M and key are equal, so the window gets wider
    always @(posedge clk) if (rst) v11 <= 0; else v11 <= v10 & (lw10 | rw10) & ~first10;
    always @(posedge clk) begin h11 <= h10; lw11 <= lw10; rw11 <= rw10; in11 <= inn; eq11 <= eq10; lt11 <= lt10; kn11 <= kk10 != rk10; sa10 <= &r9[N-1:0]; sa11 <= sa10; zz11 <= zz[0]; or11 <= o10 == R; end
    // Both lanes of a border pointing at each other have no code in the pointer word (pc) and no path may use them: still a violation. It can only happen together with a rise.
    reg xin; always @* begin xin = d8[2] == L; if (rw8) begin xin = 1'b0; for (i = 3; i < 22; i = i + 1) xin = xin | (ln8[i + 2] & d8[i] == R); end end
    always @(posedge clk) begin xo9 <= xin; xo10 <= xo9; xo11 <= xo10; s10 <= s9; fus <= s10; k10 <= row9[5:3]; fuk <= k10; end
    wire xo = xo11;
    wire up = in11 & ~h11 & ~eq11 & ~lt11 & ~sa11;
    assign fup = v11 & up & ~xo, frw = rw11;
    wire bad = sa11 | (in11 ? (h11 ? ~eq11 | kn11 : lt11 | (up & xo)) :
               h11 ? (lt11 | (eq11 & (lw11 ? zz11 : ~zz11))) :
                     (lt11 | (eq11 & rw11 & or11)));
    always @(posedge clk) viol <= clrv ? 4'd0 : viol | ({4{v11 & bad}} & {h11 & rw11, h11 & lw11, ~h11 & rw11, ~h11 & lw11});
    reg [23:0] sb8;
    reg crw; always @* begin crw = 0; for (i = 5; i < 24; i = i + 1) crw = crw | (ln8[i] & wm8[i][7]); end       // slow pass: bit 7 of the last lane
    generate for (g = 0; g < 24; g = g + 1) begin : DD
        assign wkd[g] = {wk[g][6:5], ddl[4] ? {g == 23 ? crw : wm8[g][7], wm8[g][6], a08 ? wm8[g][5:3] : {wm8[g][N], d8[g]}} : wk[g][4:0]};
        always @(posedge clk) sb8[g] <= (&b7[g][N-1:0]) | (&ad7[g]);
        if (g < 12) assign mbad[g] = i8x[g / 2] ? sb8[g + 12] : sb8[g];
    end endgenerate
endmodule
