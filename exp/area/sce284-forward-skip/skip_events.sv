// Passive observers. Every reference-model calculation is performed after simulation.
module sce284_skip_events;
    `define U284 testbench.u_SCE.u_scan
    wire clk=`U284.i_clk;
    wire [7:0] width=`U284.width;
    integer cycle;
    wire [383:0] mats;
    for(genvar lane=0;lane<24;lane++) assign mats[16*lane+:16]=`U284.dp_value[lane];
    always @(posedge clk) begin
        if(`U284.i_rst) cycle<=0;
        else begin
            cycle<=cycle+1;
            if(`U284.map_write.i_s3_valid && `U284.map_write.o_s3_ready)
                $display("K284G %0d %0d %0d %0d %b %012h %096h %048h %h",width,cycle,
                    `U284.map_write.i_s3_row,`U284.map_write.i_s3_x,`U284.map_write.i_skip,
                    `U284.map_write.i_s3_dirs,mats,`U284.checkpoint_tags,`U284.map_write.i_left_seed);
            if(`U284.checkpoint_skip && `U284.dp_valid && `U284.column==96)
                $display("K284CK %0d %0d %0d %0d %b %04h %04h %05h %02h %02h %b",width,cycle,
                    `U284.row,`U284.checkpoint_epoch_width,`U284.checkpoint_full_valid,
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
            if(`U284.map_read.i_query_valid && `U284.map_read.o_query_ready)
                $display("K284REQ %0d %0d %0d %0d",width,cycle,`U284.map_read.i_query_band,`U284.map_read.i_query_col);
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
                if((`U284.raw_p_valid & ~(`U284.o_bank_valid & `U284.i_bank_ready))!=0)
                    $fatal(1,"partial accepted RAW mask");
                $display("K284BUS %0d %0d %0d %0d %b %0d %06h %06h %060h %048h",width,cycle,
                    `U284.state,`U284.job,`U284.checkpoint_skip,`U284.pending,`U284.raw_p_valid,
                    `U284.raw_p_valid & `U284.o_bank_write,`U284.raw_p_addr,`U284.raw_p_data);
            end
        end
    end
    `undef U284
endmodule
bind testbench sce284_skip_events live284();
