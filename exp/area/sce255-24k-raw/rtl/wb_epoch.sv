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
    input logic [63:0] i_result_x,
    output logic [2:0] o_pending,
    output wire [4095:0] o_cuts
);
    logic [31:0] row_cuts [0:127];
    for (genvar y=0;y<128;y++) assign o_cuts[32*y+:32]=row_cuts[y];

    always_ff @(posedge i_clk) begin
        int y;
        if (i_rst || i_begin || i_commit_wb) o_pending<=0;
        else begin
            if (i_commit_seam) o_pending<=o_pending+1'b1;
            if (i_top_valid) row_cuts[0][8*o_pending[1:0]+:8]<=i_top_x;
            for (int u=0;u<2;u++) begin
                if (i_result_valid[u])
                    for (int j=0;j<4;j++)
                        if (j<int'(i_result_count[3*u+:3])) begin
                            y=int'(i_result_y[7*u+:7])-j;
                            row_cuts[y][8*o_pending[1:0]+:8]<=i_result_x[32*u+8*j+:8];
                        end
            end
        end
    end
`ifndef SYNTHESIS
    bit saw_reset;
    bit [127:0] coverage;
    always @(posedge i_clk) begin
        int y;
        if (i_rst) begin
            saw_reset=1;
            coverage='0;
        end else if (saw_reset) begin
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
                            if (o_pending>=4 || y<1 || y>127 || coverage[y])
                                $fatal(1,"invalid seam row %0d",y);
                            coverage[y]=1;
                        end
            if (i_commit_seam) begin
                if (!(&coverage) || o_pending>=4) $fatal(1,"incomplete seam epoch");
                coverage='0;
            end
        end
    end
`endif
endmodule
