// C19 reverse pass. The start edge is logical t=-4 and accepts the first
// parent read. Requests for the next edge use the current cut's new x.
// The parent and history grants are exclusive to this controller while busy.
module sce79_traceback (
    input  wire         i_clk,
    input  wire         i_rst,
    input  wire         i_start,
    input  wire [5:0]   i_epoch,
    input  wire [7:0]   i_width,
    input  wire [7:0]   i_bottom_x,
    input  wire [255:0] i_bottom_old,
    output reg          o_busy,
    output reg          o_done,
    output reg          o_fault,
    output reg  [255:0] o_top,
    output wire         o_cut_valid,
    output wire [6:0]   o_cut_row,
    output wire [7:0]   o_cut_x,
    output reg          o_parent_valid,
    input  wire         i_parent_ready,
    output reg  [5:0]   o_parent_pair,
    output reg  [3:0]   o_parent_half,
    input  wire         i_parent_q_valid,
    input  wire [5:0]   i_parent_q_pair,
    input  wire [3:0]   i_parent_q_half,
    input  wire [23:0]  i_parent_q_even,
    input  wire [23:0]  i_parent_q_odd,
    output reg          o_history_valid,
    input  wire         i_history_ready,
    output reg          o_history_write,
    output reg  [5:0]   o_history_pair,
    output reg  [127:0] o_history_data,
    input  wire         i_history_q_valid,
    input  wire [5:0]   i_history_q_pair,
    input  wire [127:0] i_history_q_data
);
    reg [7:0] phase; // t + 4
    reg [5:0] epoch;
    reg [7:0] width, x;
    reg [255:0] old_cols, below_cols;
    wire starting = !i_rst && !o_busy && i_start;
    wire requesting = !i_rst && (starting || (o_busy && phase < 139));
    wire [7:0] req_phase = o_busy ? phase+8'd1 : 8'd0;
    assign o_cut_valid = o_busy && phase >= 4 && phase <= 131;
    assign o_cut_row = 7'd3 - phase[6:0]; // 131 - phase, modulo 128
    assign o_cut_x = x;

    // For x in 0..187, (171*x)>>11 is exactly floor(x/12).
    function automatic [3:0] half_index(input [7:0] column);
        reg [15:0] value, product;
        begin
            value = {8'b0, column};
            product = ((value << 7) + (value << 5)) +
                      ((value << 3) + (value << 1) + value);
            half_index = product[14:11];
        end
    endfunction

    reg [3:0] parent_valid;
    reg [5:0] parent_pair [0:3];
    reg [3:0] parent_half [0:3];
    reg [23:0] parent_even [0:3], parent_odd [0:3];
    wire [3:0] cut_half = half_index(x);
    wire [3:0] cut_lane = x[3:0] - {cut_half[1:0], 2'b00} -
                                       {cut_half[0], 3'b000}; // x - 12*cut_half mod 16
    wire [5:0] cut_pair = o_cut_row[6:1];
    wire [1:0] cut_slot = {cut_pair[0], cut_half[0]};
    wire [1:0] parent_q_slot = {i_parent_q_pair[0], i_parent_q_half[0]};
    wire parent_bypass = i_parent_q_valid && i_parent_q_pair == cut_pair &&
                          i_parent_q_half == cut_half;
    wire parent_hit = parent_bypass || (parent_valid[cut_slot] &&
                         parent_pair[cut_slot] == cut_pair && parent_half[cut_slot] == cut_half);
    wire [23:0] cut_parents = o_cut_row[0] ?
        (parent_bypass ? i_parent_q_odd : parent_odd[cut_slot]) :
        (parent_bypass ? i_parent_q_even : parent_even[cut_slot]);
    wire [1:0] direction = cut_parents[2*cut_lane +: 2];
    wire [7:0] after_x = direction == 1 ? x-8'd1 : direction == 2 ? x+8'd1 : x;

    reg second_valid;
    reg [5:0] second_pair;
    reg [3:0] second_half;
    wire [7:0] center = starting ? i_bottom_x : o_cut_valid ? after_x : x;
    wire [7:0] active_width = starting ? i_width : width;
    wire [7:0] distance = req_phase < 4 ? req_phase : 8'd4;
    wire [7:0] lo_col = center <= distance ? 8'd0 : center-distance-8'd1;
    wire [7:0] hi_col = center+distance+8'd1 >= active_width ?
                        active_width-8'd1 : center+distance+8'd1;
    wire [3:0] low_half = half_index(lo_col);
    wire [3:0] high_half = half_index(hi_col);
    wire [7:0] future_row = 8'd127 - req_phase;
    wire primary = requesting && !req_phase[0] && req_phase <= 126;

    reg old_q_valid;
    reg [5:0] old_q_pair;
    reg [127:0] old_q_data;
    wire [127:0] old_pair = i_history_q_valid ? i_history_q_data : old_q_data;
    wire [5:0] old_pair_num = i_history_q_valid ? i_history_q_pair : old_q_pair;
    wire [63:0] old_row = o_cut_row[0] ? old_pair[127:64] : old_pair[63:0];

    wire [5:0] rank_tree [0:62];
    wire [5:0] rank = rank_tree[0];
    wire [7:0] insertion = x + {2'b0, rank};
    wire [255:0] next_old_cols, new_cols;
    wire [63:0] new_history;
    for (genvar idx = 0; idx < 32; idx = idx + 1) begin : ranks
        localparam [8:0] INDEX = idx;
        wire [7:0] old_col = old_cols[8*idx +: 8];
        wire [7:0] preceding;
        if (idx == 0)
            assign preceding = 8'd0;
        else
            assign preceding = old_cols[8*(idx-1) +: 8];
        assign rank_tree[31+idx] = {5'b0, INDEX < {3'b0, epoch} &&
                                           {1'b0, old_col} <= {1'b0, x}+INDEX};
        assign new_cols[8*idx +: 8] = INDEX > {3'b0, epoch} ? 8'd0 :
            INDEX == {3'b0, rank} ? insertion : INDEX < {3'b0, rank} ? old_col : preceding;

        wire [1:0] old_step = old_row[2*idx +: 2];
        assign next_old_cols[8*idx +: 8] = old_step == 0 ? old_col+8'd1 :
                                                   old_step == 2 ? old_col-8'd1 : old_col;
        wire [7:0] above = new_cols[8*idx +: 8];
        wire [7:0] below = below_cols[8*idx +: 8];
        assign new_history[2*idx +: 2] = INDEX > {3'b0, epoch} ? 2'd0 :
            below < above ? 2'd0 : below > above ? 2'd2 : 2'd1;
    end
    for (genvar adder = 0; adder < 31; adder = adder + 1) begin : rank_add
        assign rank_tree[adder] = rank_tree[2*adder+1] + rank_tree[2*adder+2];
    end
    // At write time logical t=9+2j, the two row histories generated at
    // t=1+2j and 2+2j occupy stages 6 and 5. The last even row is zero.
    reg [63:0] history_delay [0:6];
    reg [6:0] history_delay_valid;
    wire [7:0] read_index = req_phase - 8'd2;
    wire [7:0] write_index = req_phase - 8'd13;
    wire [7:0] read_pair_desc = 8'd63 - (read_index >> 1);
    wire [7:0] write_pair_desc = 8'd63 - (write_index >> 1);

    always @* begin
        o_parent_valid = primary || (requesting && req_phase[0] && second_valid);
        o_parent_pair = primary ? future_row[6:1] : second_pair;
        o_parent_half = primary ? low_half : second_half;
        o_history_valid = 0;
        o_history_write = 0;
        o_history_pair = '0;
        o_history_data = '0;
        if (requesting && !req_phase[0] && req_phase >= 2 && req_phase <= 128 && epoch != 0) begin
            o_history_valid = 1;
            o_history_pair = read_pair_desc[5:0];
        end
        if (requesting && req_phase[0] && req_phase >= 13) begin
            o_history_valid = 1;
            o_history_write = 1;
            o_history_pair = write_pair_desc[5:0];
            o_history_data = {history_delay[6], o_history_pair == 0 ? 64'd0 : history_delay[5]};
        end
    end

    integer step;
    always @(posedge i_clk) begin
        if (i_rst) begin
            o_busy <= 0;
            o_done <= 0;
            o_fault <= 0;
            phase <= 0;
            epoch <= 0;
            old_q_valid <= 0;
            parent_valid <= '0;
            second_valid <= 0;
            history_delay_valid <= '0;
        end else begin
            o_done <= 0;
            if (requesting) begin
                second_valid <= primary && low_half != high_half;
                second_pair <= future_row[6:1];
                second_half <= high_half;
                if ((o_parent_valid && !i_parent_ready) ||
                    (o_history_valid && !i_history_ready) ||
                    (primary && high_half-low_half > 1) ||
                    (o_history_write && (!history_delay_valid[6] ||
                                        (o_history_pair != 0 && !history_delay_valid[5]))))
                    o_fault <= 1;
            end
            if (starting) begin
                o_busy <= 1;
                phase <= 0;
                epoch <= i_epoch;
                width <= i_width;
                x <= i_bottom_x;
                old_cols <= i_bottom_old;
                old_q_valid <= 0;
                parent_valid <= '0;
                history_delay_valid <= '0;
                if (i_epoch >= 32 || i_width != 8'd188-{2'b0, i_epoch} || i_bottom_x >= i_width)
                    o_fault <= 1;
            end else if (o_busy) begin
                if (i_parent_q_valid) begin
                    parent_valid[parent_q_slot] <= 1;
                    parent_pair[parent_q_slot] <= i_parent_q_pair;
                    parent_half[parent_q_slot] <= i_parent_q_half;
                    parent_even[parent_q_slot] <= i_parent_q_even;
                    parent_odd[parent_q_slot] <= i_parent_q_odd;
                end
                if (i_history_q_valid) begin
                    old_q_valid <= 1;
                    old_q_pair <= i_history_q_pair;
                    old_q_data <= i_history_q_data;
                end
                if (o_cut_valid) begin
                    x <= after_x;
                    below_cols <= new_cols;
                    if (epoch != 0 && o_cut_row != 0)
                        old_cols <= next_old_cols;
                    if (o_cut_row == 0)
                        o_top <= new_cols;
                    if (!parent_hit || direction == 3 || after_x >= width ||
                        (epoch != 0 && o_cut_row != 0 &&
                         (!(i_history_q_valid || old_q_valid) || old_pair_num != cut_pair)))
                        o_fault <= 1;
                end
                history_delay[0] <= new_history;
                for (step = 1; step <= 6; step = step + 1)
                    history_delay[step] <= history_delay[step-1];
                history_delay_valid <= {history_delay_valid[5:0], o_cut_valid && phase > 4};

                if (phase == 138) begin
                    o_busy <= 0;
                    o_done <= 1;
                end else begin
                    phase <= phase+8'd1;
                end
            end
        end
    end
endmodule
