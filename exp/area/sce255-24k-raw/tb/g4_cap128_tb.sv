`timescale 1ns/100fs
module sce255_g4_cap128_tb;
    logic clk=0, rst=1;
    always #5 clk=~clk;
    logic begin_pass, completed;
    logic [7:0] width;
    logic [71:0] anchors;
    logic [7:0] band_valid, row_valid, row_ready;
    logic [39:0] depth;
    logic [271:0] dirs;
    logic [1:0] issue, valid;
    logic [5:0] issue_band, result_band, count;
    logic [7:0] issue_chunk;
    logic [13:0] y;
    logic [63:0] x;
    logic done;
    int serial, edge_no, sample_count, rows;
    int fd, fields, opening, ending, w;
    string filename;

    sce255_g4_trace dut(
        .i_clk(clk), .i_rst(rst), .i_cancel(1'b0), .i_begin(begin_pass), .i_width(width),
        .i_anchors(anchors), .i_band_valid(band_valid),
        .i_trace_permit(8'hff), .i_rewind(1'b0),
        .i_row_valid(row_valid), .o_row_ready(row_ready), .i_row_depth(depth), .i_row_dirs(dirs),
        .o_issue(issue), .o_issue_band(issue_band), .o_issue_chunk(issue_chunk),
        .o_result_valid(valid), .o_result_band(result_band), .o_result_y(y),
        .o_result_count(count), .o_result_x(x), .o_done(done)
    );

    always @(posedge clk) begin
        if (rst || begin_pass) begin
            edge_no=0;
            rows=0;
            completed=0;
        end else begin
            if ((row_valid & ~row_ready) != 0)
                $fatal(1,"row refused serial=%0d edge=%0d mask=%h ready=%h",serial,edge_no,row_valid,row_ready);
            if (row_valid!=0) begin
                rows+=$countones(row_valid);
                $display("COMMIT %0d %0d %0d",serial,edge_no,$countones(row_valid));
            end
            for (int u=0;u<2;u++) begin
                if (issue[u])
                    $display("ISSUE %0d %0d %0d %0d %0d",serial,edge_no,u,
                             issue_band[3*u+:3],issue_chunk[4*u+:4]);
                if (valid[u]) begin
                    $write("RESULT %0d %0d %0d %0d",serial,edge_no,u,result_band[3*u+:3]);
                    for (int j=0;j<count[3*u+:3];j++)
                        $write(" %0d %0d",int'(y[7*u+:7])-j,x[32*u+8*j+:8]);
                    $write("\n");
                end
            end
            if (done) begin
                if (completed) $fatal(1,"duplicate handoff serial=%0d",serial);
                completed=1;
                if (rows!=127) $fatal(1,"not all 127 rows committed");
                $display("HANDOFF %0d %0d",serial,edge_no);
            end
            edge_no++;
        end
    end
    initial begin
        treat_fixture();
        $finish;
    end

    task automatic treat_fixture;
        sample_count=0;
        begin_pass=0;
        width=0;
        band_valid=0;
        row_valid=0;
        anchors=0;
        depth=0;
        dirs=0;
        if (!$value$plusargs("VECTORS=%s",filename)) $fatal(1,"missing fixture path");
        fd=$fopen(filename,"r");
        if (fd==0) $fatal(1,"cannot open fixture");
        repeat (3) @(negedge clk);
        rst=0;
        while (!$feof(fd)) begin
            fields=$fscanf(fd,"%d %d %d %d %h %h %h %h %h\n",
                            serial,opening,ending,w,band_valid,anchors,row_valid,depth,dirs);
            if (fields==9) begin
                begin_pass=opening!=0;
                width=8'(w);
                if (begin_pass) sample_count++;
                @(negedge clk);
                if (ending) begin
                    band_valid=0;
                    row_valid=0;
                    // A fully serial schedule of 32 three-edge chunks can drain here.
                    for (int wait_edges=0; !completed && wait_edges<96; wait_edges++)
                        @(negedge clk);
                    if (!completed) $fatal(1,"handoff timed out serial=%0d",serial);
                    @(negedge clk);
                end
            end else if (!$feof(fd)) $fatal(1,"malformed G4 stimulus");
        end
        if (sample_count!=64) $fatal(1,"wrong pass count");
        $fclose(fd);
    endtask
endmodule
