// Observation only. The DUT has no access to the independent scalar check.
module sce255_prefix_events (
    input wire i_clk, i_rst,
    input wire [3:0] state,
    input wire [1:0] job,
    input wire [6:0] row, trace_y,
    input wire [7:0] width, column, trace_x, next_trace_x,
    input wire [6:0] tile_lo,
    input wire [7:0] map_column, map_answer,
    input wire [2:0] map_index,
    input wire [23:0] map_w_grant, map_r_grant, raw_q_valid,
    input wire [239:0] map_w_addr, map_r_addr,
    input wire [191:0] map_w_data,
    input wire map_input_ready, map_result, trace_selected,
    input wire [4:0] trace_bank
);
    int cycle;
    always @(posedge i_clk) begin
        if (i_rst) cycle<=0;
        else begin
            cycle<=cycle+1;
            if (state==2 && job==0 && map_input_ready && row!=0 && row[3:0]==0)
                $display("K16S %0d %0d %0d %0d",width,cycle,row,column);
            for (int b=0;b<24;b++) begin
                if (map_w_grant[b])
                    $display("K16W %0d %0d %0d %0d %0d",width,cycle,b,map_w_addr[10*b+:10],map_w_data[8*b+:8]);
                if (map_r_grant[b])
                    $display("K16R %0d %0d %0d %0d %0d",width,cycle,map_index,b,map_r_addr[10*b+:10]);
            end
            if (state==12 && map_result)
                $display("K16A %0d %0d %0d %0d",width,map_index,map_column,map_answer);
            if (state==5 && trace_selected)
                $display("K16T %0d %0d %0d",width,trace_y,trace_x);
            if (state==6 && trace_y==1 && tile_lo==0 && raw_q_valid[trace_bank])
                $display("K16T %0d 0 %0d",width,next_trace_x);
        end
    end
endmodule

bind sce255_raw_full_scan sce255_prefix_events prefix_events (.*);
