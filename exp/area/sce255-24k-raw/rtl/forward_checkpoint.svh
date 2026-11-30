// The full epoch supplies the unchanged left frontier of a subsequent skip.
// The parent qualifies skip with its seam/RAW ownership rules, supplies
// checkpoint_tags from the live writer, and retries a rejected pass in full.
logic checkpoint_full_valid;
// Valid widths lie in 156..188, which all have upper bits 10.
logic [5:0] checkpoint_epoch_low;
wire [7:0] checkpoint_epoch_width={2'b10,checkpoint_epoch_low};
wire [2031:0] checkpoint_staging;
wire [15:0] checkpoint_ck95 [1:127];
// Scan-owned copies live only until another full scan or frame supersedes
// them. Skip never updates costs below 96 or pixels in the range 4..69.
for (genvar y=1;y<=127;y++) begin : G_CK_SCAN_WORD
    if (y<=94) assign checkpoint_ck95[y]=costs[y-1];
    else begin
        localparam int X=4+2*(y-95);
        assign checkpoint_ck95[y]={pixels[0][X+1],pixels[0][X]};
    end
end
wire [581:0] checkpoint_frontier_staging;
wire [63:0] checkpoint_f_write_mask, checkpoint_f_write_data;
wire [583:0] checkpoint_frontier;
wire [63:0] checkpoint_f95 [0:7];
wire [5:0] checkpoint_s_bias [0:6];
wire [3:0] checkpoint_d [0:6];
wire [31:0] checkpoint_r [0:6];
// Up to three pending cuts map stored rank 94 no lower than x91. The
// wrap quartet can populate only x0..3; all selected cells below lie
// strictly between the two live ranges in both scan slots.
for (genvar n=0;n<73;n++)
    assign checkpoint_frontier[8*n+:8]=pixels[1][4+n];
for (genvar b=0;b<8;b++) begin
    assign checkpoint_f95[b]=checkpoint_frontier[64*b+:64];
    if (b<7) begin
        assign checkpoint_s_bias[b]=checkpoint_frontier[512+10*b+:6];
        assign checkpoint_d[b]=checkpoint_frontier[518+10*b+:4];
    end
end
for (genvar n=0;n<28;n++) begin : G_R_SCAN_BYTE
    if (n<21) assign checkpoint_r[n/4][8*(n%4)+:8]=pixels[0][70+n];
    else assign checkpoint_r[n/4][8*(n%4)+:8]=pixels[1][77+n-21];
end
logic [6:0] checkpoint_r_valid;
logic [5:0] checkpoint_r_low;
wire [7:0] checkpoint_r_width={2'b10,checkpoint_r_low};
wire [7:0] checkpoint_last_f96; // pre-edge MAP history, overwritten only by the next accepted x96 group

wire [6:0] checkpoint_previous_row=dp_row-1'b1;
wire [2:0] checkpoint_band=checkpoint_previous_row[6:4];
wire [3:0] checkpoint_depth=dp_row[3:0]; // zero is the sixteenth accepted row
wire checkpoint_full_g3=map_input_ready && !checkpoint_skip && !checkpoint_mirror && dp_column==checkpoint_boundary-8'd24;
wire checkpoint_skip_g4=map_input_ready && checkpoint_skip && dp_column==checkpoint_boundary;
wire [7:0] checkpoint_tag95=late_tags[23*8+:8]; // SCE318 B: the T+2 group's (pk2)

function automatic integer checkpoint_f_offset(input integer depth);
    integer offset;
    begin
        offset=0;
        for (integer d=1;d<depth;d=d+1) offset=offset+$clog2(2*d+1);
        return offset;
    end
endfunction

// A depth-d tag differs from the last retained column by at most d. The 15 fields occupy 64
// bits per band. The final band has 15 rows, so it has no terminal S or D.
wire [63:0] checkpoint_fields=checkpoint_f95[checkpoint_band];
wire [7:0] checkpoint_tag_at_depth [0:15];
assign checkpoint_tag_at_depth[0]=checkpoint_boundary-8'd1;
for (genvar dep=1;dep<=15;dep=dep+1) begin : G_CHECKPOINT_DEPTH
    localparam integer OFF=checkpoint_f_offset(dep);
    localparam integer BITS=$clog2(2*dep+1);
    assign checkpoint_tag_at_depth[dep]=8'(int'(checkpoint_boundary)-1-dep+int'(checkpoint_fields[OFF+:BITS]));
    // SCE318 B: written at T+2 from the packet (pk2.g3), with the T+2 tags.
    assign checkpoint_f_write_mask[OFF+:BITS]={BITS{pk_depth==dep}};
    assign checkpoint_f_write_data[OFF+:BITS]=BITS'(int'(checkpoint_tag95)-int'(pk_boundary)+1+dep);
end
wire [7:0] checkpoint_prev_tag95=checkpoint_tag_at_depth[checkpoint_previous_row[3:0]];
wire [7:0] checkpoint_this_tag95=checkpoint_depth!=0 ?
                     checkpoint_tag_at_depth[checkpoint_depth] :
                     (checkpoint_band<7 ? checkpoint_boundary-8'd17+checkpoint_s_bias[checkpoint_band] : 8'd0);

// At every x the U candidate bounds M(y,x) by 255*y. For y<=127, the
// low 15 bits are lossless. Store the full DP's actual R-winner bit as well.
wire [15:0] checkpoint_prev_cost95=dp_row<=1 ? 16'd0 :
                    {1'b0,checkpoint_ck95[checkpoint_previous_row][15:1]};
wire [15:0] checkpoint_row_ck=dp_row!=0 ? checkpoint_ck95[dp_row] : 16'b0;
wire [15:0] checkpoint_prior96=dp_row==1 ? 16'd0 :
                                (checkpoint_wide ? costs[120] : costs[96]);
wire [7:0] checkpoint_right_pixel=checkpoint_wide ? pixels[dp_slot][120] : pixels[dp_slot][96];
wire [16:0] checkpoint_right_cost={1'b0,checkpoint_prior96}+
                   {9'b0,abs_diff(collar_upper,checkpoint_right_pixel)}+
                   {9'b0,abs_diff(collar_guard_left,checkpoint_right_pixel)};
wire [7:0] checkpoint_prev_f96=checkpoint_depth==1 ? checkpoint_boundary : checkpoint_last_f96;
// U,L precede R on a tie. A retained R direction must also lead to the
// same ancestor at the band boundary; equal costs alone do not prove that.
// SCE318 B: the writer's history of row y-1 lands one edge later, so o_prev_f96 is compared
// one cycle after the boundary group is offered (registered checkpoint_bad: the restart fires at
// T+1, the bad group is accepted at T and its packet dropped). Every other term is sampled at T.
wire checkpoint_bad_at=checkpoint_skip && dp_valid && dp_column==checkpoint_boundary;
wire checkpoint_bad_now=checkpoint_bad_at &&
                   (!checkpoint_full_valid || checkpoint_epoch_width<=width ||
                    (checkpoint_row_ck[0] ?
                       (checkpoint_right_cost!={2'b0,checkpoint_row_ck[15:1]} ||
                        (checkpoint_depth==1 && checkpoint_boundary!=checkpoint_this_tag95)) :
                        checkpoint_right_cost<{2'b0,checkpoint_row_ck[15:1]}));
wire checkpoint_bad_f96=checkpoint_bad_at && checkpoint_full_valid && checkpoint_epoch_width>width &&
                        checkpoint_row_ck[0] && checkpoint_depth!=1;
logic ck_bad_now_r, ck_bad_f96_r, ck_bad_fused_r;
logic [7:0] ck_this_tag_r;
`ifdef SCE319_B_SHIM
logic [7:0] ck_f96_r;   // writer A: history is already current at T
always_ff @(posedge i_clk) ck_f96_r<=checkpoint_last_f96;
wire [7:0] ck_f96=ck_f96_r;
`else
wire [7:0] ck_f96=checkpoint_last_f96;
`endif
always_ff @(posedge i_clk) begin
    if (i_rst || i_start || checkpoint_restart) begin
        ck_bad_now_r<=0;
        ck_bad_f96_r<=0;
    end else begin
        ck_bad_now_r<=checkpoint_bad_now;
        ck_bad_f96_r<=checkpoint_bad_f96;
    end
    ck_bad_fused_r<=fused_wb;
    ck_this_tag_r<=checkpoint_this_tag95;
end
wire checkpoint_bad=ck_bad_now_r || (ck_bad_f96_r && ck_f96!=ck_this_tag_r);

logic [3:0] checkpoint_next_d;
logic [31:0] checkpoint_next_r;
always_comb begin
    checkpoint_next_d=0;
    for (int lane=16;lane<24;lane=lane+1)
        if (lane+int'(late_tags[8*lane+:8])>=int'(pk_boundary)+24)
            checkpoint_next_d=checkpoint_next_d+1'b1;
    checkpoint_next_r=0;
    for (int lane=0;lane<16;lane=lane+1) begin
        int bit_pos;
        bit_pos=lane+int'(late_tags[8*lane+:8])+16-int'(pk_boundary);
        if (bit_pos>=0 && bit_pos<32) checkpoint_next_r[bit_pos]=1;
    end
end

always @(posedge i_clk) begin
    if (i_rst || i_start || checkpoint_restart) begin
        checkpoint_full_valid<=0;
        checkpoint_r_valid<=0;
    end else begin
        if (map_input_ready && dp_row==1 && !checkpoint_mirror && dp_column==(checkpoint_skip ? checkpoint_boundary : 0)) begin
            checkpoint_r_valid<=0;
            if (checkpoint_skip) checkpoint_r_low<=width[5:0];
            else checkpoint_full_valid<=0;
        end
        if (checkpoint_skip_g4 && checkpoint_depth==0 && checkpoint_band<7)
            checkpoint_r_valid[checkpoint_band]<=1;
        // Seven physical tables must have drained before the epoch can
        // authorize any future skip. Width uniquely identifies this cut.
        if (state==MAP_START && map_idle && !checkpoint_skip && !checkpoint_mirror) begin
            checkpoint_full_valid<=1;
            checkpoint_epoch_low<=width[5:0];
        end
    end
end

// A gap bit keeps the old left side through S, then unions the live R mask.
// B96 patches C12/C13 across bytes 54/55; B120 patches C15/C16 in
// bits 70..79, preserving bits 64..69 from the full-epoch SRAM byte.
function automatic logic [7:0] checkpoint_patch(
    input logic [7:0] raw,input int k,input logic [2:0] band_id);
    logic [31:0] right_mask;
    logic [7:0] limit_q, fixed_byte;
    logic [4:0] code_p,code_next;
    int first_byte;
    begin
        fixed_byte=raw;
        if (checkpoint_skip && checkpoint_full_valid && band_id<7 &&
            checkpoint_r_valid[band_id] && checkpoint_r_width==width) begin
            right_mask=checkpoint_r[band_id];
            limit_q=(checkpoint_wide ? 8'd222 : 8'd174)+checkpoint_s_bias[band_id];
            first_byte=checkpoint_wide ? 28 : 22;
            if (k>=first_byte && k<first_byte+4) begin
                for (int bit_no=0;bit_no<8;bit_no++)
                    fixed_byte[bit_no]=(raw[bit_no] && int'(limit_q)>=8*k+bit_no) ||
                                       right_mask[8*(k-first_byte)+bit_no];
            end else begin
                code_p=5'(8-int'(checkpoint_d[band_id])+$countones(right_mask[15:0]));
                code_next=5'($countones(right_mask));
                if (checkpoint_wide) begin
                    if (k==56) fixed_byte={code_p[1:0],raw[5:0]};
                    if (k==57) fixed_byte={code_next,code_p[4:2]};
                end else begin
                    if (k==54) fixed_byte={code_p[0],raw[6:0]};
                    if (k==55) fixed_byte={code_next[3:0],code_p[4:1]};
                end
            end
        end
        return fixed_byte;
    end
endfunction
