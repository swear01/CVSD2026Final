// old T: 128 x 7 flops, push-2 / rotate-1 per 8-row group (SCE.v:1339), reads of T[0], T[1], T[124..127]
module t_old(input clk, input rq_s_i, input [15:0] tupR_i, input [15:0] rotR_i, input [6:0] tnew_i, input [6:0] tnewB_i,
             output [6:0] o0, o1, o124, o125, o126, o127);
    reg rq_s; reg [15:0] tupR, rotR; reg [6:0] tnew, tnewB;   // flops in the real design
    always @(posedge clk) begin rq_s <= rq_s_i; tupR <= tupR_i; rotR <= rotR_i; tnew <= tnew_i; tnewB <= tnewB_i; end
    reg [6:0] T [0:127];
    integer j0;
    always @(posedge clk) begin
        for (j0 = 0; j0 < 128; j0 = j0 + 1)
            if (tupR[j0 / 8])      T[j0] <= (j0 == 0) ? tnewB : (j0 == 1) ? tnew : T[(j0 + 126) % 128];
            else if (rotR[j0 / 8]) T[j0] <= T[(j0 + 1) % 128];
        if (rq_s) begin T[0] <= 7'd0; T[1] <= 7'd0; end
    end
    assign o0 = T[0]; assign o1 = T[1]; assign o124 = T[124]; assign o125 = T[125]; assign o126 = T[126]; assign o127 = T[127];
endmodule
