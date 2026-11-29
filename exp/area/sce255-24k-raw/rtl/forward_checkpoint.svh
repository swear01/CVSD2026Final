// The full epoch supplies the unchanged left frontier of a subsequent skip.
// The parent qualifies skip with its seam/RAW ownership rules, supplies
// checkpoint_tags from the live writer, and retries a rejected pass in full.
logic checkpoint_full_valid;
logic [7:0] checkpoint_epoch_width;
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
logic [7:0] checkpoint_r_width;
wire [7:0] checkpoint_last_f96; // pre-edge MAP history, overwritten only by the next accepted x96 group

wire [6:0] checkpoint_previous_row=dp_row-1'b1;
wire [2:0] checkpoint_band=checkpoint_previous_row[6:4];
wire [3:0] checkpoint_depth=dp_row[3:0]; // zero is the sixteenth accepted row
wire checkpoint_full_g3=map_input_ready && !checkpoint_skip && dp_column==72;
wire checkpoint_skip_g4=map_input_ready && checkpoint_skip && dp_column==96;
wire [7:0] checkpoint_tag95=checkpoint_tags[23*8+:8];

function automatic integer checkpoint_f_offset(input integer depth);
    integer offset;
    begin
        offset=0;
        for (integer d=1;d<depth;d=d+1) offset=offset+$clog2(2*d+1);
        return offset;
    end
endfunction

// A depth-d tag differs from 95 by at most d. The 15 fields occupy 64
// bits per band. The final band has 15 rows, so it has no terminal S or D.
wire [63:0] checkpoint_fields=checkpoint_f95[checkpoint_band];
wire [7:0] checkpoint_tag_at_depth [0:15];
assign checkpoint_tag_at_depth[0]=95;
for (genvar dep=1;dep<=15;dep=dep+1) begin : G_CHECKPOINT_DEPTH
    localparam integer OFF=checkpoint_f_offset(dep);
    localparam integer BITS=$clog2(2*dep+1);
    assign checkpoint_tag_at_depth[dep]=8'(95-dep+int'(checkpoint_fields[OFF+:BITS]));
    assign checkpoint_f_write_mask[OFF+:BITS]={BITS{checkpoint_depth==dep}};
    assign checkpoint_f_write_data[OFF+:BITS]=BITS'(int'(checkpoint_tag95)-95+dep);
end
wire [7:0] checkpoint_prev_tag95=checkpoint_tag_at_depth[checkpoint_previous_row[3:0]];
wire [7:0] checkpoint_this_tag95=checkpoint_depth!=0 ?
                     checkpoint_tag_at_depth[checkpoint_depth] :
                     (checkpoint_band<7 ? 8'd79+checkpoint_s_bias[checkpoint_band] : 8'd0);

// At every x the U candidate bounds M(y,x) by 255*y. For y<=127, the
// low 15 bits are lossless. Store the full DP's actual R-winner bit as well.
wire [15:0] checkpoint_prev_cost95=dp_row<=1 ? 16'd0 :
                    {1'b0,checkpoint_ck95[checkpoint_previous_row][15:1]};
wire [15:0] checkpoint_row_ck=dp_row!=0 ? checkpoint_ck95[dp_row] : 16'b0;
wire [15:0] checkpoint_prior96=dp_row==1 ? 16'd0 : costs[96];
wire [16:0] checkpoint_right_cost={1'b0,checkpoint_prior96}+
                   {9'b0,abs_diff(checkpoint_upper95,pixels[dp_slot][96])}+
                   {9'b0,abs_diff(pixels[dp_slot][94],pixels[dp_slot][96])};
wire [7:0] checkpoint_prev_f96=checkpoint_depth==1 ? 8'd96 : checkpoint_last_f96;
// U,L precede R on a tie. A retained R direction must also lead to the
// same ancestor at the band boundary; equal costs alone do not prove that.
wire checkpoint_bad=checkpoint_skip && dp_valid && dp_column==96 &&
                   (!checkpoint_full_valid || checkpoint_epoch_width<=width ||
                    (checkpoint_row_ck[0] ?
                       (checkpoint_right_cost!={2'b0,checkpoint_row_ck[15:1]} ||
                        checkpoint_prev_f96!=checkpoint_this_tag95) :
                        checkpoint_right_cost<{2'b0,checkpoint_row_ck[15:1]}));

logic [3:0] checkpoint_next_d;
logic [31:0] checkpoint_next_r;
always_comb begin
    checkpoint_next_d=0;
    for (int lane=16;lane<24;lane=lane+1)
        if (72+lane+int'(checkpoint_tags[8*lane+:8])>=192)
            checkpoint_next_d=checkpoint_next_d+1'b1;
    checkpoint_next_r=0;
    for (int lane=0;lane<16;lane=lane+1) begin
        int q;
        q=96+lane+int'(checkpoint_tags[8*lane+:8]);
        if (q>=176 && q<208) checkpoint_next_r[q-176]=1;
    end
end

always @(posedge i_clk) begin
    if (i_rst || i_start || checkpoint_restart) begin
        checkpoint_full_valid<=0;
        checkpoint_r_valid<=0;
    end else begin
        if (map_input_ready && dp_row==1 && dp_column==(checkpoint_skip ? 96 : 0)) begin
            checkpoint_r_valid<=0;
            if (checkpoint_skip) checkpoint_r_width<=width;
            else checkpoint_full_valid<=0;
        end
        if (checkpoint_skip_g4 && checkpoint_depth==0 && checkpoint_band<7)
            checkpoint_r_valid[checkpoint_band]<=1;
        // Seven physical tables must have drained before the epoch can
        // authorize any future skip. Width uniquely identifies this cut.
        if (state==MAP_START && map_idle && !checkpoint_skip) begin
            checkpoint_full_valid<=1;
            checkpoint_epoch_width<=width;
        end
    end
end

// Apply only to an associated MAP Q of the current query band. Bitmap
// q<=S belongs to the retained left region. C12 and C13 are signed-prefix
// codes in the existing +8 packing (low bit of C12 lies in byte 54).
function automatic logic [7:0] checkpoint_patch(
    input logic [7:0] raw,input int k,input logic [2:0] band_id);
    logic [31:0] right_mask;
    logic [7:0] limit_q, fixed_byte;
    logic [4:0] c12,c13;
    begin
        fixed_byte=raw;
        if (checkpoint_skip && checkpoint_full_valid && band_id<7 &&
            checkpoint_r_valid[band_id] && checkpoint_r_width==width) begin
            right_mask=checkpoint_r[band_id];
            limit_q=8'd174+checkpoint_s_bias[band_id];
            case (k)
                22,23,24,25:
                    for (int bit_no=0;bit_no<8;bit_no=bit_no+1)
                        fixed_byte[bit_no]=(raw[bit_no] && int'(limit_q)>=8*k+bit_no) ||
                                           right_mask[8*(k-22)+bit_no];
                54,55: begin
                    c12=5'(8-int'(checkpoint_d[band_id])+$countones(right_mask[15:0]));
                    c13=5'($countones(right_mask));
                    fixed_byte=k==54 ? {c12[0],raw[6:0]} : {c13[3:0],c12[4:1]};
                end
                default: fixed_byte=raw;
            endcase
        end
        return fixed_byte;
    end
endfunction
