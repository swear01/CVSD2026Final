module q_kernel #(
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
    output wire [119:0] take,
    output wire [119:0] offer,
    output wire [119:0] valid,
    output wire [959:0] data,
    output reg  [39:0]  tag_word_young,
    output reg  [23:0]  tag_read_young,
    output reg  [39:0]  tag_word_return,
    output reg  [23:0]  tag_read_return
);
    // At the issue edge, Q from the older descriptor is usable immediately.
    // The younger descriptor is the only read still outstanding after that Q.
    always @(posedge clk) begin
        tag_word_young <= issue_word;
        tag_word_return <= tag_word_young;
        tag_read_young <= rst ? 24'b0 : issue_read;
        tag_read_return <= rst ? 24'b0 : tag_read_young;
    end

    reg [119:0] stored_valid;
    reg [959:0] stored_data;

    wire [255:0] bank_data;
    wire [31:0] bank_young;
    wire [31:0] bank_return;
    wire [15:0] chunk_young;
    wire [15:0] chunk_return;
    for (genvar g = 0; g < 4; g = g + 1) begin : group_banks
        // Power-of-two indexing leaves two unused lanes in each group.
        assign bank_data[64*g +: 64] = {16'b0, q_data[48*g +: 48]};
        assign bank_young[8*g +: 8] = {2'b0, tag_read_young[6*g +: 6]};
        assign bank_return[8*g +: 8] = {2'b0, tag_read_return[6*g +: 6]};
        assign chunk_young[4*g +: 4] = {1'b0, tag_word_young[10*g +: 3]};
        assign chunk_return[4*g +: 4] = {1'b0, tag_word_return[10*g +: 3]};
    end

    for (genvar c = 0; c < 6; c = c + 1) begin : context_slots
        for (genvar p = 0; p < 2; p = p + 1) begin : rows
            localparam DEPTH = p == 0 ? 11 : 9;
            wire [3:0] row_young;
            wire [3:0] row_return;
            for (genvar g = 0; g < 4; g = g + 1) begin : row_compare
                assign row_young[g] = slot_row[7*(2*c+p) +: 7] == tag_word_young[10*g+3 +: 7];
                assign row_return[g] = slot_row[7*(2*c+p) +: 7] == tag_word_return[10*g+3 +: 7];
            end

            for (genvar s = 0; s < DEPTH; s = s + 1) begin : slots
                localparam I = 20*c + 11*p + s;
                wire [4:0] bank_sel = slot_col[8*I +: 5];
                wire [1:0] group_sel = bank_sel[4:3];
                wire [2:0] chunk = slot_col[8*I+5 +: 3];
                wire [7:0] byte_q = bank_data[8*bank_sel +: 8];
                wire landing_hit;
                wire pending;

                if (REMATCH) begin : match_tags
                    assign landing_hit = row_return[group_sel]
                        && chunk == chunk_return[4*group_sel +: 3]
                        && bank_return[bank_sel];
                    assign pending = row_young[group_sel]
                        && chunk == chunk_young[4*group_sel +: 3]
                        && bank_young[bank_sel];
                end else begin : direct_masks
                    assign landing_hit = direct_take[I];
                    assign pending = direct_pending[I];
                end

                assign take[I] = return_need[I] && !stored_valid[I] && landing_hit;
                assign valid[I] = stored_valid[I] || take[I];
                assign offer[I] = offer_need[I] && !valid[I] && !pending;
                assign data[8*I +: 8] = take[I] ? byte_q : stored_data[8*I +: 8];

                always @(posedge clk) begin
                    // Retire follows same-edge Q capture, issue eligibility, and consumption.
                    stored_valid[I] <= !rst && !retire[I] && valid[I];
                    stored_data[8*I +: 8] <= data[8*I +: 8];
                end
            end
        end
    end
endmodule
