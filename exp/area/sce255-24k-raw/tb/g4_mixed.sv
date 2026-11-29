`timescale 1ns/100fs
module sce255_g4_mixed_tb;
    logic clk=0;
    always #5 clk=~clk;

    logic rst, open_pass, row_valid, row_ready, done;
    logic [2:0] band;
    logic [4:0] depth;
    logic [33:0] trits;
    logic [1:0] issue, result_valid;
    logic [5:0] issue_band, result_band, result_count;
    logic [7:0] issue_chunk;
    logic [13:0] result_y;
    logic [63:0] result_x;
    int tick, emitted;
    wire [7:0] packed_ready;
    wire [7:0] packed_valid=(row_valid ? 8'b1 << band : 8'b0);
    assign row_ready=packed_ready[band];
    bit [127:1] covered;
    sce255_g4_trace dut (
        .i_clk(clk), .i_rst(rst), .i_cancel(1'b0),
        .i_begin(open_pass), .i_width(8'd188), .i_anchors({9{8'd10}}),
        .i_band_valid({8{open_pass}}), .i_row_valid(packed_valid), .o_row_ready(packed_ready),
        .i_trace_permit(8'hff), .i_rewind(1'b0),
        .i_row_depth({8{depth}}), .i_row_dirs({8{trits}}),
        .o_issue(issue), .o_issue_band(issue_band), .o_issue_chunk(issue_chunk),
        .o_result_valid(result_valid), .o_result_band(result_band),
        .o_result_y(result_y), .o_result_count(result_count), .o_result_x(result_x),
        .o_done(done)
    );
    always @(posedge clk) begin
        if (rst) begin
            tick=0;
            emitted=0;
            covered='0;
        end else begin
            tick++;
            if (row_valid) begin
                if (!row_ready) $fatal(1,"input failed to commit band=%0d depth=%0d",band,depth);
                if (depth==(band==7?15:16)) $display("TERM %0d %0d",tick,band);
            end
            for (int u=0;u<2;u++) begin
                if (issue[u])
                    $display("ISSUE %0d %0d %0d %0d",tick,u,issue_band[3*u+:3],issue_chunk[4*u+:4]);
                if (result_valid[u]) begin
                    $display("RESULT %0d %0d %0d %0d",tick,u,result_band[3*u+:3],result_y[7*u+:7]);
                    for (int j=0;j<int'(result_count[3*u+:3]);j++) begin
                        int y;
                        y=int'(result_y[7*u+:7])-j;
                        if (y<1 || covered[y] || result_x[32*u+8*j+:8]!=10)
                            $fatal(1,"bad mixed-G4 result y=%0d",y);
                        covered[y]=1;
                        emitted++;
                    end
                end
            end
            if (done) begin
                if (emitted!=127 || !(&covered)) $fatal(1,"early handoff");
                $display("HANDOFF %0d",tick);
                $finish;
            end
        end
    end

    // Fixed legal cone path. Expanding extreme cells must turn inward and
    // all other cells choose U. Cells outside width (x<0 here) are unobserved.
    task automatic submit(input int b, t);
        int k, radius, previous_radius;
        @(negedge clk);
        band=3'(b);
        depth=5'(t);
        row_valid=1;
        trits=0;
        k=b==7 ? 15 : 16;
        radius=t<k-t ? t : k-t;
        previous_radius=t-1<k-t+1 ? t-1 : k-t+1;
        if (radius>previous_radius) begin
            trits[1:0]=2;
            trits[4*radius+:2]=1;
        end
    endtask

    initial begin
        rst=1;
        open_pass=0;
        row_valid=0;
        band=0;
        depth=0;
        trits=0;
        repeat (3) @(negedge clk);
        rst=0;
        open_pass=1;
        @(negedge clk);
        open_pass=0;
        // Fill nonterminal rows first, then interleave ready bands.
        for (int b=0;b<8;b++)
            for (int t=1;t<(b==7?15:16);t++) submit(b,t);
        for (int b=0;b<8;b++) submit(b,b==7?15:16);
        @(negedge clk);
        row_valid=0;
    end
    initial #20_000 $fatal(1,"G4 mixed scheduling timeout");
endmodule
