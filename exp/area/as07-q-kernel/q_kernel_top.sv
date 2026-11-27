module q_kernel_top #(
    parameter REMATCH = 1
) (
    input  wire         clk,
    input  wire         rst,
    input  wire [39:0]  issue_word,
    input  wire [23:0]  issue_read,
    input  wire [191:0] q_data,
    input  wire [83:0]  slot_row,
    input  wire [959:0] slot_col,
    input  wire [119:0] return_need,
    input  wire [119:0] offer_need,
    input  wire [119:0] retire,
    input  wire [119:0] direct_take,
    input  wire [119:0] direct_pending,
    output reg  [119:0] boundary_take,
    output reg  [119:0] boundary_offer,
    output reg  [119:0] boundary_valid,
    output reg  [959:0] boundary_data,
    output reg  [39:0]  boundary_tag_word_young,
    output reg  [23:0]  boundary_tag_read_young,
    output reg  [39:0]  boundary_tag_word_return,
    output reg  [23:0]  boundary_tag_read_return,
    output wire [1283:0] boundary_witness
);
    reg         boundary_rst;
    reg [39:0]  boundary_issue_word;
    reg [23:0]  boundary_issue_read;
    reg [191:0] boundary_q_data;
    reg [83:0]  boundary_slot_row;
    reg [959:0] boundary_slot_col;
    reg [119:0] boundary_return_need;
    reg [119:0] boundary_offer_need;
    reg [119:0] boundary_retire;
    reg [119:0] boundary_direct_take;
    reg [119:0] boundary_direct_pending;

    wire [119:0] take, offer, valid;
    wire [959:0] data;
    wire [39:0] tag_word_young, tag_word_return;
    wire [23:0] tag_read_young, tag_read_return;

    // Keep the same registered ports observable when an arm ignores a match operand.
    assign boundary_witness = {
        boundary_slot_row, boundary_slot_col, boundary_direct_take, boundary_direct_pending
    };

    always @(posedge clk) begin
        boundary_rst <= rst;
        boundary_issue_word <= issue_word;
        boundary_issue_read <= issue_read;
        boundary_q_data <= q_data;
        boundary_slot_row <= slot_row;
        boundary_slot_col <= slot_col;
        boundary_return_need <= return_need;
        boundary_offer_need <= offer_need;
        boundary_retire <= retire;
        boundary_direct_take <= direct_take;
        boundary_direct_pending <= direct_pending;
        boundary_take <= take;
        boundary_offer <= offer;
        boundary_valid <= valid;
        boundary_data <= data;
        boundary_tag_word_young <= tag_word_young;
        boundary_tag_read_young <= tag_read_young;
        boundary_tag_word_return <= tag_word_return;
        boundary_tag_read_return <= tag_read_return;
    end

    q_kernel #(.REMATCH(REMATCH)) u_kernel (
        .clk(clk),
        .rst(boundary_rst),
        .issue_word(boundary_issue_word),
        .issue_read(boundary_issue_read),
        .q_data(boundary_q_data),
        .slot_row(boundary_slot_row),
        .slot_col(boundary_slot_col),
        .return_need(boundary_return_need),
        .offer_need(boundary_offer_need),
        .retire(boundary_retire),
        .direct_take(boundary_direct_take),
        .direct_pending(boundary_direct_pending),
        .take(take),
        .offer(offer),
        .valid(valid),
        .data(data),
        .tag_word_young(tag_word_young),
        .tag_read_young(tag_read_young),
        .tag_word_return(tag_word_return),
        .tag_read_return(tag_read_return)
    );
endmodule
