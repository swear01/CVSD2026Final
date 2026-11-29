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

    // Compact seam history. Each of the four slots keeps 32 groups. Group q
    // holds the cut of row 4q+1 (base) and the 2-bit moves of rows 4q+1,
    // 4q+2 and 4q+3 (00 stay, 01 right, 11 left; the move of row r is
    // x(r)-x(r-1)). A seam moves at most one column per row, so row 4q+p is
    // the base minus move 1 (p=0), the base (p=1), plus move 2 (p=2), or
    // plus moves 2 and 3 (p=3). The group is selected by y[6:2] directly.
    localparam int HIST_G=14, HIST_W=4*32*HIST_G, HIST_BAND=5*HIST_G;

    function automatic logic [7:0] group_cut(input logic [HIST_G-1:0] g, input logic [1:0] p);
        logic [7:0] m1, m2, m3;
        m1={{6{g[9]}},g[9:8]};
        m2={{6{g[11]}},g[11:10]};
        m3={{6{g[13]}},g[13:12]};
        case (p)
            2'd0: return g[7:0]-m1;
            2'd1: return g[7:0];
            2'd2: return g[7:0]+m2;
            default: return g[7:0]+(m2+m3);
        endcase
    endfunction

    function automatic logic [31:0] row_cuts_of(input logic [HIST_W-1:0] hist, input logic [6:0] y);
        logic [31:0] cuts;
        for (int s=0;s<4;s++) cuts[8*s+:8]=group_cut(hist[HIST_G*(32*s+int'(y[6:2]))+:HIST_G],y[1:0]);
        return cuts;
    endfunction

    // Groups 4b..4b+4 cover rows 16b..16b+16 of band b in each slot.
    function automatic logic [4*HIST_BAND-1:0] band_history(
        input logic [HIST_W-1:0] hist, input int band
    );
        logic [4*HIST_BAND-1:0] out;
        out='0;
        for (int s=0;s<4;s++)
            for (int n=0;n<5;n++)
                if (4*band+n<32)
                    out[HIST_G*(5*s+n)+:HIST_G]=hist[HIST_G*(32*s+4*band+n)+:HIST_G];
        return out;
    endfunction

    function automatic logic [31:0] band_cuts(input logic [4*HIST_BAND-1:0] bh, input int depth);
        logic [31:0] cuts;
        for (int s=0;s<4;s++) cuts[8*s+:8]=group_cut(bh[HIST_G*(5*s+depth/4)+:HIST_G],2'(depth));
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
    logic [7:0] base [0:3][0:31];
    logic [1:0] move [0:3][0:31][1:3];
    for (genvar s=0;s<4;s++) begin : G_SLOT
        for (genvar q=0;q<32;q++) begin : G_GROUP
            assign o_cuts[HIST_G*(32*s+q)+:8]=base[s][q];
            for (genvar i=1;i<=3;i++) begin : G_MOVE
                assign o_cuts[HIST_G*(32*s+q)+8+2*(i-1)+:2]=move[s][q][i];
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

    always_ff @(posedge i_clk) begin
        if (i_rst || i_begin || i_commit_wb) o_pending<=0;
        else begin
            if (i_commit_seam) o_pending<=o_pending+1'b1;
            // Row 0 is group 0's base minus its first move; the
            // MAP top result needs no separate copy.
            for (int u=0;u<2;u++)
                for (int b=0;b<8;b++)
                    for (int d=1;d<=16;d++) begin
                        int lane;
                        lane=((b==7 ? 15 : 16)-d)%4;
                        if ((b<7 || d<16) && i_result_valid[u] && int'(i_result_band[3*u+:3])==b &&
                            int'(packet_depth[u])==d+lane && lane<int'(i_result_count[3*u+:3])) begin
                            if (d%4!=0) move[o_pending[1:0]][4*b+d/4][d%4]<=step[u][lane];
                            if (d%4==1) base[o_pending[1:0]][4*b+d/4]<=i_result_x[32*u+8*lane+:8];
                        end
                    end
        end
    end
`ifndef SYNTHESIS
    bit saw_reset;
    bit [127:0] coverage;
    bit check_valid;
    logic [1:0] check_slot;
    logic [7:0] shadow [0:127];
    always @(posedge i_clk) begin
        int y;
        if (i_rst) begin
            saw_reset=1;
            coverage='0;
            check_valid=0;
        end else if (saw_reset) begin
            // One edge after a seam retires, every decoded row of its slot
            // equals the seam cut, including row 0 against the MAP top result.
            if (check_valid)
                for (int r=0;r<128;r++)
                    if (row_cuts_of(o_cuts,7'(r))[8*check_slot+:8]!==shadow[r])
                        $fatal(1,"compact history row %0d decodes %0d, seam has %0d",r,
                               row_cuts_of(o_cuts,7'(r))[8*check_slot+:8],shadow[r]);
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
