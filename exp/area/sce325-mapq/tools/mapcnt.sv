module sce325_mapcnt;
    longint starts=0, results=0, chained=0, readcyc=0, lastarr=0;
    always @(posedge testbench.u_SCE.u_scan.map_read.i_clk) begin
        if (testbench.u_SCE.u_scan.map_read.start_query) starts++;
        if (testbench.u_SCE.u_scan.map_read.o_result_valid) results++;
        if (testbench.u_SCE.u_scan.map_read.o_result_valid && testbench.u_SCE.u_scan.map_read.start_query) chained++;
        if (testbench.u_SCE.u_scan.map_read.state==1) readcyc++;
        if (testbench.u_SCE.u_scan.map_read.state==1 && 1 &&
            testbench.u_SCE.u_scan.map_read.flight_next==0 && (testbench.u_SCE.u_scan.map_read.left_mask & ~testbench.u_SCE.u_scan.map_read.accepted)==0) lastarr++;
    end
    final $display("K325CNT starts=%0d results=%0d chained=%0d readcyc=%0d bypass_final=%0d", starts, results, chained, readcyc, lastarr);
endmodule
