package sce280_wb_layout;
    // Forward and inverse maps between an SRAM row and its logical row.
    // Seam columns are recorded in the width immediately before their cut.
    function automatic logic [7:0] visible_column(
        input int stored, input logic [31:0] cuts, input logic [2:0] pending
    );
        int rank;
        rank=stored;
        for (int j=0;j<4;j++) begin
            if (j<int'(pending)) begin
                if (rank==int'(cuts[8*j+:8])) return 8'hff;
                if (rank>int'(cuts[8*j+:8])) rank--;
            end
        end
        return 8'(rank);
    endfunction

    function automatic int stored_column(
        input int visible, input logic [31:0] cuts, input logic [2:0] pending
    );
        int rank;
        rank=visible;
        for (int j=3;j>=0;j--)
            if (j<int'(pending) && rank>=int'(cuts[8*j+:8])) rank++;
        return rank;
    endfunction

    // Compact seam history. Each of the four slots keeps 16 groups of eight rows
    // (00 stay, 01 right, 11 left for a step).
    // SCE327 8-row groups: group q (rows 8q..8q+7) keeps the cut of row 8q+3 (base) and the
    // 2-bit steps s(r)=x(r)-x(r-1) of rows 8q+1..8q+7. Row 8q+p is the base minus steps
    // p+1..3 (p<3) or plus steps 4..p (p>3). The group is selected by y[6:3].
    localparam int HIST_G=22, HIST_Q=16, HIST_W=4*HIST_Q*HIST_G, HIST_BAND=3*HIST_G;

    function automatic logic [7:0] group_cut(input logic [HIST_G-1:0] g, input logic [2:0] p);
        logic [7:0] s [1:7];
        logic [7:0] lo, hi;
        for (int r=1;r<=7;r++) s[r]={{6{g[8+2*(r-1)+1]}},g[8+2*(r-1)+:2]};
        lo=p==3'd0 ? s[1]+s[2]+s[3] : p==3'd1 ? s[2]+s[3] : p==3'd2 ? s[3] : 8'd0;
        hi=(p>=3'd4 ? s[4] : 8'd0)+(p>=3'd5 ? s[5] : 8'd0)+(p>=3'd6 ? s[6] : 8'd0)+(p==3'd7 ? s[7] : 8'd0);
        return g[7:0]-lo+hi;
    endfunction

    function automatic logic [31:0] row_cuts_of(input logic [HIST_W-1:0] hist, input logic [6:0] y);
        logic [31:0] cuts;
        for (int s=0;s<4;s++) cuts[8*s+:8]=group_cut(hist[HIST_G*(HIST_Q*s+int'(y[6:3]))+:HIST_G],y[2:0]);
        return cuts;
    endfunction

    // Groups 2b..2b+2 cover rows 16b..16b+16 of band b in each slot.
    function automatic logic [4*HIST_BAND-1:0] band_history(
        input logic [HIST_W-1:0] hist, input int band
    );
        logic [4*HIST_BAND-1:0] out;
        out='0;
        for (int s=0;s<4;s++)
            for (int n=0;n<3;n++)
                if (2*band+n<HIST_Q)
                    out[HIST_G*(3*s+n)+:HIST_G]=hist[HIST_G*(HIST_Q*s+2*band+n)+:HIST_G];
        return out;
    endfunction

    function automatic logic [31:0] band_cuts(input logic [4*HIST_BAND-1:0] bh, input int depth);
        logic [31:0] cuts;
        for (int s=0;s<4;s++) cuts[8*s+:8]=group_cut(bh[HIST_G*(3*s+depth/8)+:HIST_G],3'(depth));
        return cuts;
    endfunction

    function automatic int changed_from(input logic [31:0] cuts);
        int first;
        first=int'(cuts[7:0]);
        for (int j=1;j<4;j++)
            if (int'(cuts[8*j+:8])<first) first=int'(cuts[8*j+:8]);
        return first;
    endfunction
endpackage

// The write slot at pending holds the current BT, invisible to RAW reads
// until its whole seam retires. A full WB releases all four old slots.
module sce280_wb_epoch (
    input logic i_clk, i_rst, i_begin, i_commit_seam, i_commit_wb,
    input logic i_top_valid,
    input logic [7:0] i_top_x,
    input logic [1:0] i_result_valid,
    input logic [5:0] i_result_count,
    input logic [13:0] i_result_y,
    input logic [5:0] i_result_band,
    input logic [63:0] i_result_x,
    input logic [15:0] i_result_prior,
    output logic [2:0] o_pending,
    output wire [sce280_wb_layout::HIST_W-1:0] o_cuts
);
    import sce280_wb_layout::*;
    logic [7:0] base [0:3][0:HIST_Q-1];
    logic [1:0] move [0:3][0:HIST_Q-1][1:7];
    for (genvar s=0;s<4;s++) begin : G_SLOT
        for (genvar q=0;q<HIST_Q;q++) begin : G_GROUP
            assign o_cuts[HIST_G*(HIST_Q*s+q)+:8]=base[s][q];
            for (genvar i=1;i<=7;i++) begin : G_MOVE
                assign o_cuts[HIST_G*(HIST_Q*s+q)+8+2*(i-1)+:2]=move[s][q][i];
            end
        end
    end

    // Each G4 packet carries consecutive rows y..y-count+1 and the cut of
    // the row above it, so every move it writes is local to the packet.
    // A band's chunks start at depths K, K-4, ... (K=16, or 15 for band 7),
    // so depth d of band b can only be lane (K-d)%4 of a packet.
    logic [1:0] step [0:1][0:3];
    logic [4:0] packet_depth [0:1];
    always_comb begin
        for (int u=0;u<2;u++) begin
            packet_depth[u]=5'(int'(i_result_y[7*u+:7])-16*int'(i_result_band[3*u+:3]));
            for (int j=0;j<4;j++)
                step[u][j]=i_result_x[32*u+8*j+:2]-(j+1<int'(i_result_count[3*u+:3]) ?
                           i_result_x[32*u+8*(j+1)+:2] : i_result_prior[8*u+:2]);
        end
    end
    // SCE327: register the per-row write decode one edge ahead of the history flops
    // (row-of-band hit mask per unit, its step and cut), so their D path is a 2:1 select.
    // Factored decode: band one-hot x depth match (K=16 for bands 0..6, K=15 for band 7).
    logic [7:0]  w_band [0:1];
    logic [16:0] w_d16 [0:1], w_d15 [0:1];
    logic [1:0]  w_step [0:1][0:3];
    logic [7:0]  w_x [0:1][0:3];
    logic [1:0]  w_slot;
    always_ff @(posedge i_clk) begin
        w_slot<=o_pending[1:0];
        for (int u=0;u<2;u++) begin
            for (int j=0;j<4;j++) begin w_step[u][j]<=step[u][j]; w_x[u][j]<=i_result_x[32*u+8*j+:8]; end
            for (int b=0;b<8;b++) w_band[u][b]<=!(i_rst || i_begin || i_commit_wb) && i_result_valid[u] && int'(i_result_band[3*u+:3])==b;
            for (int d=0;d<=16;d++) begin
                int l16, l15;
                l16=(16-d)%4; l15=(15-d+4)%4;
                w_d16[u][d]<=d>=1 && int'(packet_depth[u])==d+l16 && l16<int'(i_result_count[3*u+:3]);
                w_d15[u][d]<=d>=1 && d<16 && int'(packet_depth[u])==d+l15 && l15<int'(i_result_count[3*u+:3]);
            end
        end
    end

    always_ff @(posedge i_clk) begin
        if (i_rst || i_begin || i_commit_wb) o_pending<=0;
        else if (i_commit_seam) o_pending<=o_pending+1'b1;
        if (!i_rst)
            for (int u=0;u<2;u++)
                for (int b=0;b<8;b++)
                    for (int d=1;d<=16;d++) begin
                        int lane;
                        lane=((b==7 ? 15 : 16)-d)%4;
                        if (w_band[u][b] && (b==7 ? w_d15[u][d] : w_d16[u][d])) begin
                            if ((16*b+d)%8!=0) move[w_slot][(16*b+d)/8][(16*b+d)%8]<=w_step[u][lane];
                            if ((16*b+d)%8==3) base[w_slot][(16*b+d)/8]<=w_x[u][lane];
                        end
                    end
    end
`ifndef SYNTHESIS
    bit saw_reset;
    bit [127:0] coverage;
    bit check_valid, check_arm;
    logic [1:0] check_slot;
    logic [7:0] shadow [0:127];
    always @(posedge i_clk) begin
        int y;
        if (i_rst) begin
            saw_reset=1;
            coverage='0;
            check_valid=0;
        end else if (saw_reset) begin
            // Two edges after a seam retires (writes land one edge late), every decoded row of its slot
            // equals the seam cut, including row 0 against the MAP top result.
            if (check_arm)
                for (int r=0;r<128;r++)
                    if (row_cuts_of(o_cuts,7'(r))[8*check_slot+:8]!==shadow[r])
                        $fatal(1,"compact history row %0d decodes %0d, seam has %0d",r,
                               row_cuts_of(o_cuts,7'(r))[8*check_slot+:8],shadow[r]);
            check_arm=check_valid;
            check_valid=0;
            if (i_top_valid) shadow[0]=i_top_x;
            for (int u=0;u<2;u++)
                if (i_result_valid[u])
                    for (int j=0;j<4;j++)
                        if (j<int'(i_result_count[3*u+:3]))
                            shadow[int'(i_result_y[7*u+:7])-j]=i_result_x[32*u+8*j+:8];
            if (i_begin) coverage='0;
            if (i_commit_wb && (o_pending!=4 || coverage!='0))
                $fatal(1,"WB retired outside four-cut epoch");
            if (i_top_valid) begin
                if (o_pending>=4 || coverage[0]) $fatal(1,"invalid top seam write");
                coverage[0]=1;
            end
            for (int u=0;u<2;u++)
                if (i_result_valid[u])
                    for (int j=0;j<4;j++)
                        if (j<int'(i_result_count[3*u+:3])) begin
                            y=int'(i_result_y[7*u+:7])-j;
                            if (j+1<int'(i_result_count[3*u+:3]) ?
                                    (int'(i_result_x[32*u+8*j+:8])-int'(i_result_x[32*u+8*(j+1)+:8])+1)>2 ||
                                    (int'(i_result_x[32*u+8*j+:8])-int'(i_result_x[32*u+8*(j+1)+:8])+1)<0 :
                                    (int'(i_result_x[32*u+8*j+:8])-int'(i_result_prior[8*u+:8])+1)>2 ||
                                    (int'(i_result_x[32*u+8*j+:8])-int'(i_result_prior[8*u+:8])+1)<0)
                                $fatal(1,"seam row %0d moves more than one column",y);
                            if ((int'(i_result_y[7*u+:7])-16*int'(i_result_band[3*u+:3])) %4 !=
                                (i_result_band[3*u+:3]==7 ? 3 : 0))
                                $fatal(1,"G4 packet depth off its chunk grid");
                            if (o_pending>=4 || y<1 || y>127 || coverage[y])
                                $fatal(1,"invalid seam row %0d",y);
                            coverage[y]=1;
                        end
            if (i_commit_seam) begin
                check_valid=1;
                check_slot=o_pending[1:0];
                if (!(&coverage) || o_pending>=4) $fatal(1,"incomplete seam epoch");
                coverage='0;
            end
        end
    end
`endif
endmodule
