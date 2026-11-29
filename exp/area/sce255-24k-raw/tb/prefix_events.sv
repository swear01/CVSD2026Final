// Observation only. The DUT has no access to the independent scalar check.
module sce255_prefix_events (
    input wire i_clk, i_rst,
    input wire [3:0] state,
    input wire [6:0] row,
    input wire [7:0] width, column,
    input wire [7:0] map_column, map_answer,
    input wire [2:0] map_index, map_issue_band,
    input wire [23:0] map_w_grant, map_r_grant,
    input wire [239:0] map_w_addr, map_r_addr,
    input wire [191:0] map_w_data,
    input wire map_input_ready, map_result,
    input wire [23:0] cone_r_grant, cone_q_valid,
    input wire [9:0] cone_reserved,
    input wire [4:0] cone_cells,
    input wire cone_phase, cone_done, g4_done,
    input wire [1:0] g4_issue, g4_result_valid,
    input wire [5:0] g4_issue_band, g4_result_band, g4_result_count,
    input wire [7:0] g4_issue_chunk,
    input wire [13:0] g4_result_y,
    input wire [63:0] g4_result_x
);
    int cycle;
    always @(posedge i_clk) begin
        if (i_rst) cycle<=0;
        else begin
            cycle<=cycle+1;
            if (map_input_ready && row!=0 && row[3:0]==0)
                $display("K16S %0d %0d %0d %0d",width,cycle,row,column);
            for (int b=0;b<24;b++) begin
                if (map_w_grant[b])
                    $display("K16W %0d %0d %0d %0d %0d",width,cycle,b,map_w_addr[10*b+:10],map_w_data[8*b+:8]);
                if (map_r_grant[b])
                    $display("K16R %0d %0d %0d %0d %0d",width,cycle,
                             map_issue_band,
                             b,map_r_addr[10*b+:10]);
            end
            if (state==12 && map_result)
                $display("K16A %0d %0d %0d %0d",width,map_index,map_column,map_answer);
            if (state==12 && map_result && map_index==0)
                $display("K16T %0d 0 %0d",width,map_answer);
            if (cone_phase)
                $display("K16C %0d %0d %0d %0d %0d %0d",width,cycle,cone_reserved,cone_cells,
                         $countones(cone_r_grant),$countones(cone_q_valid));
            if (state==14 && cone_done && g4_done) $display("K16H %0d %0d",width,cycle);
            for (int u=0;u<2;u++) begin
                if (g4_issue[u])
                    $display("K16I %0d %0d %0d %0d %0d",width,cycle,u,g4_issue_band[3*u+:3],g4_issue_chunk[4*u+:4]);
                if (g4_result_valid[u]) begin
                    $display("K16Q %0d %0d %0d %0d %0d",width,cycle,u,g4_result_band[3*u+:3],g4_result_y[7*u+:7]);
                    for (int j=0;j<4;j++)
                        if (j<int'(g4_result_count[3*u+:3]))
                            $display("K16T %0d %0d %0d",width,int'(g4_result_y[7*u+:7])-j,g4_result_x[32*u+8*j+:8]);
                end
            end
        end
    end
endmodule

bind sce255_raw_full_scan sce255_prefix_events prefix_events (
    .row(map_write.i_s3_row), .column(map_write.i_s3_x),
    .map_input_ready(map_write.i_s3_valid && map_write.o_s3_ready),
    .map_issue_band(map_read.issue_band), .cone_reserved(10'(cone_reserved)), .*
);
