// Two adjacent rows use 64 bits each, one word in each of banks 0..15.
// All callers share an atomic grant with the compressed data reader.
module sce79_history_pair (
    input  wire         i_clk,
    input  wire         i_rst,
    input  wire         i_req_valid,
    output wire         o_req_ready,
    input  wire         i_req_write,
    input  wire [5:0]   i_row_pair,
    input  wire [127:0] i_history,
    input  wire [15:0]  i_bank_ready,
    output wire [15:0]  o_bank_valid,
    output wire [15:0]  o_bank_write,
    output wire [159:0] o_bank_addr,
    output wire [127:0] o_bank_data,
    output wire [159:0] o_bank_tag,
    input  wire [15:0]  i_bank_rsp_valid,
    input  wire [127:0] i_bank_rsp_data,
    input  wire [159:0] i_bank_rsp_tag,
    output wire         o_rsp_valid,
    output wire [5:0]   o_rsp_row_pair,
    output wire [127:0] o_rsp_history
);
    wire [9:0] word = {4'b1111, i_row_pair}; // 960..1023
    assign o_req_ready = !i_rst && (&i_bank_ready);
    assign o_bank_valid = {16{i_req_valid && o_req_ready}};
    assign o_bank_write = o_bank_valid & {16{i_req_write}};
    assign o_bank_addr = {16{word}};
    assign o_bank_data = i_history;
    assign o_bank_tag = o_bank_addr;
    assign o_rsp_valid = &i_bank_rsp_valid;
    assign o_rsp_row_pair = i_bank_rsp_tag[5:0];
    assign o_rsp_history = i_bank_rsp_data;

`ifndef SYNTHESIS
    always @(posedge i_clk) begin
        if (!i_rst && ((|i_bank_rsp_valid) !== (&i_bank_rsp_valid)))
            $fatal(1, "partial history read response");
        if (!i_rst && o_rsp_valid && i_bank_rsp_tag !== {16{{4'b1111, o_rsp_row_pair}}})
            $fatal(1, "history response version/address mismatch");
    end
`endif
endmodule
