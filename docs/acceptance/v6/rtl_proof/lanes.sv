module lane_proof #(parameter LANE=0)(input i_clk,adv,aL0,input [23:0] aRm,input [14:0] center,left,right,zero_m,msave,input [7:0] czd,dl,dr,input ls,rs,output ok);
wire [14:0] mwr [0:24]; for(genvar m=0;m<25;m=m+1) assign mwr[m] = m==0 ? zero_m : m==LANE ? center : m==LANE+1 ? right : left;
wire [7:0] qdl[0:23],qdr[0:23];wire [23:0] qls,qrs,rs_lu,rs_ru,rs_rl;wire [14:0] radix_value[0:23];
assign qdl[LANE]=dl;assign qdr[LANE]=dr;assign qls[LANE]=ls;assign qrs[LANE]=rs;
reg [14:0] sU_r[0:23],sL_r[0:23],sR_r[0:23];reg loaded=0;always @(posedge i_clk) if(adv) begin loaded<=1;
                sU_r[LANE] <= (LANE == 0) ? mwr[0] + {7'd0, czd} : mwr[LANE];
                sL_r[LANE] <= ((LANE == 0) ? msave : (LANE == 1) ? mwr[0] + {7'd0, czd} : mwr[(LANE + 23) % 24]) + {7'd0, qdl[LANE]} + {14'd0, qls[LANE]};
                sR_r[LANE] <= mwr[LANE + 1] + {7'd0, qdr[LANE]} + {14'd0, qrs[LANE]};
end
wire [23:0] gold_lu,gold_ru,gold_rl;

        if (LANE==13) begin : gold_early
            wire [2:0] u=mwr[LANE][2:0];
            wire [2:0] l=mwr[LANE-1][2:0]+qdl[LANE][2:0]+qls[LANE];
            wire [2:0] r=mwr[LANE+1][2:0]+qdr[LANE][2:0]+qrs[LANE];
            reg lu,ru,rl;
            always @(posedge i_clk) if (adv) begin lu<=l<u; ru<=r<u; rl<=r<l; end
            assign gold_lu[LANE]={sL_r[LANE][14:3],1'b0} < {sU_r[LANE][14:3],lu};
            assign gold_ru[LANE]={sR_r[LANE][14:3],1'b0} < {sU_r[LANE][14:3],ru};
            assign gold_rl[LANE]={sR_r[LANE][14:3],1'b0} < {sL_r[LANE][14:3],rl};
        end else begin : direct
            assign gold_lu[LANE]=sL_r[LANE]<sU_r[LANE];
            assign gold_ru[LANE]=sR_r[LANE]<sU_r[LANE];
            assign gold_rl[LANE]=sR_r[LANE]<sL_r[LANE];
        end

        // SCE v6: the low bits of the three compares are decided at s1 (same inputs and enable as sU_r / sL_r / sR_r); s2 compares the rest
        if (1) begin : early
            localparam integer KU = (LANE < 2) ? 3 : 5, KR = (LANE < 2) ? 3 : 4;
            wire [14:0] mc = mwr[0] + {7'd0, czd};       // lanes 0 / 1: column 0's M with the missing cz
            wire [14:0] lm = (LANE == 0) ? msave : (LANE == 1) ? mc : mwr[(LANE + 23) % 24];
            wire [14:0] um = (LANE == 0) ? mc : mwr[LANE];
            wire [KU-1:0] u  = um[KU-1:0];
            wire [KU-1:0] l  = lm[KU-1:0] + qdl[LANE][KU-1:0] + qls[LANE];
            wire [KU-1:0] r  = mwr[LANE+1][KU-1:0] + qdr[LANE][KU-1:0] + qrs[LANE];
            wire [KR-1:0] l2 = lm[KR-1:0] + qdl[LANE][KR-1:0] + qls[LANE];
            wire [KR-1:0] r2 = mwr[LANE+1][KR-1:0] + qdr[LANE][KR-1:0] + qrs[LANE];
            reg lu, ru, rl;
            always @(posedge i_clk) if (adv) begin lu <= l < u; ru <= r < u; rl <= r2 < l2; end
            assign rs_lu[LANE] = {sL_r[LANE][14:KU],1'b0} < {sU_r[LANE][14:KU],lu};
            assign rs_ru[LANE] = {sR_r[LANE][14:KU],1'b0} < {sU_r[LANE][14:KU],ru};
            assign rs_rl[LANE] = {sR_r[LANE][14:KR],1'b0} < {sL_r[LANE][14:KR],rl};

        end
wire [14:0] uu=sU_r[LANE],ll=sL_r[LANE],rr=sR_r[LANE]; wire [2:0] exact={ll<uu,rr<uu,rr<ll}; assign ok=!loaded || (({rs_lu[LANE],rs_ru[LANE],rs_rl[LANE]}==exact) && ({gold_lu[LANE],gold_ru[LANE],gold_rl[LANE]}==exact)); endmodule
