// C19 checkerboard parent store. Slice these ports onto native banks 19..23.
// Directions use U=0, L=1, R=2. A read yields both rows of one 12-lane half.
module sce79_parent_halves (
    input  wire        i_clk,
    input  wire        i_rst,
    input  wire        i_wr_valid,
    output wire        o_wr_ready,
    input  wire [6:0]  i_wr_row,
    input  wire [2:0]  i_wr_chunk,
    input  wire [47:0] i_wr_parents,
    input  wire        i_read_mode,
    input  wire        i_rd_valid,
    output wire        o_rd_ready,
    input  wire [5:0]  i_rd_pair,
    input  wire [3:0]  i_rd_half,
    output wire        o_rd_valid,
    output wire [5:0]  o_rd_pair,
    output wire [3:0]  o_rd_half,
    output wire [23:0] o_even_parents,
    output wire [23:0] o_odd_parents,
    input  wire [4:0]  i_bank_ready,
    output reg  [4:0]  o_bank_valid,
    output reg  [4:0]  o_bank_write,
    output reg  [49:0] o_bank_addr,
    output reg  [39:0] o_bank_data,
    output reg  [49:0] o_bank_tag,
    input  wire [4:0]  i_bank_rsp_valid,
    input  wire [39:0] i_bank_rsp_data,
    input  wire [49:0] i_bank_rsp_tag
);
    function automatic [2:0] encode(input [1:0] left, input [1:0] right);
        case ({left, right})
            4'b0000: encode = 3'd0;
            4'b0001: encode = 3'd1;
            4'b0010: encode = 3'd2;
            4'b0100: encode = 3'd3;
            4'b0101: encode = 3'd4;
            4'b0110: encode = 3'd5;
            4'b1000: encode = 3'd6;
            4'b1010: encode = 3'd7;
            default: encode = 3'bxxx;
        endcase
    endfunction

    function automatic [3:0] decode(input [2:0] code);
        case (code)
            3'd0: decode = 4'b0000;
            3'd1: decode = 4'b0100;
            3'd2: decode = 4'b1000;
            3'd3: decode = 4'b0001;
            3'd4: decode = 4'b0101;
            3'd5: decode = 4'b1001;
            3'd6: decode = 4'b0010;
            3'd7: decode = 4'b1010;
            default: decode = 4'bxxxx;
        endcase
    endfunction

    wire [17:0] half0, half1;
    for (genvar pair_lane = 0; pair_lane < 6; pair_lane = pair_lane + 1) begin : encode_lanes
        assign half0[3*pair_lane +: 3] =
            encode(i_wr_parents[4*pair_lane +: 2], i_wr_parents[4*pair_lane+2 +: 2]);
        assign half1[3*pair_lane +: 3] =
            encode(i_wr_parents[24+4*pair_lane +: 2], i_wr_parents[24+4*pair_lane+2 +: 2]);
    end
    // The low halves go to opposite pairs of SRAMs. Keep the high nibble
    // of each even-row chunk until the matching odd row can update bank 23.
    reg [7:0] even_pending;
    reg [3:0] even_high [0:7];
    reg [5:0] even_pair [0:7];
    wire [3:0] wr_high = {half1[17:16], half0[17:16]};
    wire wr_odd = i_wr_row[0];
    wire [5:0] wr_pair = i_wr_row[6:1];
    wire [9:0] addr0 = {wr_pair, i_wr_chunk, 1'b0};
    wire [9:0] addr1 = {wr_pair, i_wr_chunk, 1'b1};
    wire [9:0] addr_hi = {1'b0, wr_pair, i_wr_chunk};
    wire matching_even = even_pending[i_wr_chunk] && even_pair[i_wr_chunk] == wr_pair;
    assign o_wr_ready = !i_rst && !i_read_mode && (&i_bank_ready[3:0]) &&
                        (wr_odd ? (i_bank_ready[4] && matching_even)
                                : !even_pending[i_wr_chunk]);
    assign o_rd_ready = !i_rst && i_read_mode && (even_pending == '0) && (&i_bank_ready);

    always @(posedge i_clk) begin
        if (i_rst) begin
            even_pending <= '0;
        end else if (i_wr_valid && o_wr_ready) begin
            even_pending[i_wr_chunk] <= !wr_odd;
            if (!wr_odd) begin
                even_high[i_wr_chunk] <= wr_high;
                even_pair[i_wr_chunk] <= wr_pair;
            end
        end
    end

    always @* begin
        o_bank_valid = '0;
        o_bank_write = '0;
        o_bank_addr = '0;
        o_bank_data = '0;
        o_bank_tag = '0;
        if (i_rd_valid && o_rd_ready) begin
            o_bank_valid = 5'b11111;
            o_bank_addr = {{1'b0, i_rd_pair, i_rd_half[3:1]}, {4{{i_rd_pair, i_rd_half}}}};
            o_bank_tag = {5{{i_rd_pair, i_rd_half}}};
        end else if (i_wr_valid && o_wr_ready) begin
            o_bank_valid = {wr_odd, 4'b1111};
            o_bank_write = o_bank_valid;
            o_bank_addr = {addr_hi, {2{wr_odd ? addr0 : addr1}},
                                    {2{wr_odd ? addr1 : addr0}}};
            o_bank_data = {wr_high, even_high[i_wr_chunk],
                           wr_odd ? half0[15:0] : half1[15:0],
                           wr_odd ? half1[15:0] : half0[15:0]};
        end
    end

    // Bank 23 may return the same packed high byte for two adjacent requests.
    // The delayed half tag chooses both the low-bank group and the high bits.
    assign o_rd_valid = &i_bank_rsp_valid;
    assign {o_rd_pair, o_rd_half} = i_bank_rsp_tag[9:0];
    wire [15:0] even_low = o_rd_half[0] ? i_bank_rsp_data[31:16] : i_bank_rsp_data[15:0];
    wire [15:0] odd_low = o_rd_half[0] ? i_bank_rsp_data[15:0] : i_bank_rsp_data[31:16];
    wire [17:0] even_half = {i_bank_rsp_data[32 + 2*o_rd_half[0] +: 2], even_low};
    wire [17:0] odd_half = {i_bank_rsp_data[36 + 2*o_rd_half[0] +: 2], odd_low};
    for (genvar parent_pair = 0; parent_pair < 6; parent_pair = parent_pair + 1) begin : decode_lanes
        assign o_even_parents[parent_pair*4 +: 4] = decode(even_half[parent_pair*3 +: 3]);
        assign o_odd_parents[parent_pair*4 +: 4] = decode(odd_half[parent_pair*3 +: 3]);
    end

`ifndef SYNTHESIS
    always @(posedge i_clk) begin
        if (!i_rst && i_wr_valid && o_wr_ready &&
            (((^half0) === 1'bx) || ((^half1) === 1'bx)))
            $fatal(1, "invalid C19 parent pair accepted row=%0d chunk=%0d", i_wr_row, i_wr_chunk);
        if (!i_rst && ((|i_bank_rsp_valid) !== (&i_bank_rsp_valid)))
            $fatal(1, "partial parent read response");
        if (!i_rst && o_rd_valid && (i_bank_rsp_tag !== {5{i_bank_rsp_tag[9:0]}}))
            $fatal(1, "parent bank read response association mismatch");
    end
`endif
endmodule
