// Read-only observations for an independent scalar miter.
module sce255_cap128_events #(parameter int CONTEXTS=1, WINDOW=1) (
    input wire i_clk, i_rst,
    input wire [7:0] width,
    input wire [23:0] i_r_grant,
    input wire [239:0] o_r_addr,
    input wire [2:0] band [0:CONTEXTS-1],
    input wire [16:0] cell_valid [0:CONTEXTS-1],
    input int row_left [0:CONTEXTS-1],
    input wire [7:0] left_pixel [0:CONTEXTS-1][0:16],
    input wire [7:0] right_pixel [0:CONTEXTS-1][0:16],
    input wire [7:0] upper_pixel [0:CONTEXTS-1][0:16],
    input wire [15:0] row_cost [0:CONTEXTS-1][0:16],
    input wire [33:0] row_dirs [0:CONTEXTS-1],
    input wire [4:0] depth [0:CONTEXTS-1]
);
    initial $display("K16LIMIT %0d", 19*CONTEXTS*(WINDOW+1));
    always @(posedge i_clk) if (!i_rst) begin
        for (int b=0;b<24;b++)
            if (i_r_grant[b]) $display("K16P %0d %0d %0d",width,b,o_r_addr[10*b+:10]);
        for (int c=0;c<CONTEXTS;c++)
            for (int j=0;j<17;j++)
                if (cell_valid[c][j])
                    $display("K16D %0d %0d %0d %0d %0d %0d %0d %0d %0d",
                             width,band[c],depth[c],row_left[c]+j,
                             left_pixel[c][j],right_pixel[c][j],upper_pixel[c][j],
                             row_cost[c][j],row_dirs[c][2*j+:2]);
    end
endmodule

bind sce255_cap128_cone sce255_cap128_events #(.CONTEXTS(CONTEXTS), .WINDOW(WINDOW)) cap128_events (.*);
