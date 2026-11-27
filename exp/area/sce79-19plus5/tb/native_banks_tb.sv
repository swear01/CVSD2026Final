`timescale 1ns/1ps
module sce79_native_banks_tb;
    localparam TAG_W = 12;
    reg clk = 1'b0;
    always #5 clk = !clk;

    reg rst = 1'b1;
    reg [23:0] hold = '0;
    reg [23:0] req_valid = '0;
    wire [23:0] req_ready;
    reg [23:0] req_write = '0;
    reg [239:0] req_addr = '0;
    reg [191:0] req_data = '0;
    reg [24*TAG_W-1:0] req_tag = '0;
    wire [23:0] rsp_valid;
    wire [191:0] rsp_data;
    wire [24*TAG_W-1:0] rsp_tag;

    sce79_native_banks #(.TAG_W(TAG_W)) dut (
        .i_clk(clk), .i_rst(rst), .i_hold(hold), .i_req_valid(req_valid),
        .o_req_ready(req_ready), .i_req_write(req_write), .i_req_addr(req_addr),
        .i_req_data(req_data), .i_req_tag(req_tag), .o_rsp_valid(rsp_valid),
        .o_rsp_data(rsp_data), .o_rsp_tag(rsp_tag)
    );

    reg [7:0] old_data [0:23][0:1023];
    reg initialized [0:23][0:1023];
    reg [23:0] accepted_stage = '0;
    reg [23:0] write_stage = '0;
    reg [239:0] addr_stage = '0;
    reg [191:0] data_stage = '0;
    reg [24*TAG_W-1:0] tag_stage = '0;
    reg [23:0] pending = '0;
    reg [191:0] pending_q;
    reg [24*TAG_W-1:0] pending_tag;
    wire [23:0] native_cen;
    wire [23:0] native_wen;
    wire [239:0] native_addr;
    wire [191:0] native_data;

    for (genvar pin_bank = 0; pin_bank < 24; pin_bank = pin_bank + 1) begin : pins
        assign native_cen[pin_bank] = dut.banks[pin_bank].memory.CEN;
        assign native_wen[pin_bank] = dut.banks[pin_bank].memory.WEN;
        assign native_addr[pin_bank*10 +: 10] = dut.banks[pin_bank].memory.A;
        assign native_data[pin_bank*8 +: 8] = dut.banks[pin_bank].memory.D;
    end

    integer cycle = 0;
    integer reads = 0;
    integer writes = 0;
    integer held = 0;
    integer cancelled = 0;
    integer mixed_edges = 0;
    always @(posedge clk) begin : check_edge
        reg [23:0] expected;
        reg [191:0] expected_q;
        reg [24*TAG_W-1:0] expected_tag;
        integer b, addr;
        bit any_read, any_write;
        cycle = cycle + 1;
        expected = rst ? '0 : pending;
        expected_q = pending_q;
        expected_tag = pending_tag;
        if (req_ready !== (~hold & {24{!rst}}))
            $fatal(1, "edge %0d ready did not reflect reset and hold", cycle);
        if (native_cen !== ~(accepted_stage & {24{!rst}}))
            $fatal(1, "edge %0d native CEN mismatch", cycle);
        pending = '0;
        any_read = 0;
        any_write = 0;
        for (b = 0; b < 24; b = b + 1) begin
            addr = addr_stage[b*10 +: 10];
            if (rst && accepted_stage[b])
                cancelled = cancelled + 1;
            if (!rst && req_valid[b] && hold[b])
                held = held + 1;
            if (!native_cen[b]) begin
                if (native_wen[b] !== !write_stage[b] ||
                    native_addr[b*10 +: 10] !== addr_stage[b*10 +: 10])
                    $fatal(1, "edge %0d bank %0d native WEN/address mismatch", cycle, b);
                if (write_stage[b]) begin
                    if (native_data[b*8 +: 8] !== data_stage[b*8 +: 8])
                        $fatal(1, "edge %0d bank %0d lost/reordered write", cycle, b);
                    old_data[b][addr] = data_stage[b*8 +: 8];
                    initialized[b][addr] = 1'b1;
                    any_write = 1;
                    writes = writes + 1;
                end else begin
                    if (initialized[b][addr] !== 1'b1)
                        $fatal(1, "edge %0d bank %0d read before write at %0d", cycle, b, addr);
                    pending[b] = 1'b1;
                    pending_q[b*8 +: 8] = old_data[b][addr];
                    pending_tag[b*TAG_W +: TAG_W] = tag_stage[b*TAG_W +: TAG_W];
                    any_read = 1;
                    reads = reads + 1;
                end
            end
        end
        if (any_read && any_write)
            mixed_edges = mixed_edges + 1;
        accepted_stage = req_valid & req_ready;
        write_stage = req_write;
        addr_stage = req_addr;
        data_stage = req_data;
        tag_stage = req_tag;
        #0.1;
        if (rsp_valid !== expected)
            $fatal(1, "edge %0d t+2 valid mismatch expected %h got %h", cycle, expected, rsp_valid);
        for (b = 0; b < 24; b = b + 1)
            if (expected[b] &&
                (rsp_data[b*8 +: 8] !== expected_q[b*8 +: 8] ||
                 rsp_tag[b*TAG_W +: TAG_W] !== expected_tag[b*TAG_W +: TAG_W]))
                $fatal(1, "edge %0d bank %0d t+2 Q/tag mismatch", cycle, b);
    end

    task automatic set_bank(input integer b, input bit wr, input integer a,
                            input integer data, input integer tag);
        req_valid[b] = 1;
        req_write[b] = wr;
        req_addr[b*10 +: 10] = 10'(a);
        req_data[b*8 +: 8] = 8'(data);
        req_tag[b*TAG_W +: TAG_W] = TAG_W'(tag);
    endtask

    integer b, n;
    initial begin
        repeat (3) @(negedge clk);
        rst = 0;
        // Every native address, including the history boundary at word 960.
        for (n = 0; n < 1024; n = n + 1) begin
            for (b = 0; b < 24; b = b + 1)
                set_bank(b, 1, n, 71*n+33*b, 0);
            @(negedge clk);
        end
        for (n = 0; n < 1024; n = n + 1) begin
            for (b = 0; b < 24; b = b + 1)
                set_bank(b, 0, (127*n + 41*b) % 1024, 0, n + 1024*(b%4));
            @(negedge clk);
        end
        for (n = 0; n < 8; n = n + 1) begin
            for (b = 0; b < 24; b = b + 1)
                set_bank(b, ((n+b)%2) == 0, 960 + n/2, 33*n+b, 383-b);
            @(negedge clk);
        end

        // Hold a real valid word through three rejected edges. Other banks run.
        hold[0] = 1;
        set_bank(0, 1, 959, 8'he3, 0);
        for (n = 0; n < 3; n = n + 1) begin
            set_bank(19, 0, 960, 0, 101+n);
            @(negedge clk);
        end
        hold[0] = 0;
        @(negedge clk);
        set_bank(0, 0, 959, 0, 204);
        @(negedge clk);

        // Cancel the acted-on-read response and a queued write, preserving SRAM.
        req_valid = '0;
        set_bank(22, 0, 959, 0, 777);
        @(negedge clk);
        req_valid = '0;
        set_bank(0, 1, 959, 8'hcc, 0);
        @(negedge clk);
        rst = 1;
        repeat (3) @(negedge clk);
        rst = 0;
        req_valid = '0;
        set_bank(0, 0, 959, 0, 99);
        @(negedge clk);
        req_valid = '0;
        repeat (3) @(negedge clk);

        if (held != 3 || cancelled != 1 || mixed_edges < 8)
            $fatal(1, "test did not reach all hold/reset/mixed cases");
        $display("native_banks PASS edges=%0d native_reads=%0d native_writes=%0d held=%0d cancelled=%0d mixed_edges=%0d",
                 cycle, reads, writes, held, cancelled, mixed_edges);
        $finish;
    end
endmodule
