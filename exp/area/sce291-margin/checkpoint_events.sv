// Sample the complete retained payload immediately either side of the live transfer.
module sce291_checkpoint_events;
    `define U291C testbench.u_SCE.u_scan
    wire clk=`U291C.i_clk;
    wire [2031:0] retained_ck;
    wire [581:0] retained_frontier;
    for(genvar y=1;y<=127;y++) assign retained_ck[16*(y-1)+:16]=`U291C.checkpoint_ck95[y];
    for(genvar b=0;b<8;b++) assign retained_frontier[64*b+:64]=`U291C.checkpoint_f95[b];
    for(genvar b=0;b<7;b++) begin
        assign retained_frontier[512+10*b+:6]=`U291C.checkpoint_s_bias[b];
        assign retained_frontier[518+10*b+:4]=`U291C.checkpoint_d[b];
    end
    integer e;
    reg snapshot,terminal;
    reg [7:0] saved_width;
    reg [2:0] r_band;
    reg [2031:0] staged_ck;
    reg [581:0] staged_frontier;
    reg [15:0] left_cost;
    reg [31:0] r_bits;
    always @(posedge clk) begin
        if(`U291C.i_rst) begin e<=0;snapshot<=0;terminal<=0; end
        else begin
            e<=e+1;
            snapshot<=`U291C.state==`U291C.G4_START && !`U291C.checkpoint_skip;
            terminal<=`U291C.checkpoint_skip_g4 && `U291C.checkpoint_depth==0 && `U291C.checkpoint_band<7;
            if(`U291C.state==`U291C.G4_START && !`U291C.checkpoint_skip) begin
                saved_width<=`U291C.width;
                staged_ck<=`U291C.checkpoint_staging;
                staged_frontier<=`U291C.checkpoint_frontier_staging;
                left_cost<=`U291C.costs[`U291C.bottom_left_x];
            end
            if(snapshot) begin
                if ($isunknown({staged_ck,staged_frontier,left_cost}) ||
                    {retained_ck,retained_frontier,`U291C.costs[95]}!=={staged_ck,staged_frontier,left_cost})
                    $fatal(1,"CK/F/S/D snapshot transfer width=%0d edge=%0d",saved_width,e);
                $display("K291SNAP %0d %0d %0508h %0146h %04h",saved_width,e,retained_ck,retained_frontier,`U291C.costs[95]);
            end
            if(`U291C.checkpoint_skip_g4 && `U291C.checkpoint_depth==0 && `U291C.checkpoint_band<7) begin
                r_band<=`U291C.checkpoint_band;r_bits<=`U291C.checkpoint_next_r;
            end
            if(terminal) begin
                if(`U291C.checkpoint_r[r_band]!==r_bits) $fatal(1,"R scratch transfer width=%0d b%0d",`U291C.width,r_band);
                $display("K291RSTORE %0d %0d %0d %08h",`U291C.width,e,r_band,r_bits);
            end
        end
    end
    `undef U291C
endmodule
bind testbench sce291_checkpoint_events checkpoint291();
