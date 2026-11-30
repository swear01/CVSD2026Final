// A command accepted at edge t launches on the macro at t+1.
// Read Q and its association are registered and available after edge t+2.
// Every caller tags a request with its own address, so the launch stage
// keeps one copy: the returned tag is the launched address.
module sce255_banks #(
    parameter integer TAG_W = 1,
    // SCE327: only the compact63 hole banks (8..11, 20..23) return a tag; raw rebuilds its own.
    parameter [23:0] TAG_MASK = 24'hf00f00
) (
    input  wire                      i_clk,
    input  wire                      i_rst,
    input  wire [23:0]               i_hold,
    input  wire [23:0]               i_req_valid,
    output wire [23:0]               o_req_ready,
    input  wire [23:0]               i_req_write,
    input  wire [24*10-1:0]          i_req_addr,
    input  wire [24*8-1:0]           i_req_data,
    input  wire [24*TAG_W-1:0]       i_req_tag,
    output reg  [23:0]               o_rsp_valid,
    output reg  [24*8-1:0]           o_rsp_data,
    output wire [24*TAG_W-1:0]       o_rsp_tag
);
    assign o_req_ready = ~i_hold & {24{!i_rst}};

    genvar bank;
    generate
        for (bank = 0; bank < 24; bank = bank + 1) begin : banks
            wire accept = i_req_valid[bank] && o_req_ready[bank];
            reg launch_valid;
            reg launch_write;
            reg [9:0] launch_addr;
            reg [7:0] launch_data;
            reg read_wait;
            reg [TAG_W-1:0] read_tag;
            wire [7:0] macro_q;

            sram_1024x8_t13 memory (
                .CLK(i_clk),
                .CEN(i_rst || !launch_valid),
                .WEN(!launch_write),
                .A(launch_addr),
                .D(launch_data),
                .Q(macro_q)
            );

            always @(posedge i_clk) begin
                if (i_rst) begin
                    launch_valid <= 1'b0;
                    read_wait <= 1'b0;
                    o_rsp_valid[bank] <= 1'b0;
                end else begin
                    launch_valid <= accept;
                    read_wait <= launch_valid && !launch_write;
                    o_rsp_valid[bank] <= read_wait;
                end

                if (accept) begin
                    launch_write <= i_req_write[bank];
                    launch_addr <= i_req_addr[bank*10 +: 10];
                    launch_data <= i_req_data[bank*8 +: 8];
                end
                if (!i_rst && read_wait)
                    o_rsp_data[bank*8 +: 8] <= macro_q;
            end
            if (TAG_MASK[bank]) begin : G_TAG
                reg [TAG_W-1:0] rsp_tag;
                always @(posedge i_clk) begin
                    if (!i_rst && launch_valid && !launch_write)
                        read_tag <= TAG_W'(launch_addr);
                    if (!i_rst && read_wait)
                        rsp_tag <= read_tag;
                end
                assign o_rsp_tag[bank*TAG_W +: TAG_W] = rsp_tag;
            end else begin : G_NOTAG
                assign o_rsp_tag[bank*TAG_W +: TAG_W] = {TAG_W{1'b0}};
            end
`ifndef SYNTHESIS
            always @(posedge i_clk)
                if (!i_rst && accept && i_req_tag[bank*TAG_W +: TAG_W] !== TAG_W'(i_req_addr[bank*10 +: 10]))
                    $fatal(1,"bank %0d request tag differs from its address",bank);
`endif
        end
    endgenerate
endmodule
