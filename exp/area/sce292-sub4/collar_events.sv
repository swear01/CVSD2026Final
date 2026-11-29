// Observe the complete FULL collar image in its real BT/scan retention owners.
module sce292_collar_events;
    `define U292 testbench.u_SCE.u_scan
    wire clk=`U292.i_clk;
    integer e;
    reg park_edge,restore_edge;
    reg [7:0] old_width;
    reg [3071:0] expected;
    wire [191:0] logical_x;
    for (genvar ln=0;ln<24;ln++) begin: destinations
        assign logical_x[8*ln+:8]=`U292.visible_lane[ln];
        reg wrote,Qslot;
        reg [7:0] Qx,Qbyte;
        always @(posedge clk) if (!`U292.i_rst) begin
            if (wrote && `U292.pixels[Qslot][Qx]!==Qbyte) $fatal(1,"lost next-epoch pixel E=%0d x=%0d",e,Qx);
            wrote<=`U292.bt_prefetch_flight[2] && `U292.raw_q_valid[ln] && `U292.visible_lane[ln]!=8'hff;
            Qx<=`U292.visible_lane[ln];Qslot<=`U292.pixel_slot;
            Qbyte<=`U292.raw_q_data[8*ln+:8];
        end
    end
    always @(posedge clk) if(!`U292.i_rst) begin
        if(`U292.bt_prefetch_fire) begin
            if ((`U292.o_bank_valid & `U292.i_bank_ready)!==`U292.bt_prefetch_mask ||
                ((`U292.o_bank_write & `U292.bt_prefetch_mask)!=0))
                $fatal(1,"next FULL issue conflicts with physical owner t=%0d",e);
            $display("K292PF %0d %0d %0d %0d %0d %b %b %b %06h",`U292.width,e,
                `U292.forward_read_row,`U292.rd_issue,`U292.pending,`U292.seam_unsafe,
                `U292.unsafe_result,`U292.checkpoint_full_valid,`U292.bt_prefetch_mask);
            // Charge the actual physical R to the logical owner whose row it will become.
            $display("K284BUS %0d %0d %0d 0 0 %0d %06h 000000 %060h %048h",
                int'(`U292.width)-1,e,`U292.state,int'(`U292.pending)+1,`U292.bt_prefetch_mask,
                `U292.o_bank_addr,192'd0);
        end
        if(`U292.bt_prefetch_flight[2]) begin
            $display("K292PQ %0d %0d %0d %0d %0d %b %06h %048h",
                int'(`U292.width)-int'(`U292.bt_prefetch_q),e,`U292.pixel_row,`U292.pixel_word,
                `U292.pixel_slot,`U292.bt_prefetch_q,`U292.raw_q_valid,logical_x);
        end
        if(`U292.cut_retire) $display("K292CUT %0d %0d %0d %0d %b",`U292.width,e,`U292.bt_next_row,`U292.bt_next_word,`U292.next_skip);
    end
    always @(posedge clk) begin
        if (`U292.i_rst) begin e<=0;park_edge<=0;restore_edge<=0;end
        else begin
            e<=e+1;
            park_edge<=`U292.state==`U292.G4_START;
            restore_edge<=`U292.collar_restore;
            if (`U292.state==`U292.G4_START) begin
                old_width<=`U292.width;expected<=`U292.collar_live;
                $display("K292SNAP %0d %0d %b %0768h",`U292.width,e,`U292.checkpoint_skip,`U292.collar_live);
            end else if (`U292.collar_restore) begin
                old_width<=`U292.width;expected<=`U292.collar_parked;
            end
            if (park_edge) begin
                if ($isunknown(expected) || `U292.collar_parked!==expected)
                    $fatal(1,"wrong collar park width=%0d E=%0d",old_width,e);
                $display("K292PARK %0d %0d %0768h",old_width,e,`U292.collar_parked);
            end
            if (restore_edge) begin
                if ($isunknown(expected) || `U292.collar_live!==expected)
                    $fatal(1,"wrong collar restore width=%0d E=%0d",old_width,e);
                $display("K292REST %0d %0d %0768h",old_width,e,`U292.collar_live);
            end
            if (`U292.checkpoint_skip && `U292.dp_valid &&
                (`U292.dp_column==`U292.checkpoint_boundary || int'(`U292.dp_column)+24>=int'(`U292.width)))
                $display("K292USE %0d %0d %0d %0d %0d %02h %02h %02h %02h",
                    `U292.width,e,`U292.dp_row,`U292.dp_column,`U292.checkpoint_epoch_width,
                    `U292.collar_wrap,`U292.collar_guard_left,`U292.collar_left,`U292.collar_upper);
        end
    end
    `undef U292
endmodule
bind testbench sce292_collar_events retained292();
