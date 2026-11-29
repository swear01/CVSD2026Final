// Observation-only accounting. The official bench still drives all DUT I/O.
module sce277_phase_events (
    input wire clk, rst, accept, out_valid,
    input wire [1:0] top_state, job,
    input wire [3:0] scan_state,
    input wire [7:0] width, seam_count
);
    int ingress, startup, ticks, out_words;
    int counts [0:32][0:8];
    bit reset_seen, began, finished;
    always @(posedge clk) begin : account
        int p, phase;
        if (rst === 1'b1) begin
            reset_seen=1;
            began=0;
            finished=0;
            ingress=0;
            startup=0;
            ticks=0;
            out_words=0;
            foreach (counts[i,j]) counts[i][j]=0;
        end else if (reset_seen && !finished) begin
            if (accept) began=1;
            if (began) begin
                ticks++;
                case (top_state)
                    0: ingress++;
                    1: startup++;
                    2: begin
                        p=188-int'(width);
                        phase=-1;
                        case (scan_state)
                            1: case (job)
                                0: phase=0;
                                1: phase=4;
                                2: phase=7;
                            endcase
                            2: phase=1;
                            3,9: phase=2;
                            4: phase=5;
                            5: phase=6;
                            6: phase=8;
                            11,12,13,14: phase=3;
                            default: $fatal(1,"unexpected scan state %0d",scan_state);
                        endcase
                        if (p<0 || p>32 || phase<0)
                            $fatal(1,"uncategorized cycle p=%0d state=%0d job=%0d",p,scan_state,job);
                        counts[p][phase]++;
                    end
                    default: $fatal(1,"DUT retired before last output");
                endcase
                if (out_valid) begin
                    out_words++;
                    if (out_words==32*(188-int'(seam_count))) begin
                        finished=1;
                        $display("P277FRAME %0d %0d %0d %0d %0d",seam_count,ingress,startup,ticks,out_words);
                        for (int i=0;i<=int'(seam_count);i++)
                            $display("P277PASS %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d",i,
                                counts[i][0],counts[i][1],counts[i][2],counts[i][3],counts[i][4],
                                counts[i][5],counts[i][6],counts[i][7],counts[i][8]);
                    end
                end
            end
        end
    end
endmodule

bind SCE sce277_phase_events phase_account (
    .clk(i_clk), .rst(i_rst), .accept(accept), .out_valid(o_out_valid),
    .top_state(state), .job(u_scan.job), .scan_state(u_scan.state),
    .width(u_scan.width), .seam_count(seam_count)
);
