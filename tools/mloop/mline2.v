// Narrow-mode M line, 3-cycle row slot (L = 2: row i chunk n+1 issued at t+1 is usable by row i+1 chunk n at t+3).
// Stored value per cell: mn = min(P[j], P[j-1] + dL, P[j+1] + dR) (pre-CU); next row: P = mn + CU, so the costs that
// enter the loop are precomputed outside it: cU[j] = CUp[j], cL[j] = CUp[j-1] + dL[j], cR[j] = CUp[j+1] + dR[j]
// (CUp = CU of the row above, dL/dR = |U-L| / |U-R| of this row). Lane l holds column c with c mod 24 = l
// (one address per image bank); each lane keeps the last 3 chunk results (H) plus a full-width tap T (8-chunk ML, its
// own pipeline). Each operand picks one of 4 sources by a registered one-hot select: U from lane l, L from lane l-1,
// R from lane l+1 (lane 0 / 23 wrap to 23 / 0 with their own selects, the cross-chunk dependency).
// Stage A: three adds. Stage B: 3-way min, ties U, L, R, masked by column-0 / last-column flags; mn -> H[wsel].
module mline2 #(parameter W = 15) (
    input              clk,
    input  [24*10-1:0] cU_i, cL_i, cR_i,   // precomputed costs (<= 2 * 510 + 510, 10 b is enough for CU + d <= 765... use 10)
    input  [24*4-1:0]  sU_i, sL_i, sR_i,   // one-hot operand selects {T, H2, H1, H0}
    input  [24*W-1:0]  T_i,                // full-width tap
    input  [24*11-1:0] dLU_i, dRU_i, dRL_i, // cL - cU, cR - cU, cR - cL (signed, precomputed outside the loop)
    input  [23:0]      aL_i, aR_i,         // L / R allowed (column != 0 / != w-1)
    input  [2:0]       wsel_i,             // history entry written by stage B (one-hot)
    input              v_i,
    input  [24*8-1:0]  cu_i,               // this row's CU (adds back M = mn + CU for the checkpoint compare / argmin)
    output reg [24*W-1:0] m_o,
    output reg [47:0]  dir_o
);
    reg [24*10-1:0] cU, cL, cR; reg [24*4-1:0] sU, sL, sR; reg [24*W-1:0] T; reg [23:0] aL, aR; reg [2:0] ws; reg v;
    reg [24*8-1:0] cu, cuA; reg [24*11-1:0] dLU, dRU, dRL;
    always @(posedge clk) begin cU <= cU_i; cL <= cL_i; cR <= cR_i; sU <= sU_i; sL <= sL_i; sR <= sR_i; T <= T_i;
        aL <= aL_i; aR <= aR_i; ws <= wsel_i; v <= v_i; cu <= cu_i; dLU <= dLU_i; dRU <= dRU_i; dRL <= dRL_i; end

    reg [W-1:0] H [0:2][0:23];
    function [W-1:0] pick; input [3:0] s; input [W-1:0] h0, h1, h2, t;
        pick = ({W{s[0]}} & h0) | ({W{s[1]}} & h1) | ({W{s[2]}} & h2) | ({W{s[3]}} & t); endfunction

    // stage A: sums (the value) and the three compare signs, each as one 3-operand add: pL - pU + (cL - cU) < 0
    reg [W-1:0] xU [0:23], xL [0:23], xR [0:23]; reg [23:0] ltlA, lruA, lrlA; reg vA; reg [2:0] wsA;
    reg [W-1:0] pU, pL, pR; reg signed [W+1:0] e1, e2, e3;
    integer l, lm, lp;
    always @(posedge clk) begin
        for (l = 0; l < 24; l = l + 1) begin
            lm = (l + 23) % 24; lp = (l + 1) % 24;
            pU = pick(sU[4*l +: 4], H[0][l],  H[1][l],  H[2][l],  T[W*l  +: W]);
            pL = pick(sL[4*l +: 4], H[0][lm], H[1][lm], H[2][lm], T[W*lm +: W]);
            pR = pick(sR[4*l +: 4], H[0][lp], H[1][lp], H[2][lp], T[W*lp +: W]);
            xU[l] <= pU + cU[10*l +: 10];
            xL[l] <= pL + cL[10*l +: 10];
            xR[l] <= pR + cR[10*l +: 10];
            e1 = $signed({2'b0, pL}) - $signed({2'b0, pU}) + $signed(dLU[11*l +: 11]);
            e2 = $signed({2'b0, pR}) - $signed({2'b0, pU}) + $signed(dRU[11*l +: 11]);
            e3 = $signed({2'b0, pR}) - $signed({2'b0, pL}) + $signed(dRL[11*l +: 11]);
            ltlA[l] <= aL[l] && e1[W+1];
            lruA[l] <= aR[l] && e2[W+1];
            lrlA[l] <= aR[l] && e3[W+1];
        end
        vA <= v; wsA <= ws; cuA <= cu;
    end
    // stage B
    reg [W-1:0] bC [0:23]; reg [24*8-1:0] cuC;
    reg ltl, lru, lrl, ltr; reg [W-1:0] b;
    always @(posedge clk) begin
        for (l = 0; l < 24; l = l + 1) begin
            ltl = ltlA[l]; lru = lruA[l]; lrl = lrlA[l];
            ltr = ltl ? lrl : lru;
            b = ltr ? xR[l] : ltl ? xL[l] : xU[l];
            if (vA) begin
                if (wsA[0]) H[0][l] <= b;
                if (wsA[1]) H[1][l] <= b;
                if (wsA[2]) H[2][l] <= b;
            end
            dir_o[2*l +: 2] <= ltr ? 2'd2 : ltl ? 2'd1 : 2'd0;
            bC[l] <= b;
        end
        cuC <= cuA;
    end
    // stage C (outside the loop): M = mn + CU for the checkpoint compare / argmin
    always @(posedge clk) for (l = 0; l < 24; l = l + 1) m_o[W*l +: W] <= bC[l] + cuC[8*l +: 8];
endmodule
