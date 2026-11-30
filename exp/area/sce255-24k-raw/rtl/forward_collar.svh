// A certified skip keeps the FULL source's logical columns 0, B-2 and
// B-1 intact. The same 384 byte slots serve either prefix length.
wire [3071:0] collar_live, collar_parked, collar_data;
wire [383:0] collar_write;
wire collar_restore=cut_retire && (next_skip || next_mirror);
wire collar_full=map_input_ready && !checkpoint_skip && !checkpoint_mirror && !epoch_mirror;
// SCE302: a FULL mirror epoch fills the same 384 bytes with its column-E record instead:
// row y in 1..127 = {M[7:0]}, {m-bit, M[14:8]}, {tag-E+16, dir}; row 0 = right-side
// bottom minimum {v[7:0]}, {0, v[14:8]}, {x}. At each terminal row the tap1 bit 7 of
// rows 16b+6..16b+15 takes {m2, md} (read-modify-write of their already stored low bits).
wire mirror_full=map_input_ready && !checkpoint_skip && !checkpoint_mirror && epoch_mirror;
wire mirror_rec=mirror_full && dp_row!=0 && dp_column==mirror_e;
wire mirror_term=mirror_rec && dp_row[3:0]==0;
wire mirror_bot=mirror_full && dp_row==127 && dp_column>=mirror_e;
// SCE318 B: tap2 and the m-bits use the T+2 tags with the packet (pk2.rec/term/row/dirs).
wire [7:0] mirror_tagoff=late_tags[7:0]-mirror_e+8'd16;
logic [4:0] mirror_md_now, mirror_m2_now;
always_comb begin
    mirror_md_now=0; mirror_m2_now=0;
    for (int lane=0;lane<16;lane++)
        if (int'(mirror_e)+lane<int'(width)) begin
            if (int'(mirror_e)+lane+int'(late_tags[8*lane+:8])<2*int'(mirror_e)) mirror_md_now++;
            if (int'(mirror_e)+lane+int'(late_tags[8*lane+:8])<2*int'(mirror_e)+16) mirror_m2_now++;
        end
end
wire [9:0] mirror_mbits={mirror_m2_now,mirror_md_now};
wire [22:0] mirror_rmin_old={collar_live[8*128+:7],collar_live[0+:8],collar_live[8*256+:8]};
wire [23:0] mirror_rmin_new=(dp_column==mirror_e || min_tree[0]<{1'b0,mirror_rmin_old}) ?
                            min_tree[0] : {1'b0,mirror_rmin_old};
for (genvar y=0;y<128;y++) begin : G_COLLAR_ROW
    localparam int SOURCE_ROW=y==0 ? 1 : y;
    wire source_slot=y==0 ? !dp_slot : dp_slot;
    wire fire=collar_full && dp_row==SOURCE_ROW;
    for (genvar tap=0;tap<3;tap++) begin : G_TAP
        localparam int ID=128*tap+y;
        wire [7:0] x=tap==0 ? 8'd0 : checkpoint_boundary-8'(3-tap);
        localparam int MBIT=y%16>=6 ? y%16-6 : 0;
        wire m_rec=tap==2 ? pk2.rec && pk2.row==y : mirror_rec && dp_row==y;
        wire m_bit=tap==1 && y%16>=6 && y<=111 && pk2.term && pk2.row==16*(y/16+1);
        wire m_row0=y==0 && mirror_bot;
        wire [7:0] m_data=y==0 ? (tap==0 ? mirror_rmin_new[15:8] : tap==1 ? {1'b0,mirror_rmin_new[22:16]} : mirror_rmin_new[7:0]) :
                          m_bit ? {mirror_mbits[MBIT],collar_live[8*ID+:7]} :
                          tap==0 ? dp_value[0][7:0] : tap==1 ? {1'b0,dp_value[0][14:8]} :
                          {mirror_tagoff[5:0],pk2.dirs};
        assign collar_write[ID]=collar_restore || (fire && dp_column==(tap==0 ? 8'd0 : checkpoint_boundary-8'd24)) ||
                                m_rec || m_bit || m_row0;
        assign collar_data[8*ID+:8]=collar_restore ? collar_parked[8*ID+:8] :
                                    (m_rec || m_bit || m_row0) ? m_data :
                                    tap==0 ? pixels[source_slot][0] :
                                    checkpoint_wide ? pixels[source_slot][117+tap] : pixels[source_slot][93+tap];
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

// SCE302 readers of the epoch record. During BT the record is parked in the scan arrays.
wire [3071:0] mirror_rec_src=(state==G4_START || !cone_phase) ? collar_live : collar_parked;
for (genvar b=0;b<7;b++) begin : G_MIRROR_COUNT
    for (genvar i=0;i<10;i++) begin : G_BIT
        assign mirror_count[10*b+i]=mirror_rec_src[8*(128+16*b+6+i)+7];
    end
end
assign mirror_right_min={1'b0,mirror_rec_src[8*128+:7],mirror_rec_src[0+:8],mirror_rec_src[8*256+:8]-mirror_k};
// A mirror table keeps the epoch's bytes q' in [2E-16, 2E+16): its right-side bits are those at
// or above E + tag(16(b+1), E); the live left bits (frontier staging, pixels[1][4+8b+j]) are ORed in.
wire [7:0] mirror_live_px [0:7][0:3];
for (genvar b=0;b<8;b++) begin : G_MIRROR_LIVE
    for (genvar j=0;j<4;j++) begin : G_J
        if (b<7) assign mirror_live_px[b][j]=pixels[1][4+8*b+j];
        else assign mirror_live_px[b][j]=8'd0;
    end
end
function automatic logic [7:0] mirror_patch(input logic [7:0] raw, input int k, input logic [2:0] band_id);
    logic [7:0] fixed_byte, live;
    int j, qoff;
    begin
        fixed_byte=raw;
        j=k-(int'(mirror_e)/4-2);
        if (band_id<7 && j>=0 && j<4) begin
            qoff=int'(mirror_rec_src[8*(256+16*(int'(band_id)+1))+2+:6]);
            live=mirror_live_px[band_id][j[1:0]];
            for (int bit_no=0;bit_no<8;bit_no++)
                fixed_byte[bit_no]=(raw[bit_no] && 8*j+bit_no>=qoff) || live[bit_no];
        end
        return fixed_byte;
    end
endfunction
