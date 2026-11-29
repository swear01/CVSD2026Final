// Read-only observations for an independent scalar miter.
module sce255_cap128_events (
    input wire i_clk, i_rst,
    input wire [7:0] width,
    input wire [23:0] i_r_grant,
    input wire [239:0] o_r_addr,
    input wire [4:0] depth [0:7],
    input wire [2:0] cells [0:7],
    input int first_col [0:7],
    input int choice [0:5],
    input wire [7:0] effective_byte [0:7][0:11],
    input wire [75:0] launch [0:5]
);
    always @(posedge i_clk) if (!i_rst) begin
        for (int b=0;b<24;b++)
            if (i_r_grant[b]) $display("K16P %0d %0d %0d",width,b,o_r_addr[10*b+:10]);
        for (int u=0;u<6;u++) begin
            if (launch[u][75]) begin
                int b;
                b=choice[u];
                for (int j=0;j<int'(cells[b]);j++)
                    $display("K16D %0d %0d %0d %0d %0d %0d %0d %0d %0d",
                             width,b,depth[b],first_col[b]+j,
                             effective_byte[b][j],effective_byte[b][j+4],effective_byte[b][j+8],
                             launch[u][8+16*j+:16],launch[u][2*j+:2]);
            end
        end
    end
endmodule

bind sce255_cap128_cone sce255_cap128_events cap128_events (.*);
