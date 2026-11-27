`timescale 1ns/1ps
module sce79_parent_halves_tb;
    reg clk = 1'b0;
    always #5 clk = !clk;

    reg rst = 1;
    reg read_mode = 0;
    reg [4:0] hold = '0;
    reg wr_valid = 0;
    wire wr_ready;
    reg [6:0] wr_row = '0;
    reg [2:0] wr_chunk = '0;
    reg [47:0] wr_parents = '0;
    reg request_valid = 0;
    wire request_ready;
    reg [5:0] request_pair = '0;
    reg [3:0] request_half = '0;
    wire reply_valid;
    wire [5:0] reply_pair;
    wire [3:0] reply_half;
    wire [23:0] even_parents, odd_parents;
    wire [4:0] bank_valid, bank_write;
    wire [49:0] bank_addr, bank_tag;
    wire [39:0] bank_data;
    wire [23:0] ready, response_valid;
    wire [191:0] response_data;
    wire [239:0] response_tag;

    sce79_parent_halves store (
        .i_clk(clk), .i_rst(rst), .i_wr_valid(wr_valid), .o_wr_ready(wr_ready),
        .i_wr_row(wr_row), .i_wr_chunk(wr_chunk), .i_wr_parents(wr_parents),
        .i_read_mode(read_mode), .i_rd_valid(request_valid), .o_rd_ready(request_ready),
        .i_rd_pair(request_pair), .i_rd_half(request_half), .o_rd_valid(reply_valid),
        .o_rd_pair(reply_pair), .o_rd_half(reply_half),
        .o_even_parents(even_parents), .o_odd_parents(odd_parents),
        .i_bank_ready(ready[23:19]), .o_bank_valid(bank_valid), .o_bank_write(bank_write),
        .o_bank_addr(bank_addr), .o_bank_data(bank_data), .o_bank_tag(bank_tag),
        .i_bank_rsp_valid(response_valid[23:19]), .i_bank_rsp_data(response_data[191:152]),
        .i_bank_rsp_tag(response_tag[239:190])
    );

    sce79_native_banks #(.TAG_W(10)) banks (
        .i_clk(clk), .i_rst(rst), .i_hold({hold, 19'b0}), .o_req_ready(ready),
        .i_req_valid({bank_valid, 19'b0}), .i_req_write({bank_write, 19'b0}),
        .i_req_addr({bank_addr, 190'b0}), .i_req_data({bank_data, 152'b0}),
        .i_req_tag({bank_tag, 190'b0}), .o_rsp_valid(response_valid),
        .o_rsp_data(response_data), .o_rsp_tag(response_tag)
    );

    function automatic [2:0] code_for(input integer row, half, lane_pair, epoch);
        code_for = 3'((row*29 + half*13 + lane_pair*27 + epoch*43) ^ (row >> 2) ^ (half >> 1));
    endfunction

    function automatic [17:0] packed_reference(input integer row, half, epoch);
        for (integer pair_idx = 0; pair_idx < 6; pair_idx = pair_idx+1)
            packed_reference[3*pair_idx +: 3] = code_for(row, half, pair_idx, epoch);
    endfunction

    function automatic [23:0] parents_reference(input integer row, half, epoch);
        // Independent table indexed by the physical three-bit pair code.
        reg [31:0] values;
        values = 32'ha2951840;
        for (integer pair_idx = 0; pair_idx < 6; pair_idx = pair_idx+1)
            parents_reference[4*pair_idx +: 4] = values[4*code_for(row, half, pair_idx, epoch) +: 4];
    endfunction

    integer cycle = 0;
    integer version_id = 0;
    integer writes = 0;
    integer reads = 0;
    integer holds = 0;
    integer adjacent_reads = 0;
    reg [1:0] expected_valid = '0;
    reg [9:0] expected_label [0:1];
    reg [23:0] expected_even [0:1];
    reg [23:0] expected_odd [0:1];
    always @(posedge clk) begin : compare_requests
        reg due;
        reg [9:0] label_due;
        reg [23:0] even_due, odd_due;
        reg [17:0] left, right, even_left, even_right;
        reg [9:0] low_first, low_second, high_addr;
        cycle = cycle + 1;
        due = expected_valid[1] && !rst;
        label_due = expected_label[1];
        even_due = expected_even[1];
        odd_due = expected_odd[1];
        if (rst) begin
            expected_valid = '0;
        end else begin
            expected_valid[1] = expected_valid[0];
            expected_label[1] = expected_label[0];
            expected_even[1] = expected_even[0];
            expected_odd[1] = expected_odd[0];
            expected_valid[0] = request_valid && request_ready;

            if ((wr_valid && !wr_ready) || (request_valid && !request_ready)) begin
                holds = holds + 1;
                if (bank_valid !== '0)
                    $fatal(1, "edge %0d unexpected split parent request", cycle);
            end
            if (wr_valid && wr_ready) begin
                left = packed_reference(int'(wr_row), 2*int'(wr_chunk), version_id);
                right = packed_reference(int'(wr_row), 2*int'(wr_chunk)+1, version_id);
                even_left = packed_reference(int'(wr_row)-1, 2*int'(wr_chunk), version_id);
                even_right = packed_reference(int'(wr_row)-1, 2*int'(wr_chunk)+1, version_id);
                low_first = {wr_row[6:1], wr_chunk, wr_row[0]};
                low_second = {wr_row[6:1], wr_chunk, !wr_row[0]};
                high_addr = {1'b0, wr_row[6:1], wr_chunk};
                if (bank_valid !== {wr_row[0], 4'b1111} || bank_write !== bank_valid ||
                    bank_addr !== {high_addr, low_second, low_second, low_first, low_first} ||
                    bank_data[31:0] !== (wr_row[0] ? {left[15:0], right[15:0]}
                                                    : {right[15:0], left[15:0]}) ||
                    (wr_row[0] && bank_data[39:32] !== {right[17:16], left[17:16],
                                                        even_right[17:16], even_left[17:16]}))
                    $fatal(1, "edge %0d wrong physical parent packing row %0d chunk %0d",
                           cycle, wr_row, wr_chunk);
                writes = writes + 1;
            end
            if (expected_valid[0]) begin
                if (expected_valid[1])
                    adjacent_reads = adjacent_reads + 1;
                low_first = {request_pair, request_half};
                high_addr = {1'b0, request_pair, request_half[3:1]};
                expected_label[0] = low_first;
                if (bank_valid !== 5'b11111 || bank_write !== '0 ||
                    bank_addr !== {high_addr, {4{low_first}}} ||
                    bank_tag !== {5{low_first}})
                    $fatal(1, "edge %0d bad physical parent read", cycle);
                expected_even[0] = parents_reference(2*int'(request_pair), int'(request_half), version_id);
                expected_odd[0] = parents_reference(2*int'(request_pair)+1, int'(request_half), version_id);
                reads = reads + 1;
            end
        end

        #0.1;
        if (reply_valid !== due || (due &&
                ({reply_pair, reply_half} !== label_due ||
                 even_parents !== even_due || odd_parents !== odd_due)))
            $fatal(1, "edge %0d t+2 pair data due %h expected %h/%h got %h/%h",
                   cycle, label_due, even_due, odd_due, even_parents, odd_parents);
    end

    task automatic write_chunk(input integer row, chunk);
        wr_row = 7'(row);
        wr_chunk = 3'(chunk);
        wr_parents = {parents_reference(row, 2*chunk+1, version_id),
                      parents_reference(row, 2*chunk, version_id)};
        wr_valid = 1;
        if (row == 1 && chunk == 0) begin
            hold = 5'b10000;
            repeat (2) @(negedge clk);
            hold = '0;
        end
        @(posedge clk);
        if (!wr_ready)
            $fatal(1, "write stayed blocked row %0d chunk %0d", row, chunk);
        @(negedge clk);
        wr_valid = 0;
    endtask

    task automatic read_half(input integer row_pair, half);
        request_pair = 6'(row_pair);
        request_half = 4'(half);
        request_valid = 1;
        if (row_pair == 62 && half == 15) begin
            hold = 5'b00010;
            repeat (3) @(negedge clk);
            hold = '0;
        end
        @(posedge clk);
        if (!request_ready)
            $fatal(1, "read stayed blocked pair %0d half %0d", row_pair, half);
        @(negedge clk);
        request_valid = 0;
    endtask

    integer epoch, row, half, chunk;
    initial begin
        repeat (3) @(negedge clk);
        rst = 0;
        for (epoch = 0; epoch < 2; epoch = epoch+1) begin
            version_id = epoch;
            read_mode = 0;
            // Pause after the first even word and check that the partial new
            // row cannot expose old bank-23 and odd-row data.
            write_chunk(0, 0);
            read_mode = 1;
            request_valid = 1;
            repeat (2) @(negedge clk);
            request_valid = 0;
            read_mode = 0;
            for (row = 0; row < 128; row = row+1)
                for (chunk = (row == 0 ? 1 : 0); chunk < 8; chunk = chunk+1)
                    write_chunk(row, chunk);
            read_mode = 1;
            for (row = 63; row >= 0; row = row-1)
                for (half = 15; half >= 0; half = half-1)
                    read_half(row, half);
            repeat (3) @(negedge clk);
        end
        if (writes != 2048 || reads != 2048 || holds != 14 || adjacent_reads < 2000)
            $fatal(1, "coverage mismatch W=%0d R=%0d held=%0d next=%0d", writes, reads, holds, adjacent_reads);
        $display("parent_halves PASS edges=%0d packed_writes=%0d pair_reads=%0d blocked=%0d adjacent_reads=%0d",
                 cycle, writes, reads, holds, adjacent_reads);
        $finish;
    end
endmodule
