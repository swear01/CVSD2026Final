// Independent command, physical MR and consumed Q trace for CAP. All R/Qs
// use preedge times: R grant e -> macro reads e+1 -> Q sampled at e+3.
module sce291_cap_events;
    `define U291 testbench.u_SCE.u_scan
    `define C291 testbench.u_SCE.u_scan.cap
    wire clk=`U291.i_clk;
    wire [7:0] w=`C291.i_width;
    integer e;
    always @(posedge clk) begin
        if (`U291.i_rst) e<=0;
        else begin
            e<=e+1;
            if (`C291.i_begin)
                $display("K291BEGIN %0d %0d %02h %018h",w,e,`C291.i_band_valid,`C291.i_anchors);
            if (|`C291.i_band_valid)
                $display("K291ALLOW %0d %0d %02h %018h",w,e,`C291.i_band_valid,`C291.i_anchors);
            if (`C291.i_rewind) $display("K291REW %0d %0d",w,e);
            if (`C291.i_cancel) $display("K291CANCEL %0d %0d",w,e);
            for (integer ctx=0;ctx<`C291.CONTEXTS;ctx++)
                if (!`C291.i_cancel && `C291.assign_band[ctx]>=0)
                    $display("K291ASSIGN %0d %0d %0d %0d",w,e,ctx,`C291.assign_band[ctx]);
            for (integer c=0;c<`C291.CONTEXTS;c++)
                for(integer j=0;j<17;j++)
                    if (`C291.cell_valid[c][j])
                        $display("K291CELL %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d",w,e,
                            `C291.band[c],`C291.depth[c],`C291.row_left[c]+j,`C291.left_pixel[c][j],
                            `C291.right_pixel[c][j],`C291.upper_pixel[c][j],`C291.row_cost[c][j],
                            `C291.row_dirs[c][2*j+:2]);
            for (integer u=0;u<2;u++)
                if (`U291.g4_issue[u])
                    $display("K291TRACE %0d %0d %0d %0d %0d %02h",w,e,u,`U291.g4_issue_band[3*u+:3],
                        `U291.g4_issue_chunk[4*u+:4],`U291.g4.i_trace_permit);
            for (integer band=0;band<8;band++)
                if (`C291.o_row_valid[band] && `C291.i_row_ready[band])
                    $display("K291ROW %0d %0d %0d %0d",w,e,band,`C291.o_row_depth[5*band+:5]);
        end
    end
    for(genvar b=0;b<24;b++) begin: physical_cap
        wire grant=`C291.i_r_grant[b];
        wire [9:0] a=`C291.o_r_addr[10*b+:10];
        wire [7:0] q=`C291.i_q_data[8*b+:8];
        wire [9:0] qa=`C291.i_q_addr[10*b+:10];
        reg [2:0] flight;
        reg [17:0] t0,t1,t2;
        always @(posedge clk) begin
            if (`U291.i_rst) flight<=0;
            else begin
                flight<={flight[1:0],grant};
                if (grant) begin
                    t0<={w,a};
                    if (!`C291.issued[b].valid || !`U291.o_bank_valid[b] || !`U291.i_bank_ready[b]
                        || `U291.o_bank_write[b] || `U291.o_bank_addr[10*b+:10]!==a)
                        $fatal(1,"CAP command not accepted at physical B%0d t%0d",b,e);
                    $display("K291R %0d %0d %0d %0d %0d %0d %0d %0d",w,e,b,a,
                        `C291.band[`C291.issued[b].ctx],`C291.issued[b].ctx,`C291.issued[b].slot,`C291.issued[b].pixel);
                end
                if (flight[0]) begin
                    t1<=t0;
                    if ({testbench.u_SCE.u_banks.banks[b].memory.CEN,testbench.u_SCE.u_banks.banks[b].memory.WEN,
                         testbench.u_SCE.u_banks.banks[b].memory.A}!=={1'b0,1'b1,t0[9:0]})
                        $fatal(1,"CAP physical launch t%0d B%0d",e,b);
                end
                if (flight[1]) t2<=t1;
                if (flight[2]) begin
                    if (!`U291.i_bank_rsp_valid[b] || `U291.i_bank_rsp_tag[10*b+:10]!==t2[9:0]) $fatal(1,"CAP Q/echo t%0d B%0d",e,b);
                    $display("K291Q %0d %0d %0d %0d %02h %b %0d %0d %0d",t2[17:10],e,b,`U291.i_bank_rsp_tag[10*b+:10],`U291.i_bank_rsp_data[8*b+:8],
                        (`C291.pipe[2][b].valid && `C291.i_q_valid[b] && !`C291.i_rewind),
                        `C291.pipe[2][b].ctx,`C291.pipe[2][b].slot,`C291.pipe[2][b].pixel);
                end
            end
        end
    end
    `undef C291
    `undef U291
endmodule
bind testbench sce291_cap_events cap291();
