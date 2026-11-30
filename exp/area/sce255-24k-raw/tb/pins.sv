// Independent accepted-command, physical-pin and returned-byte mirror.
module sce255_pin_check #(parameter bit TAGGED=1) (
    input logic clk, reset, accepted, write, macro_cen, macro_wen, rsp_valid,
    input logic [9:0] address, tag, macro_address, rsp_tag,
    input logic [7:0] data, macro_data, rsp_data
);
    timeunit 1ns; timeprecision 100fs;
    logic [7:0] shadow [0:1023];
    bit [1023:0] initialized;
    bit last_valid, last_write, waiting, seen_reset;
    logic [9:0] last_addr, last_tag, q_tag;
    logic [7:0] last_data, q_byte;
    bit expected_valid;
    logic [9:0] expected_tag;
    logic [7:0] expected_byte;

    always @(posedge clk) begin
        if (reset === 1'b1) begin
            seen_reset = 1;
            last_valid = 0;
            waiting = 0;
            initialized = 0;
        end else if (seen_reset) begin
            if (macro_cen !== !last_valid)
                $fatal(1,"physical CEN disagrees with accepted command at %m");
            if (last_valid) begin
                if ({macro_wen,macro_address} !== {!last_write,last_addr})
                    $fatal(1,"physical command disagrees with accepted command at %m");
                if (last_write && macro_data !== last_data)
                    $fatal(1,"physical W byte disagrees with accepted command at %m");
            end

            expected_valid = waiting;
            expected_tag = q_tag;
            expected_byte = q_byte;
            waiting = last_valid && !last_write;
            if (waiting) begin
                q_tag = last_tag;
                if (!initialized[last_addr]) $fatal(1,"read of unwritten physical byte at %m A=%0d",last_addr);
                q_byte = shadow[last_addr];
            end else if (last_valid) begin
                initialized[last_addr] = 1;
                shadow[last_addr] = last_data;
            end
            last_valid = accepted;
            if (accepted) begin
                last_write = write;
                last_addr = address;
                last_data = data;
                last_tag = tag;
            end
            #0.001;
            if (rsp_valid !== expected_valid)
                $fatal(1,"Q valid disagrees with two-edge return at %m");
            // SCE327: only the hole banks return a tag; the others drive a constant 0.
            if (expected_valid && {rsp_tag,rsp_data} !== {TAGGED ? expected_tag : 10'd0,expected_byte})
                $fatal(1,"Q address/data disagrees with two-edge return at %m: A=%0d got=%h expected=%h",
                       expected_tag,rsp_data,expected_byte);
        end
    end
endmodule

module sce255_pin_checks #(parameter TAG_W=10, parameter [23:0] TAG_MASK=24'hffffff) (
    input logic i_clk, i_rst,
    input logic [23:0] i_req_valid, o_req_ready, i_req_write, o_rsp_valid,
    input logic [239:0] i_req_addr, i_req_tag, o_rsp_tag,
    input logic [191:0] i_req_data, o_rsp_data
);
    for (genvar b=0; b<24; b=b+1) begin : CHECK
        sce255_pin_check #(.TAGGED(TAG_MASK[b])) monitor(
            .clk(i_clk), .reset(i_rst), .accepted(i_req_valid[b] && o_req_ready[b]),
            .write(i_req_write[b]), .address(i_req_addr[b*10+:10]), .tag(i_req_tag[b*10+:10]),
            .data(i_req_data[b*8+:8]), .macro_cen(testbench.u_SCE.u_banks.banks[b].memory.CEN),
            .macro_wen(testbench.u_SCE.u_banks.banks[b].memory.WEN),
            .macro_address(testbench.u_SCE.u_banks.banks[b].memory.A),
            .macro_data(testbench.u_SCE.u_banks.banks[b].memory.D), .rsp_valid(o_rsp_valid[b]),
            .rsp_tag(o_rsp_tag[b*10+:10]), .rsp_data(o_rsp_data[b*8+:8])
        );
    end
endmodule

bind sce255_banks sce255_pin_checks #(.TAG_W(TAG_W), .TAG_MASK(TAG_MASK)) pin_checks (.*);
