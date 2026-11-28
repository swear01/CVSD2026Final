// The p0 command producer broadcasts four independent six-bank addresses.
// Return ownership comes from the accepted address and the current consumer.
module sce94_p0_lanes (
    input wire clk, clear, enable,
    input wire [23:0] pin_read,
    input wire [39:0] pin_words,
    input wire publish,
    input wire [191:0] q_data,
    input wire [7:0] prior_tail,
    output reg [23:0] capture_cur, capture_up,
    output reg [9:0] consumer,
    output wire ready,
    output wire [15:0] halos,
    output reg complete
);
    reg [23:0] pending_mask [0:1];
    reg [39:0] pending_words [0:1];
    reg [23:0] cur_valid, upper_valid;
    reg [7:0] wrap_q, first_q, left_q, right_q;
    reg wrap_valid, first_valid, left_valid, right_valid;
    reg capture_wrap, capture_first, capture_right;
    wire [6:0] row = consumer[9:3];
    wire [2:0] chunk = consumer[2:0];
    wire [23:0] needed = chunk == 7 ? 24'h0fffff : 24'hffffff;
    wire fire = enable && publish && ready;
    assign halos = {chunk == 7 ? first_q : capture_right ? q_data[7:0] : right_q,
                    chunk == 0 ? (capture_wrap ? q_data[8*19+:8] : wrap_q) : left_q};
    assign ready = !complete && (((cur_valid | capture_cur) & needed) == needed) &&
                   (((upper_valid | capture_up) & needed) == needed || row == 0) &&
                   (chunk == 0 ? wrap_valid || capture_wrap : left_valid) &&
                   (chunk == 7 ? first_valid : right_valid || capture_right);

    always @* begin
        capture_cur=0;
        capture_up=0;
        capture_wrap=0;
        capture_first=0;
        capture_right=0;
        for (integer b=0; b<24; b++) begin
            reg [9:0] word;
            word = pending_words[1][10*(b/6)+:10];
            if (enable && pending_mask[1][b]) begin
                if (word == consumer) begin
                    capture_cur[b] = 1;
                    if (chunk == 0 && b == 0) capture_first = 1;
                end else if (row != 0 && word == consumer-10'd8) begin
                    capture_up[b] = 1;
                end else if (chunk == 0 && b == 19 && word == consumer+10'd7) begin
                    capture_wrap = 1;
                end else if (chunk != 7 && b == 0 && word == consumer+10'd1) begin
                    capture_right = 1;
                end
            end
        end
    end

    // The two data words themselves are in raw_wb and shared with WB.
    // Only the two-dimensional occupancy and halo values are local here.
    always @(posedge clk) begin
        if (clear) begin
            pending_mask[0] <= 0;
            pending_mask[1] <= 0;
            consumer <= 0;
            complete <= 0;
            cur_valid <= 0;
            upper_valid <= 0;
            wrap_valid <= 0;
            first_valid <= 0;
            left_valid <= 0;
            right_valid <= 0;
        end else begin
            pending_mask[0] <= enable ? pin_read : 24'd0;
            pending_mask[1] <= pending_mask[0];
            pending_words[0] <= pin_words;
            pending_words[1] <= pending_words[0];
            cur_valid <= fire ? 24'd0 : cur_valid | capture_cur;
            upper_valid <= fire ? 24'd0 : upper_valid | capture_up;
            if (fire) begin
                consumer <= consumer + 1'b1;
                complete <= (&consumer);
                if (chunk == 7) begin
                    wrap_valid <= 0;
                    first_valid <= 0;
                    left_valid <= 0;
                end else begin
                    left_q <= prior_tail;
                    left_valid <= 1;
                end
                right_valid <= 0;
            end
            if (capture_wrap) begin wrap_q <= q_data[8*19+:8]; wrap_valid <= 1; end
            if (capture_first) begin first_q <= q_data[7:0]; first_valid <= 1; end
            if (capture_right && !fire) begin right_q <= q_data[7:0]; right_valid <= 1; end
        end
    end

`ifndef SYNTHESIS
    always @(posedge clk) if (!clear && enable) begin
        if ($countones(pending_mask[1]) != $countones(capture_cur) + $countones(capture_up) + capture_wrap + capture_right)
            $fatal(1,"p0 Q owner absent consumer=%0d return=%h cur=%h up=%h halo=%b%b",consumer,pending_mask[1],capture_cur,capture_up,capture_wrap,capture_right);
        if (|(capture_cur & cur_valid) || |(capture_up & upper_valid))
            $fatal(1,"p0 Q overwrites live capture consumer=%0d",consumer);
    end
`endif
endmodule
