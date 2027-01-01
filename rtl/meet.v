// Join tournament. f: forward plus backward cost of 12 lanes, contiguous runs of lanes. A key belongs to the gap AFTER its lane.
// Order between two columns of equal cost: the largest merge row in the gaps between them, the right-most gap on equal rows; its low bit = right one wins.
// The minimum cost needs no keys, so costs run one stage ahead: each stage registers "right is smaller" / "equal" and the
// lane, direction and keys of the same node follow one cycle later.
// Input: 16 consecutive ops (slab 0 low, 0 high, 1 low, ...). Last op sampled at edge n: done after n+5, ks/kl/kd after n+6 for ONE cycle.
// imp: ks/kl/kd changed at the last edge (a new running best), so a trace may start on them; the last imp of a join is the final winner.
// No reset port: v must be low for six cycles after power-up.
// Costs are split at bit 6: high minimum registered, low part selected after the register.
// fb: a half of this column is saturated; bad, low: valid with done: the winner, or a column of equal cost, is saturated; low bits of its cost.
module meet(input clk, input rst, input v, input hi, input [2:0] s, input [4:0] w,
            input [143:0] f, input [11:0] fb, input [23:0] d, input [83:0] k,
            input u9, input go_lo, go_hi,                          // open backward gaps behind the lanes of the lower and upper op of a slab, valid with u9
            input pa, input [7:0] jp, input [1:0] jd,              // a pre-trace is alive: its join column and direction
            input sel, ldc,                                        // candidate: choose, keep its cost for the next join. It is not moved when the seam is removed: the join compares its winner with the column that was really traced
            output reg cv, output reg [7:0] cp, output reg [1:0] cd, output reg mis,     // candidate; mis: the pre-trace is wrong, ks/kl/kd is the best column so far
            output reg done, output reg bad, output reg [3:0] low, output reg sure, output reg imp, output [2:0] ks, output [4:0] kl, output [1:0] kd);
    // synopsys sync_set_reset "rst"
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
    wire [11:0] c1 [0:5]; wire [5:0] v1; wire [23:0] n2 [0:5]; wire [5:0] o2, b1;
    localparam T = 6;                                     // low bits of a cost
    generate for (i = 0; i < 6; i = i + 1) begin : P
        localparam [4:0] L = 2*i;
        wire [4:0] base = hi ? L + 5'd12 : L;
        reg ba, bb; reg va, vb, vc, hl, he, ll, le, vq, kc, odd, ltk, eqk;      // va, vb: set one cycle before the costs
        wire [11:0] ca = f[24*i +: 12], cb = f[24*i+12 +: 12]; reg [11:T] ch; reg [T-1:0] xa, xb;
        reg [1:0] da, db, dc, dd, dir;
        reg [6:0] kd_, ke, pre, suf, all; wire [6:0] ka = k[14*i +: 7], kb = k[14*i+7 +: 7];   // keys: one cycle after the costs
        wire l = vb & (cb[11:T] < ca[11:T]), lt = hl | (he & ll), eq = he & le, rt = ltk | (eqk & kd_[0]);
        wire [6:0] both = kc ? ke : kd_;
        always @(posedge clk) begin
            ba <= fb[2*i]; bb <= fb[2*i+1]; va <= w > base; vb <= w > (base + 5'd1);
            vc <= vb; ltk <= lt; eqk <= eq; da <= d[4*i +: 2]; db <= d[4*i+2 +: 2];
            ch <= l ? cb[11:T] : ca[11:T]; hl <= l; he <= vb & (cb[11:T] == ca[11:T]); xa <= ca[T-1:0]; xb <= cb[T-1:0]; ll <= cb[T-1:0] < ca[T-1:0]; le <= cb[T-1:0] == ca[T-1:0]; vq <= va;
            kc <= vc & (kb[6:1] >= ka[6:1]); kd_ <= ka; ke <= kb; dc <= da; dd <= db;
            odd <= rt; dir <= rt ? dd : dc; pre <= kd_; suf <= rt ? ke : both; all <= both;
        end
        assign b1[i] = lt ? bb : ba | (eq & bb); assign c1[i] = {ch, lt ? xb : xa}; assign v1[i] = vq; assign n2[i] = {dir, odd, pre, suf, all}; assign o2[i] = odd;
    end endgenerate

    // ---- 2: quad costs; 3: quad keys
    wire [11:0] c2 [0:2]; wire [2:0] v2, v3; wire [2:0] b2n; wire [23:0] n3 [0:2]; wire [1:0] l3 [0:2];
    generate for (i = 0; i < 3; i = i + 1) begin : Q
        reg [11:T] ch; reg [T-1:0] xa, xb; reg ba, bb; reg hl, he, ll, le, vq, vr, vr2, vs, vs2, ltk, eqk; reg [23:0] n; reg [1:0] ln;
        wire [11:0] a = c1[2*i], b = c1[2*i+1];
        wire l = v1[2*i+1] & (b[11:T] < a[11:T]), lt = hl | (he & ll), eq = he & le;
        wire [24:0] j = kj(ltk, eqk, vr2, n2[2*i], n2[2*i+1]);
        always @(posedge clk) begin
            ba <= b1[2*i]; bb <= b1[2*i+1]; ch <= l ? b[11:T] : a[11:T]; hl <= l; he <= v1[2*i+1] & (b[11:T] == a[11:T]); xa <= a[T-1:0]; xb <= b[T-1:0]; ll <= b[T-1:0] < a[T-1:0]; le <= b[T-1:0] == a[T-1:0]; vq <= v1[2*i]; vr <= v1[2*i+1];
            n <= j[23:0]; ln <= {j[24], j[24] ? o2[2*i+1] : o2[2*i]}; vs <= vq; vs2 <= vs; vr2 <= vr; ltk <= lt; eqk <= eq;
        end
        assign b2n[i] = lt ? bb : ba | (eq & bb); assign c2[i] = {ch, lt ? xb : xa}; assign v2[i] = vq; assign v3[i] = vs2; assign n3[i] = n; assign l3[i] = ln;
    end endgenerate

    // ---- 3: lanes 0..7 and 8..11; 4: keys of them, cost of all 12; 5: keys of all 12
    reg [11:T] h3, h4; reg [T-1:0] x3, y3, x4, y4; reg [11:0] c3b; reg hl3, he3, ll3, le3, hl4, he4, ll4, le4, v3a, v3b, v4a, v4b, v5, v4bk, v5p, lt3k, eq3k, lt4k, eq4k;
    reg [23:0] n4a, n4b, n5; reg [2:0] l4a; reg [1:0] l4b; reg [3:0] l5;
    wire lt3 = hl3 | (he3 & ll3), eq3 = he3 & le3, lt4 = hl4 | (he4 & ll4), eq4 = he4 & le4;
    wire lt5, eq5; reg b3a, b3b, b3c, b4a, b4b, b5a, b5b; wire b3 = lt3 ? b3b : b3a | (eq3 & b3b), b4 = lt4 ? b4b : b4a | (eq4 & b4b), b5 = lt5 ? b5b : b5a | (eq5 & b5b);
    wire [11:0] a2 = c2[0], b2 = c2[1], c3a = {h3, lt3 ? y3 : x3}, c4 = {h4, lt4 ? y4 : x4};
    wire la = v2[1] & (b2[11:T] < a2[11:T]), lb = v3b & (c3b[11:T] < c3a[11:T]);
    wire [24:0] ja = kj(lt3k, eq3k, v3[1], n3[0], n3[1]), jb = kj(lt4k, eq4k, v4bk, n4a, n4b);
    always @(posedge clk) begin
        h3 <= la ? b2[11:T] : a2[11:T]; hl3 <= la; he3 <= v2[1] & (b2[11:T] == a2[11:T]); x3 <= a2[T-1:0]; y3 <= b2[T-1:0]; ll3 <= b2[T-1:0] < a2[T-1:0]; le3 <= b2[T-1:0] == a2[T-1:0]; v3a <= v2[0]; c3b <= c2[2]; v3b <= v2[2];
        h4 <= lb ? c3b[11:T] : c3a[11:T]; hl4 <= lb; he4 <= v3b & (c3b[11:T] == c3a[11:T]); x4 <= c3a[T-1:0]; y4 <= c3b[T-1:0]; ll4 <= c3b[T-1:0] < c3a[T-1:0]; le4 <= c3b[T-1:0] == c3a[T-1:0]; v4a <= v3a; v4b <= v3b;
        n4a <= ja[23:0]; l4a <= {ja[24], ja[24] ? l3[1] : l3[0]}; n4b <= n3[2]; l4b <= l3[2];
        n5 <= jb[23:0]; l5 <= jb[24] ? {2'b10, l4b} : {1'b0, l4a}; v5p <= v4a; v5 <= v5p; v4bk <= v4b; lt3k <= lt3; eq3k <= eq3; lt4k <= lt4; eq4k <= eq4;
    end

    // ---- 5: running cost; 6: running lane and key since the winner
    reg [5:0] vp; reg [3:0] q4, q5, q6; reg lt5k, eq5k;                      // op index at stages 4, 5
    reg [11:T] hr; reg [T-1:0] xr, yr; reg hl5, he5, ll5, le5;
    assign lt5 = hl5 | (he5 & ll5), eq5 = he5 & le5; wire [T-1:0] cl = lt5 ? yr : xr;
    reg [2:0] rs; reg [4:0] rl; reg [1:0] rd; reg [6:0] rk;
    wire lc = (q4 == 4'd0) | (v4a & (c4[11:T] < hr));
    wire [6:0] xk = n5[21] ? mx(rk, n5[20:14]) : rk;
    wire tk = lt5k | (eq5k & xk[0]);
    // ---- candidate for the pre-trace of the next pass: the best column whose backward path has not met that of the winner.
    // W: winner so far (rs, rl, rd, cost cw). gs: an open gap was seen since W. {cp, cd, cc}: best one left of W and apart from it; {ep, ed, ec}: the same on the right.
    // A new winner that is apart from the old one makes the old one the best on its left; if not, the left one stays apart, and nothing right of the old winner is apart.
    // A bad candidate only costs time, so the rule may be coarse: gaps count per op, those of the own op do not.
    reg  [11:T] c5h; reg [11:0] c6, cw, cc, ec, ct; reg ev, l6, le, ld; reg [7:0] ep; reg [1:0] ed; reg chp; reg [3:0] cop;
    reg  gs, g0, g1, g2, g3, gh; reg u10; wire [4:0] nl = {1'b0, l5} + (q6[0] ? 5'd12 : 5'd0); wire ap = gs;
    reg  [3:0] q7; reg v7;
    // Everything below works one cycle after the winner loop: v7, q7, tkd, v5d, nld, nd, c7, g4, wo, seld are vp[5], q6, tk, v5, nl, n5[23:22], c6, g3, {rs, rl, rd}, sel one cycle later
    reg tkd, v5d, seld; reg [4:0] nld; reg [1:0] nd; reg g4; reg [11:0] c7; reg [9:0] wo;
    always @(posedge clk) begin tkd <= tk; v5d <= v5; seld <= sel; nld <= nl; nd <= n5[23:22]; g4 <= g3; c7 <= c6; wo <= {rs, rl, rd}; end
    wire rb = ev & (~cv | ec < cc);
    wire re = v7 & ~tkd & ap & v5d & (~ev | (ld ? l6 : le));               // cost below that of the right candidate: compared one cycle ahead with both values that it can have
    always @(posedge clk) begin b3a <= b2n[0]; b3b <= b2n[1]; b3c <= b2n[2]; b4a <= b3; b4b <= b3c; b5a <= b5; b5b <= b4; bad <= b5; low <= cl[3:0]; end
    // sure: the best sum so far is below 2047, so the winner (never larger) has no saturated half: the certificate cannot fail any more. hr belongs to the ops up to the one in q5.
    always @(posedge clk) if (ldc) sure <= 1'b0; else if (vp[4] & ~hr[11] & ~&hr[10:T]) sure <= 1'b1;
    always @(posedge clk) begin
        c5h <= c4[11:T]; c6 <= {c5h, yr}; l6 <= c6 < c7; le <= c6 < ec; ld <= re; chp <= {c5h, yr} < ct; cop <= {jp[7:5], jp[4:0] >= 5'd12};
        if (u9) begin g0 <= go_lo; gh <= go_hi; end u10 <= u9; g1 <= u10 ? g0 : gh; g2 <= g1; g3 <= g2;      // one op per cycle, in step with the winner
        if (ldc) ct <= cc;
        if (v7) begin
            gs <= ~tkd & (gs | g4);
            if (tkd) cw <= c7;
            if (tkd) ev <= 1'b0; else if (re) ev <= 1'b1;
        end
        if (re) begin ep <= {q7[3:1], nld}; ed <= nd; ec <= c7; end
        if (v7 & tkd) cv <= q7 != 4'd0 & (ap | cv); else if (seld) cv <= cv | ev;
        if (v7 & tkd & ap) begin {cp, cd} <= wo; cc <= cw; end
        else if (seld & rb) begin cp <= ep; cd <= ed; cc <= ec; end
        // the candidate {cp, cd} is known from reset on: bt decodes it beside the winner, also before the first pre-trace
        if (rst) begin gs <= 1'b0; ev <= 1'b0; cv <= 1'b0; cp <= 8'd0; cd <= 2'd0; end
        v7 <= ~rst & vp[5]; q7 <= q6; mis <= v7 & pa & ~imp & q7 == cop & {rs, rl, rd} != {jp, jd};         // the op of the pre-traced column has passed and it is not the best one
    end
    always @(posedge clk) begin
        vp <= {vp[4:0], v} & {6{~rst}}; imp <= vp[5] & tk & (~pa | chp | q6 > cop); q4 <= (vp[2] & vp[3]) ? q4 + 4'd1 : 4'd0; q5 <= q4; q6 <= q5; lt5k <= lt5; eq5k <= eq5; done <= vp[4] & (&q5);
        if (lc) hr <= c4[11:T]; hl5 <= lc; he5 <= v4a & (c4[11:T] == hr); xr <= cl; yr <= c4[T-1:0]; ll5 <= c4[T-1:0] < cl; le5 <= c4[T-1:0] == cl;
        if (tk & vp[5]) begin rs <= q6[3:1]; rl <= nl; rd <= n5[23:22]; end                  // stays valid after the join: a late trace starts from it
        rk <= tk ? n5[13:7] : v5 ? mx(rk, n5[6:0]) : rk;
    end
    assign ks = rs; assign kl = rl; assign kd = rd;
endmodule
