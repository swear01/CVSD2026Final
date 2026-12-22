module oldpart(input [44:0] val,input [8:0] ix,input [5:0] dir,output reg [14:0] yvn,output reg [4:0] yin,output reg [1:0] ydn);
wire [14:0] w6[0:2];wire [2:0] w6i[0:2]; wire [1:0] w6d[0:2]; genvar g;for(g=0;g<3;g=g+1)begin assign w6[g]=val[15*g+:15]; assign w6i[g]=ix[3*g+:3];assign w6d[g]=dir[2*g+:2];end
wire [14:0] f6;reg [5:0] ysel;reg [2:0] yselh;integer q0; assign f6 = {12'd0, w6[2]<w6[1], w6[2]<w6[0], w6[1]<w6[0]};
always @* begin         ysel = 6'b0;
        ysel[0] = !(f6[0] || f6[1]);
        ysel[1] = f6[0] && !f6[2];
        ysel[2] = f6[1] && f6[2];
        yvn = 15'd0; yin = 5'd0; ydn = 2'd0;
        for (q0 = 0; q0 < 3; q0 = q0 + 1) if (ysel[q0]) begin yvn = yvn | w6[q0]; yin = yin | {q0[1:0],w6i[q0]}; ydn = ydn | w6d[q0]; end

end endmodule
module newpart(input [44:0] val,input [8:0] ix,input [5:0] dir,output reg [14:0] yvn,output reg [4:0] yin,output reg [1:0] ydn);
wire [14:0] w6[0:2];wire [2:0] w6i[0:2]; wire [1:0] w6d[0:2]; genvar g;for(g=0;g<3;g=g+1)begin assign w6[g]=val[15*g+:15]; assign w6i[g]=ix[3*g+:3];assign w6d[g]=dir[2*g+:2];end
wire [14:0] f6;reg [5:0] ysel;reg [2:0] yselh;integer q0; assign f6 = {12'd0, w6[2]<w6[1], w6[2]<w6[0], w6[1]<w6[0]};
always @* begin         ysel = 6'b0;
        ysel[0] = !(f6[0] || f6[1]);
        ysel[1] = f6[0] && !f6[2];
        ysel[2] = f6[1] && f6[2];
        yvn = 15'd0; yin = 5'd0; ydn = 2'd0;
        // SCE v6: the high bits of the minimum are the minimum of the high bits, so they wait for a 10-bit compare only
        yselh = {w6[2][14:5] < w6[0][14:5] && w6[2][14:5] < w6[1][14:5], w6[1][14:5] < w6[0][14:5] && !(w6[2][14:5] < w6[1][14:5]),
                 !(w6[1][14:5] < w6[0][14:5] || w6[2][14:5] < w6[0][14:5])};
        for (q0 = 0; q0 < 3; q0 = q0 + 1) begin
            if (yselh[q0]) yvn[14:5] = yvn[14:5] | w6[q0][14:5];
            if (ysel[q0]) begin yvn[4:0] = yvn[4:0] | w6[q0][4:0]; yin = yin | {q0[1:0],w6i[q0]}; ydn = ydn | w6d[q0]; end
        end


end endmodule
module miter(input [44:0] val,input [8:0] ix,input [5:0] dir,output ok);wire [21:0] p,q;oldpart a(val,ix,dir,p[21:7],p[6:2],p[1:0]);newpart b(val,ix,dir,q[21:7],q[6:2],q[1:0]);assign ok=p==q;endmodule
