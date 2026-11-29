// Passive observers. Every reference-model calculation is performed after simulation.
module sce284_skip_events;
    `define U284 testbench.u_SCE.u_scan
    wire clk=`U284.i_clk;
    wire [7:0] width=`U284.width;
    integer cycle;
    // Optional single-epoch black-box key error. Only the predictor is forced,
    // leaving final y112, all stored bytes and the real demand unmodified.
    generate if (1) begin : predictor_control
        reg [7:0] wrong;
        initial if ($test$plusargs("SCE289_WRONG_HINT")) begin
            wait(`U284.width==188 && `U284.state==`U284.G4_START);
            wrong=`U284.anchors[7]^8'd1;
            force `U284.warm_hint=wrong;
            wait(`U284.hint_miss===1'b1); @(posedge clk); @(negedge clk);
            release `U284.warm_hint;
        end
    end endgenerate
    wire [23:0] raw_accepted_mask=`U284.raw_p_valid & `U284.o_bank_valid & `U284.i_bank_ready;
    reg [6:0] last_disclosed;
    reg [7:0] last_width;
    wire [383:0] mats;
    for(genvar lane=0;lane<24;lane++) assign mats[16*lane+:16]=`U284.dp_value[lane];
    // Track the true CHAIN issue owner at acceptance through the registered
    // bank launch; result-band and next-command-band may differ on this edge.
    for (genvar b=0;b<24;b++) begin : physical_map
        wire [9:0] address=`U284.o_bank_addr[10*b+:10];
        wire map_r=`U284.map_r_grant[b];
        wire map_w=`U284.map_w_grant[b];
        wire [2:0] issue_band=`U284.map_read.issue_band;
        reg launch_r;
        reg [9:0] launch_a;
        reg [2:0] launch_band;
        reg [7:0] launch_width;
        reg wait_r,return_r;
        reg [20:0] wait_tag,return_tag;
        always @(posedge clk) begin
            if (`U284.i_rst) begin wait_r<=0;return_r<=0; end
            else begin
                wait_r<=launch_r;return_r<=wait_r;
                wait_tag<={launch_width,launch_band,launch_a};return_tag<=wait_tag;
                if (return_r) begin
                    if (!`U284.i_bank_rsp_valid[b] || `U284.i_bank_rsp_tag[10*b+:10]!==return_tag[9:0])
                        $fatal(1,"MAP registered Q ownership B%0d t=%0d",b,cycle);
                    $display("K289HWQ %0d %0d %0d %0d %0d %02h %0d %b",
                        return_tag[20:13],cycle,return_tag[12:10],b,return_tag[9:0],
                        `U284.i_bank_rsp_data[8*b+:8],`U284.map_read.state,`U284.map_read.i_cancel);
                end
            end
            if (`U284.i_rst) launch_r<=0;
            else begin
                launch_r<=map_r;
                if (map_r || map_w) begin
                    if ((map_r && map_w) || !`U284.o_bank_valid[b] || !`U284.i_bank_ready[b] ||
                        `U284.o_bank_write[b]!==map_w ||
                        address!==(map_w ? `U284.map_w_addr[10*b+:10] : `U284.map_r_addr[10*b+:10]) ||
                        (map_w && `U284.o_bank_data[8*b+:8]!==`U284.map_w_data[8*b+:8]))
                        $fatal(1,"MAP request/command ownership B%0d t=%0d",b,cycle);
                end
                if (map_r) begin
                    launch_a<=address;launch_band<=issue_band;launch_width<=width;
                    $display("K289M %0d %0d %0d %0d %0d %b",width,cycle,issue_band,b,address,`U284.map_read.start_query);
                end
                if (launch_r) begin
                    if ({testbench.u_SCE.u_banks.banks[b].memory.CEN,
                         testbench.u_SCE.u_banks.banks[b].memory.WEN,
                         testbench.u_SCE.u_banks.banks[b].memory.A} !== {1'b0,1'b1,launch_a})
                        $fatal(1,"MAP at macro launch B%0d A%0d",b,launch_a);
                    $display("K289MR %0d %0d %0d %0d %0d",launch_width,cycle,launch_band,b,launch_a);
                end
            end
        end
    end
    always @(posedge clk) begin
        if(`U284.i_rst) cycle<=0;
        else begin
            cycle<=cycle+1;
            if(`U284.map_write.i_s3_valid && `U284.map_write.o_s3_ready)
                $display("K284G %0d %0d %0d %0d %b %012h %096h %048h %h",width,cycle,
                    `U284.map_write.i_s3_row,`U284.map_write.i_s3_x,`U284.map_write.i_skip,
                    `U284.map_write.i_s3_dirs,mats,`U284.checkpoint_tags,`U284.map_write.i_left_seed);
            if(`U284.checkpoint_skip && `U284.dp_valid && `U284.dp_column==96)
                $display("K284CK %0d %0d %0d %0d %b %04h %04h %05h %02h %02h %b",width,cycle,
                    `U284.dp_row,`U284.checkpoint_epoch_width,`U284.checkpoint_full_valid,
                    `U284.checkpoint_prev_cost95,`U284.checkpoint_row_ck,`U284.checkpoint_right_cost,
                    `U284.checkpoint_prev_f96,`U284.checkpoint_this_tag95,`U284.checkpoint_bad);
            if(`U284.checkpoint_restart) $display("K284RST %0d %0d",width,cycle);
            if(`U284.state==`U284.G4_START) begin
                $display("K284E %0d %0d %0d %0d %01024h %b %0d %0d",width,cycle,
                    `U284.pending,`U284.store_width,`U284.cuts,`U284.checkpoint_skip,
                    `U284.anchors[8],`U284.checkpoint_epoch_width);
                if(`U284.checkpoint_skip)
                    for(int b=0;b<7;b++)
                        $display("K284META %0d %0d %0d %08h %0d %0d %b %0d",width,cycle,b,
                            `U284.checkpoint_r[b],174+`U284.checkpoint_s_bias[b],`U284.checkpoint_d[b],
                            `U284.checkpoint_r_valid[b],`U284.checkpoint_r_width);
            end
            if(`U284.g4_y112_valid)
                $display("K284SEED %0d %0d %0d",width,cycle,`U284.g4_y112_x);
            if (`U284.cone_phase && `U284.state!=`U284.G4_START) begin
                if (width!==last_width || `U284.band_disclosed!=={1'b1,last_disclosed})
                    $display("K289GATE %0d %0d %02h",width,cycle,`U284.band_disclosed);
                last_width<=width;last_disclosed<=`U284.band_disclosed[6:0];
            end else last_width<=0;
            if (`U284.state==`U284.MAP_WAIT && `U284.map_result)
                $display("K289PUB %0d %0d %0d %0d %0d",width,cycle,`U284.map_index,`U284.map_column,`U284.map_answer);
            if(`U284.arch_query_accept)
                $display("K284REQ %0d %0d %0d %0d",width,cycle,`U284.arch_query_band,`U284.arch_query_x);
            if (`U284.map_read.start_query)
                $display("K289ISS %0d %0d %0d %0d",width,cycle,`U284.map_read.i_query_band,`U284.map_read.i_query_col);
            if (`U284.read_result)
                $display("K289FILL %0d %0d %0d %0d %0d",width,cycle,`U284.read_band,`U284.map_read.column,`U284.read_answer);
            if (`U284.g4_y112_valid && `U284.warm_started)
                if (`U284.hint_miss)
                    $display("K289FALL %0d %0d %0d %0d %02h %016h",width,cycle,`U284.warm_hint,`U284.g4_y112_x,`U284.warm_valid,`U284.map_read.flight_q);
                else
                    $display("K289HIT %0d %0d %0d %0d %02h",width,cycle,`U284.warm_hint,`U284.g4_y112_x,`U284.warm_valid);
            for(int k=0;k<63;k++) if(`U284.map_read.returned[k]) begin
                int bank;
                bank=sce255_compact63_layout::map_bank(63*int'(`U284.map_read.band)+k);
                $display("K284Q %0d %0d %0d %0d %0d %0d %02h %02h",width,cycle,`U284.map_read.band,k,
                    bank,`U284.map_read.i_q_addr[10*bank+:10],`U284.i_bank_rsp_data[8*bank+:8],
                    `U284.map_read.i_q_data[8*bank+:8]);
            end
            if (|`U284.raw_q_valid)
                $display("K284QR %0d %0d %06h %060h %048h %0d",width,cycle,
                    `U284.raw_q_valid,`U284.raw_q_tag,`U284.raw_q_data,`U284.retry_drain);
            if (`U284.retry_drain!=0) $display("K284DRAIN %0d %0d %0d",width,cycle,`U284.retry_drain);
            if(`U284.accepted) begin
                if(raw_accepted_mask!==((`U284.read_p_valid & {24{`U284.read_accepted}}) | `U284.wb_p_grant))
                    $fatal(1,"partial accepted RAW mask");
                $display("K284BUS %0d %0d %0d %0d %b %0d %06h %06h %060h %048h",width,cycle,
                    `U284.state,`U284.job,`U284.checkpoint_skip,`U284.pending,raw_accepted_mask,
                    raw_accepted_mask & `U284.o_bank_write,`U284.o_bank_addr,`U284.o_bank_data);
            end
        end
    end
    `undef U284
endmodule
bind testbench sce284_skip_events live284();
