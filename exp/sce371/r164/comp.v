module comp(input i_clk, input [31:0] pqr_d, input [31:0] pqo_d, input [4:0] qs1, input [1:0] te1, input [5:0] bl,
            output reg [35:0] cB0f, output reg [5:0] cS0R, cS0L, cX0R, cX0L, cS1R, cS2R, output s0R, output s0L);
    reg [31:0] pqr, pqo; reg [3:0] ro; reg [7:0] ks; reg en3, en2, en1; integer pe;
`ifdef OVS
    reg [31:0] rks;
`endif
    reg [3:0] roo; reg [3:0] rob [0:3];
    always @(posedge i_clk) begin pqr <= pqr_d; pqo <= pqo_d;
        for (pe = 0; pe < 4; pe = pe + 1) begin ro[pe] <= (qs1[1:0] == pe[1:0] - 2'd1); end
        for (pe = 0; pe < 8; pe = pe + 1) begin ks[pe] <= (qs1[4:2] == pe); end
`ifdef OVS
        for (pe = 0; pe < 32; pe = pe + 1) rks[pe] <= (qs1[1:0] == pe[4:3] - 2'd1) && (qs1[4:2] == pe[2:0]);
`endif
        for (pe = 0; pe < 4; pe = pe + 1) begin roo[pe] <= (qs1[1:0] == pe[1:0] - 2'd1); rob[0][pe] <= (qs1[1:0] == pe[1:0] - 2'd1); rob[1][pe] <= (qs1[1:0] == pe[1:0] - 2'd1); rob[2][pe] <= (qs1[1:0] == pe[1:0] - 2'd1); rob[3][pe] <= (qs1[1:0] == pe[1:0] - 2'd1); end
        en3 <= te1 == 2'd3; en2 <= te1[1]; en1 <= te1 != 2'd0; end
    function [1:0] pdec; input [2:0] c; input ps;
        pdec = ps ? {~(c[0] | (c[2] & ~c[1])), (~c[1] & c[0])} : {(~c[1] & ~c[0]), ~((~c[1] & ~c[0]) | ~c[2])}; endfunction
    reg [5:0] rLj [0:3], rRj [0:3]; reg [7:0] by, rb; reg [3:0] ovb; reg ovj; reg [2:0] cd;
    reg [5:0] P2, P1, P0; reg [5:0] nB0 [0:5]; reg [5:0] nS0L, nS0R, nX0L, nX0R, nS1R, nS2R;
    wire [3:0] enj = {en3, en2, en1, 1'b1}; integer cb, cj, cx, cl, cp;
    always @* begin
        for (cb = 0; cb < 4; cb = cb + 1) ovb[cb] = |(ks & pqo[8*cb +: 8]);
        for (cj = 0; cj < 4; cj = cj + 1) begin
            by = 8'd0; ovj = 1'b0; rb = 8'd0;
            for (cx = 0; cx < 4; cx = cx + 1) begin
`ifdef ROD4
                by  = by  | ({8{rob[cj][cx]}} & pqr[8*((cj + cx) % 4) +: 8]);
`else
                by  = by  | ({8{ro[cx]}} & pqr[8*((cj + cx) % 4) +: 8]);
`endif
`ifdef OVS
                ovj = ovj | |(rks[8*cx +: 8] & pqo[8*((cj + cx) % 4) +: 8]);
`elsif OVR
                rb = rb | ({8{ro[cx]}} & pqo[8*((cj + cx) % 4) +: 8]);
`elsif ROD
                ovj = ovj | (roo[cx] & ovb[(cj + cx) % 4]);
`elsif ROD4
                ovj = ovj | (roo[cx] & ovb[(cj + cx) % 4]);
`else
                ovj = ovj | (ro[cx] & ovb[(cj + cx) % 4]);
`endif
            end
`ifdef OVR
            ovj = |(ks & rb);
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
            P2 = 6'd0; P2[cp] = !rLj[3][cp] && !rRj[3][cp];
            if (cp > 0) P2[cp - 1] = rLj[3][cp];
            if (cp < 5) P2[cp + 1] = rRj[3][cp];
            P1 = (P2 & ~rLj[2] & ~rRj[2]) | ((P2 & rLj[2]) >> 1) | ((P2 & rRj[2]) << 1);
            P0 = (P1 & ~rLj[1] & ~rRj[1]) | ((P1 & rLj[1]) >> 1) | ((P1 & rRj[1]) << 1);
            nX0L[cp]  = P0[0] && rLj[0][0];  nX0R[cp]  = P0[5] && rRj[0][5];
            nS2R[cp]  = |(P2 & rRj[2]);      nS1R[cp] = |(P1 & rRj[1]);
            nB0[cp]   = (P0 & ~rLj[0] & ~rRj[0]) | ((P0 & rLj[0]) >> 1) | ((P0 & rRj[0]) << 1);
            nS0L[cp]  = |(P0 & rLj[0]);        nS0R[cp] = |(P0 & rRj[0]);
        end
    end
    always @(posedge i_clk) begin
        cB0f <= {nB0[5], nB0[4], nB0[3], nB0[2], nB0[1], nB0[0]};
        cS0R <= nS0R; cS0L <= nS0L; cX0R <= nX0R; cX0L <= nX0L; cS1R <= nS1R; cS2R <= nS2R;
    end
`ifdef S0R3
    wire [5:0] a3 = {1'b0, rRj[3][3], !(rLj[3][3] || rRj[3][3]), rLj[3][3], 2'b0};
    wire [5:0] a2 = (a3 & ~rLj[2] & ~rRj[2]) | ((a3 & rLj[2]) >> 1) | ((a3 & rRj[2]) << 1);
    wire [5:0] t1 = (~rLj[1] & ~rRj[1] & rRj[0]) | (rLj[1] & (rRj[0] << 1)) | (rRj[1] & (rRj[0] >> 1));
    reg  [5:1] a2q, t1q;
    always @(posedge i_clk) begin a2q <= a2[5:1]; t1q <= t1[5:1]; end
    wire s0r3 = |(a2q & t1q);
    assign s0L = |(bl & cS0L), s0R = |(bl & {cS0R[5:4], s0r3, cS0R[2:0]});
`else
    assign s0L = |(bl & cS0L), s0R = |(bl & cS0R);
`endif
endmodule
