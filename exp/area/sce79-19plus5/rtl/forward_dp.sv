// C19 forward DP for one seam. Lane 0 occupies the least-significant byte.
// Submit eight original groups per row, masking deleted pixels and raw padding.
// Parents use U=0, L=1, R=2 and may be emitted out of chunk order within a row.
module sce79_forward_dp (
    input  wire         i_clk,
    input  wire         i_rst,
    input  wire         i_start,
    input  wire [7:0]   i_width,
    input  wire         i_raw_valid,
    input  wire [191:0] i_raw_pixels,
    input  wire [23:0]  i_keep,
    output wire         o_raw_ready,
    input  wire         i_parent_ready,
    output wire         o_parent_valid,
    output wire [6:0]   o_parent_y,
    output wire [2:0]   o_parent_k,
    output wire [47:0]  o_parents,
    output reg          o_done,
    output reg  [7:0]   o_bottom
);
    localparam integer DEPTH = 4;

    function automatic [7:0] distance(input [7:0] a, input [7:0] b);
        distance = a >= b ? a - b : b - a;
    endfunction

    reg active, raw_closed, waiting_drain;
    reg [7:0] width;
    reg [2:0] last_k;
    reg [6:0] raw_y;
    reg [2:0] raw_k, next_k;
    reg [4:0] carry_count;
    reg [183:0] carry;

    reg [191:0] chunks [0:DEPTH-1];
    reg [6:0] chunk_y [0:DEPTH-1];
    reg [2:0] chunk_k [0:DEPTH-1];
    reg [1:0] c_rd, c_wr;
    reg [2:0] c_count;

    reg [47:0] parents [0:DEPTH-1];
    reg [6:0] parent_y [0:DEPTH-1];
    reg [2:0] parent_k [0:DEPTH-1];
    reg [1:0] p_rd, p_wr;
    reg [2:0] p_count;
    assign o_parent_valid = active && !i_rst && p_count != 0;
    assign o_parent_y = parent_y[p_rd];
    assign o_parent_k = parent_k[p_rd];
    assign o_parents = parents[p_rd];
    wire p_pop = o_parent_valid && i_parent_ready;

    wire [1:0] c_rd_next = c_rd + 2'd1;
    wire [1:0] c_wr_next = c_wr + 2'd1;
    wire [1:0] p_wr_next = p_wr + 2'd1;
    wire [191:0] here = chunks[c_rd];
    wire [6:0] y = chunk_y[c_rd];
    wire [2:0] k = chunk_k[c_rd];
    wire final_group = k == last_k;
    wire [1:0] p_push = k == 0 ? 2'd0 : final_group ? 2'd2 : 2'd1;
    wire [2:0] p_after_pop = p_count - {2'b00, p_pop};
    wire c_pop = active && c_count != 0 && (c_count >= 2 || final_group) &&
                 (p_after_pop + {1'b0, p_push} <= 3'd4);

    // A raw group can create two chunks only at the end of its row.
    reg [375:0] joined;
    reg [5:0] joined_count;
    reg [1:0] c_push;
    reg [183:0] remaining;
    reg [4:0] remaining_count;
    always @* begin : compact
        integer i;
        joined = {192'b0, carry};
        joined_count = {1'b0, carry_count};
        for (i = 0; i < 24; i = i + 1) begin
            if (i_keep[i] && (raw_k != 7 || i < 20)) begin
                joined[8*joined_count +: 8] = i_raw_pixels[8*i +: 8];
                joined_count = joined_count + 6'd1;
            end
        end

        c_push = 2'd0;
        remaining = joined[183:0];
        remaining_count = joined_count[4:0];
        if (raw_k == 7) begin
            if (joined_count > 24)
                c_push = 2'd2;
            else if (joined_count != 0)
                c_push = 2'd1;
            remaining = '0;
            remaining_count = '0;
        end else if (joined_count >= 24) begin
            c_push = 2'd1;
            remaining = joined[375:192];
            remaining_count = joined_count[4:0] - 5'd24;
        end
    end
    wire [2:0] c_after_pop = c_count - {2'b00, c_pop};
    // Reserve the largest push for this group, so ready never depends on input data.
    wire [2:0] c_reserve = raw_k == 7 ? 3'd2 : 3'd1;
    assign o_raw_ready = active && !raw_closed && !i_rst &&
                         c_after_pop + c_reserve <= 3'd4;
    wire take = i_raw_valid && o_raw_ready;
    wire [1:0] c_pushed = take ? c_push : 2'd0;

    // In-place previous row. At the left edge of each chunk, the old M and
    // new pixel from the preceding chunk survive in two halo registers.
    reg [15:0] costs [0:7][0:23];
    reg [191:0] pixels [0:7];
    reg [15:0] last_old_m;
    reg [7:0] last_pixel, first_pixel, second_pixel, first_up;
    reg [15:0] first_m, second_m;
    reg [47:0] first_parents;

    reg [15:0] next_costs [0:23];
    reg [47:0] next_parents, completed_first;
    reg [15:0] edge_cost, reduction_cost;
    reg [7:0] reduction_x;
    reg [15:0] best_cost;
    reg [7:0] best_x;
    reg [4:0] chunk_width;

    always @* begin : compute
        integer lane;
        reg [7:0] x, left, right, up;
        reg [15:0] old_m, m_left, m_right, chosen, alt;
        reg [7:0] common;
        reg [1:0] direction;

        chunk_width = final_group ? width - (8'd24 * {5'b0, k}) : 5'd24;
        edge_cost = 16'd0;
        completed_first = first_parents;
        completed_first[1:0] = 2'd0;
        if (y != 0) begin
            common = distance(second_pixel, here[8*(chunk_width - 1) +: 8]);
            edge_cost = first_m + {8'b0, common};
            alt = second_m + {8'b0, common} + {8'b0, distance(first_up, second_pixel)};
            if (alt < edge_cost) begin
                edge_cost = alt;
                completed_first[1:0] = 2'd2;
            end
        end

        reduction_cost = k == 0 ? 16'hffff : best_cost;
        reduction_x = k == 0 ? 8'd0 : best_x;
        next_parents = '0;
        for (lane = 0; lane < 24; lane = lane + 1) begin
            x = 8'd24 * {5'b0, k} + lane;
            chosen = 16'd0;
            direction = 2'd0;
            if (y != 0 && x != 0 && lane < chunk_width) begin
                left = lane == 0 ? last_pixel : here[8*(lane - 1) +: 8];
                if (lane + 1 == chunk_width)
                    right = final_group ? first_pixel : chunks[c_rd_next][7:0];
                else
                    right = here[8*(lane + 1) +: 8];
                up = pixels[k][8*lane +: 8];
                old_m = costs[k][lane];
                m_left = lane == 0 ? last_old_m : costs[k][lane - 1];
                common = distance(right, left);
                chosen = old_m + {8'b0, common};
                alt = m_left + {8'b0, common} + {8'b0, distance(up, left)};
                if (alt < chosen) begin
                    chosen = alt;
                    direction = 2'd1;
                end
                if (x + 8'd1 < width) begin
                    m_right = lane == 23 ? costs[k + 3'd1][0] : costs[k][lane + 1];
                    alt = m_right + {8'b0, common} + {8'b0, distance(up, right)};
                    if (alt < chosen) begin
                        chosen = alt;
                        direction = 2'd2;
                    end
                end
                if (chosen < reduction_cost) begin
                    reduction_cost = chosen;
                    reduction_x = x;
                end
            end
            next_costs[lane] = chosen;
            next_parents[2*lane +: 2] = direction;
        end
        if (final_group && edge_cost <= reduction_cost) begin
            reduction_cost = edge_cost;
            reduction_x = 8'd0;
        end
    end

    integer lane;
    always @(posedge i_clk) begin
        o_done <= 1'b0;
        if (i_rst) begin
            active <= 1'b0;
            raw_closed <= 1'b0;
            waiting_drain <= 1'b0;
            o_bottom <= '0;
            c_count <= '0;
            p_count <= '0;
        end else if (i_start && !active) begin
            active <= 1'b1;
            raw_closed <= 1'b0;
            waiting_drain <= 1'b0;
            width <= i_width;
            last_k <= i_width > 8'd168 ? 3'd7 : 3'd6;
            o_bottom <= '0;
            raw_y <= '0;
            raw_k <= '0;
            next_k <= '0;
            carry <= '0;
            carry_count <= '0;
            c_wr <= '0;
            c_rd <= '0;
            c_count <= '0;
            p_wr <= '0;
            p_rd <= '0;
            p_count <= '0;
        end else if (active) begin
            c_count <= c_after_pop + {1'b0, c_pushed};
            p_count <= p_after_pop + (c_pop ? {1'b0, p_push} : 3'd0);
            if (take) begin
                carry <= remaining;
                carry_count <= remaining_count;
                if (c_push != 0) begin
                    chunks[c_wr] <= joined[191:0];
                    chunk_y[c_wr] <= raw_y;
                    chunk_k[c_wr] <= next_k;
                    if (c_push == 2) begin
                        chunks[c_wr_next] <= {8'b0, joined[375:192]};
                        chunk_y[c_wr_next] <= raw_y;
                        chunk_k[c_wr_next] <= next_k + 3'd1;
                    end
                    c_wr <= c_wr + c_push;
                end
                if (raw_k == 7) begin
                    raw_k <= '0;
                    next_k <= '0;
                    raw_y <= raw_y + 7'd1;
                    raw_closed <= raw_y == 7'd127;
                end else begin
                    raw_k <= raw_k + 3'd1;
                    next_k <= next_k + {1'b0, c_push};
                end
            end
            if (c_pop) begin
                c_rd <= c_rd_next;
                pixels[k] <= here;
                // The saved halo belongs to the previous row's old M.
                last_old_m <= costs[k][23];
                last_pixel <= here[191:184];
                for (lane = 0; lane < 24; lane = lane + 1)
                    if (lane < chunk_width && (k != 0 || lane != 0))
                        costs[k][lane] <= next_costs[lane];
                best_cost <= reduction_cost;
                best_x <= reduction_x;
                if (k == 0) begin
                    first_pixel <= here[7:0];
                    second_pixel <= here[15:8];
                    first_up <= pixels[0][7:0];
                    first_m <= costs[0][0];
                    second_m <= costs[0][1];
                    first_parents <= next_parents;
                end else begin
                    parents[p_wr] <= next_parents;
                    parent_y[p_wr] <= y;
                    parent_k[p_wr] <= k;
                    p_wr <= p_wr + p_push;
                end
                if (final_group) begin
                    costs[0][0] <= edge_cost;
                    parents[p_wr_next] <= completed_first;
                    parent_y[p_wr_next] <= y;
                    parent_k[p_wr_next] <= 3'd0;
                    if (y == 7'd127) begin
                        o_bottom <= reduction_x;
                        waiting_drain <= 1'b1;
                    end
                end
            end
            if (p_pop)
                p_rd <= p_rd + 2'd1;
            // The final compact chunk may be ready before an all-deleted
            // original tail beat. Completion still waits for that beat.
            if (waiting_drain && raw_closed && p_after_pop == 0) begin
                active <= 1'b0;
                waiting_drain <= 1'b0;
                o_done <= 1'b1;
            end
        end
    end
endmodule
