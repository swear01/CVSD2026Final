// r23 clean-sheet DP kernel (24 lanes, one 24-column chunk per cycle), written from scratch for the K1 area test.
// Pipeline (issue cycle t0): inputs -> S0 regs (t0+1: prv U read, M tap read, abs diffs) -> S1 regs (t0+2: three sums)
//                            -> S2 regs (t0+3: 3-way min, ties U, L, R, push) -> ML0 / dir_o (visible t0+4).
// Row i chunk k needs M(i-1) chunk k (lanes), chunk k+1 lane 0 (R of lane 23) and chunk k-1 lane 23 (carry register).
// M(i-1) lives in a ring of 8 latch slots (slot = push number mod 8, one TLATNCAX2 ICG per slot): chunk k of the row above
// was pushed nC-1-F pushes ago (F = chunks in flight), so the registered one-hot tap slot is pc + s2v + s0v + s1v - nC.
// prv (pixels of the row above) is a latch file of 8 slots by chunk index, written from pxr2 one cycle after S0.
// Row 0 only fills prv (z_i/r0_i): row 1 reads the zero M row by an all-zero tap. Inputs supply the wrapped halo bytes.
module dpk (
    input          clk,
    input          start_i,                 // pass start: pc = 0
    input          v_i, f_i, l_i,           // chunk valid / first chunk of the row (k = 0) / last chunk (k = nC - 1)
    input          r0_i,                    // row 0 (fills prv, no output)
    input          z_i,                     // row 1 (previous M row is all zero)
    input  [2:0]   k_i,                     // chunk index
    input  [3:0]   nC_i,                    // chunks per row, 7 or 8 (static for a pass)
    input  [4:0]   lastl_i,                 // lane of the last column in the last chunk
    input  [191:0] px_i,                    // 24 pixels of the chunk (pad lanes zero)
    input  [7:0]   cl_i, cr_i, p0_i,        // pixel left of lane 0 (wrapped), right of lane 23, pixel 0 of the row
    output reg         vo_o,
    output [359:0] m_o,                     // M(i, 24k + l), 15 b per lane
    output [47:0]  dir_o                    // per lane 0 = U, 1 = L, 2 = R
);
    // ---------------------------------------------------------------- issue cycle: registered inputs (S0)
    reg v0, f0, l0, r00; reg [7:0] ksel0; reg [23:0] rpz0;
    reg [191:0] pxr; reg [7:0] clr, crr, p0r;
    reg [55:0] tpP;
    reg v1, f1, l1, r01; reg v2, f2, l2, r02;
    reg [2:0] pc;
    wire [2:0] slot = pc + {2'd0, v2} + {2'd0, v0} + {2'd0, v1} - nC_i[2:0];      // slot of the chunk k of the row above
    integer i;
    always @(posedge clk) begin
        v0 <= v_i; f0 <= f_i; l0 <= l_i; r00 <= r0_i;
        for (i = 0; i < 8; i = i + 1) ksel0[i] <= (k_i == i);
        for (i = 0; i < 24; i = i + 1) rpz0[i] <= l_i && (lastl_i == i);
        pxr <= px_i; clr <= cl_i; crr <= cr_i; p0r <= p0_i;
        for (i = 0; i < 7; i = i + 1) begin: tp
            tpP[8*i +: 8] <= z_i ? 8'd0 : (i == 6) ? (8'd1 << (slot + 3'd1)) : (8'd1 << slot);
        end
    end

    // ---------------------------------------------------------------- prv latch file (8 slots x 24 x 8 b)
    reg  [191:0] pxr2;
    wire [8*192-1:0] PRV;
    genvar s;
    generate for (s = 0; s < 8; s = s + 1) begin: g_prv
        wire gc; reg [191:0] la;
        TLATNCAX2 u_cg (.ECK(gc), .E(v0 && ksel0[s]), .CK(clk));
        always @* if (gc) la = pxr2;
        assign PRV[192*s +: 192] = la;
    end endgenerate
    reg [191:0] pw;
    always @* begin pw = 192'd0; for (i = 0; i < 8; i = i + 1) pw = pw | ({192{ksel0[i]}} & PRV[192*i +: 192]); end

    // ---------------------------------------------------------------- M latch ring (8 slots x 24 x 15 b)
    reg  [359:0] ML0;
    wire [8*360-1:0] FL;
    wire [7:0] enm = {8{v2}} & (8'd1 << pc);
    generate for (s = 0; s < 8; s = s + 1) begin: g_ml
        wire gc; reg [359:0] la;
        TLATNCAX2 u_cg (.ECK(gc), .E(enm[s]), .CK(clk));
        always @* if (gc) la = ML0;
        assign FL[360*s +: 360] = la;
    end endgenerate
    reg [14:0] mwn [0:24];
    integer e, l;
    always @* begin
        for (l = 0; l < 25; l = l + 1) mwn[l] = 15'd0;
        for (e = 0; e < 8; e = e + 1) begin
            for (l = 0; l < 24; l = l + 1) mwn[l] = mwn[l] | ({15{tpP[8*(l / 4) + e]}} & FL[360*e + 15*l +: 15]);
            mwn[24] = mwn[24] | ({15{tpP[48 + e]}} & FL[360*e +: 15]);
        end
    end

    // ---------------------------------------------------------------- S0 comb: neighbours + abs diffs
    function [7:0] absd; input [7:0] a, b; reg [8:0] d; begin d = {1'b0, a} - {1'b0, b}; absd = (d[7:0] ^ {8{d[8]}}) + {7'd0, d[8]}; end endfunction
    reg [7:0] pL, pR;
    reg [7:0] cu1 [0:23], dl1 [0:23], dr1 [0:23]; reg [14:0] mwr [0:24]; reg [23:0] rpz1;
    reg [14:0] cm23;
    always @(posedge clk) begin
        for (l = 0; l < 24; l = l + 1) begin
            pL = (l == 0) ? clr : pxr[8*(l-1) +: 8];
            pR = rpz0[l] ? p0r : (l == 23) ? crr : pxr[8*(l+1) +: 8];
            cu1[l] <= absd(pR, pL);
            dl1[l] <= absd(pw[8*l +: 8], pL);
            dr1[l] <= absd(pw[8*l +: 8], pR);
        end
        for (l = 0; l < 25; l = l + 1) mwr[l] <= mwn[l];
        pxr2 <= pxr; rpz1 <= rpz0;
        v1 <= v0; f1 <= f0; l1 <= l0; r01 <= r00;
        cm23 <= mwr[23];
    end

    // ---------------------------------------------------------------- S1 comb: sums
    reg [14:0] xU [0:23], xL [0:23], xR [0:23]; reg [23:0] rpz2;
    reg [14:0] pm;
    always @(posedge clk) begin
        for (l = 0; l < 24; l = l + 1) begin
            pm = (l == 0) ? cm23 : mwr[l-1];
            xU[l] <= mwr[l] + {7'd0, cu1[l]};
            xL[l] <= pm + {7'd0, cu1[l]} + {7'd0, dl1[l]};
            xR[l] <= mwr[l+1] + {7'd0, cu1[l]} + {7'd0, dr1[l]};
        end
        rpz2 <= rpz1; v2 <= v1; f2 <= f1; l2 <= l1; r02 <= r01;
    end

    // ---------------------------------------------------------------- S2 comb: min (ties U, L, R), push
    reg [14:0] b; reg ltl, lru, lrl, ltr, aL, aR; reg [1:0] dd;
    reg [47:0] dirr;
    always @(posedge clk) begin
        for (l = 0; l < 24; l = l + 1) begin
            aL = (l != 0) || !f2; aR = !rpz2[l];
            ltl = aL && (xL[l] < xU[l]);
            lru = aR && (xR[l] < xU[l]);
            lrl = aR && (xR[l] < xL[l]);
            ltr = ltl ? lrl : lru;
            b = ltr ? xR[l] : ltl ? xL[l] : xU[l];
            ML0[15*l +: 15] <= b;
            dirr[2*l +: 2] <= ltr ? 2'd2 : ltl ? 2'd1 : 2'd0;
        end
        vo_o <= v2 && !r02;
        if (start_i) pc <= 3'd0; else if (v2) pc <= pc + 3'd1;
    end
    assign m_o = ML0;
    assign dir_o = dirr;
endmodule
