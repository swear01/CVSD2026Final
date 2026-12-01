// SCE340: one generic DP lane of SCE_bcorrect6h.v (sha256 3ddf4e1e, lines 1545-1557, 659-665, 720-735), lane j in 2..22
// combinational stage modules (reference behaviour) + registered wrapper
module absd_rtl (input [7:0] a, input [7:0] b, output [8:0] y);   // y = {sign, |a-b| - sign} = sgx(a - b)
    wire [8:0] d = {1'b0, a} - {1'b0, b};
    assign y = {d[8], d[7:0] ^ {8{d[8]}}};
endmodule
module s1_rtl (input [14:0] mL, input [14:0] mR, input [7:0] qdl, input qls, input [7:0] qdr, input qrs, input [7:0] qcu, input qcs,
               output [14:0] sL, output [14:0] sR, output [7:0] cu);
    assign sL = mL + {7'd0, qdl} + {14'd0, qls};
    assign sR = mR + {7'd0, qdr} + {14'd0, qrs};
    assign cu = qcu + {7'd0, qcs};
endmodule
module s2_rtl (input [14:0] sU, input [14:0] sL, input [14:0] sR, input [7:0] cu, input sUm9, input sUp9, input aR,
               output [5:0] W, output [9:0] lU, output [9:0] lL, output [9:0] lR, output ltl, output ltr);
    assign W  = sU[14:9];
    assign lU = {1'b0, sU[8:0]} + {2'd0, cu};
    assign lL = ({1'b0, sL[8:0]} + {2'd0, cu}) | {sL[9] ^ sUm9, 9'd0};
    assign lR = ({1'b0, sR[8:0]} + {2'd0, cu}) | {sR[9] ^ sUp9, 9'd0};
    wire lru = aR && (sR < sU);
    wire lrl = aR && (sR < sL);
    assign ltl = sL < sU;
    assign ltr = lru && lrl;
endmodule
module s3_rtl (input [5:0] Wl, input [5:0] W, input [5:0] Wr, input [9:0] lU, input [9:0] lL, input [9:0] lR, input ltlr, input ltrr, input pad,
               output [14:0] bs2, output [1:0] dir);
    wire [15:0] m = ltrr ? {Wr, lR} : ltlr ? {Wl, lL} : {W, lU};
    assign bs2 = {m[15:10] + {5'd0, m[9]}, m[8:0]} | {15{pad}};
    assign dir = pad ? 2'd0 : ltrr ? 2'd2 : ltlr ? 2'd1 : 2'd0;
endmodule
