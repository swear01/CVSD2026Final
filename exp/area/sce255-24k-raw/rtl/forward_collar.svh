// A certified skip keeps the FULL source's logical columns 0, B-2 and
// B-1 intact. The same 384 byte slots serve either prefix length.
wire [3071:0] collar_live, collar_parked, collar_data;
wire [383:0] collar_write;
wire collar_restore=cut_retire && next_skip;
wire collar_full=map_input_ready && !checkpoint_skip;
for (genvar y=0;y<128;y++) begin : G_COLLAR_ROW
    localparam int SOURCE_ROW=y==0 ? 1 : y;
    wire source_slot=y==0 ? !dp_slot : dp_slot;
    wire fire=collar_full && dp_row==SOURCE_ROW;
    for (genvar tap=0;tap<3;tap++) begin : G_TAP
        localparam int ID=128*tap+y;
        wire [7:0] x=tap==0 ? 8'd0 : checkpoint_boundary-8'(3-tap);
        assign collar_write[ID]=collar_restore || (fire && dp_column==(tap==0 ? 8'd0 : checkpoint_boundary-8'd24));
        assign collar_data[8*ID+:8]=collar_restore ? collar_parked[8*ID+:8] : pixels[source_slot][x];
    end
end
for (genvar x=0;x<92;x++) begin : G_COLLAR_PARK
    assign collar_parked[16*x+:16]=costs[96+x];
    assign collar_parked[8*(184+x)+:8]=pixels[0][96+x];
    assign collar_parked[8*(276+x)+:8]=pixels[1][96+x];
end
for (genvar x=0;x<5;x++)
    assign collar_parked[8*(368+x)+:8]=pixels[0][91+x];
for (genvar x=0;x<11;x++)
    assign collar_parked[8*(373+x)+:8]=pixels[1][84+x];

assign collar_wrap=collar_live[8*int'(dp_row)+:8];
assign collar_guard_left=collar_live[8*(128+int'(dp_row))+:8];
assign collar_left=collar_live[8*(256+int'(dp_row))+:8];
assign collar_upper=collar_live[8*(256+int'(checkpoint_previous_row))+:8];
