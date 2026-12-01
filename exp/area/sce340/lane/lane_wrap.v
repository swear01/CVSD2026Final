// registered wrapper: one lane, every stage between flops (as in bc6h)
module lane_wrap (input clk, input [7:0] iL, iU, iR, input [14:0] imL, imU, imR, input isUm9, isUp9, iaR, input [5:0] iWl, iWr, input ipad,
                  output reg [14:0] obs2, output reg [1:0] odir, output reg [5:0] oW);
    reg [7:0] L, U, R; reg [14:0] mL, mU, mR; reg sUm9, sUp9, aR; reg [5:0] Wl, Wr; reg pad;
    always @(posedge clk) begin L <= iL; U <= iU; R <= iR; mL <= imL; mU <= imU; mR <= imR; sUm9 <= isUm9; sUp9 <= isUp9; aR <= iaR; Wl <= iWl; Wr <= iWr; pad <= ipad; end
    wire [8:0] dcu, ddl, ddr;
    `ABSD u_cu (.a(R), .b(L), .y(dcu));
    `ABSD u_dl (.a(U), .b(L), .y(ddl));
    `ABSD u_dr (.a(U), .b(R), .y(ddr));
    reg [8:0] qc, ql, qr; reg [14:0] mLq, mUq, mRq;
    always @(posedge clk) begin qc <= dcu; ql <= ddl; qr <= ddr; mLq <= mL; mUq <= mU; mRq <= mR; end
    wire [14:0] sL, sR; wire [7:0] cu;
    `S1 u_s1 (.mL(mLq), .mR(mRq), .qdl(ql[7:0]), .qls(ql[8]), .qdr(qr[7:0]), .qrs(qr[8]), .qcu(qc[7:0]), .qcs(qc[8]), .sL(sL), .sR(sR), .cu(cu));
    reg [14:0] sU_r, sL_r, sR_r; reg [7:0] cuA;
    always @(posedge clk) begin sU_r <= mUq; sL_r <= sL; sR_r <= sR; cuA <= cu; end
    wire [5:0] W; wire [9:0] lU, lL, lR; wire ltl, ltr;
    `S2 u_s2 (.sU(sU_r), .sL(sL_r), .sR(sR_r), .cu(cuA), .sUm9(sUm9), .sUp9(sUp9), .aR(aR), .W(W), .lU(lU), .lL(lL), .lR(lR), .ltl(ltl), .ltr(ltr));
    reg [5:0] W_r; reg [9:0] lU_r, lL_r, lR_r; reg ltlr, ltrr;
    always @(posedge clk) begin W_r <= W; lU_r <= lU; lL_r <= lL; lR_r <= lR; ltlr <= ltl; ltrr <= ltr; end
    wire [14:0] bs2; wire [1:0] dir;
    `S3 u_s3 (.Wl(Wl), .W(W_r), .Wr(Wr), .lU(lU_r), .lL(lL_r), .lR(lR_r), .ltlr(ltlr), .ltrr(ltrr), .pad(pad), .bs2(bs2), .dir(dir));
    always @(posedge clk) begin obs2 <= bs2; odir <= dir; oW <= W_r; end
endmodule
