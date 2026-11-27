`timescale 1ns/1ps

module tb_q_kernel;
    reg clk = 0;
    reg rst;
    reg [39:0] issue_word;
    reg [23:0] issue_read;
    reg [191:0] q_data;
    reg [83:0] slot_row;
    reg [959:0] slot_col;
    reg [119:0] return_need, offer_need, retire, direct_take, direct_pending;

    wire [119:0] take [0:1], offer [0:1], valid [0:1];
    wire [959:0] data [0:1];
    wire [39:0] tag_word_young [0:1], tag_word_return [0:1];
    wire [23:0] tag_read_young [0:1], tag_read_return [0:1];

    for (genvar arm = 0; arm < 2; arm = arm + 1) begin : arms
        q_kernel #(.REMATCH(arm)) dut (
            .take(take[arm]), .offer(offer[arm]), .valid(valid[arm]), .data(data[arm]),
            .tag_word_young(tag_word_young[arm]), .tag_word_return(tag_word_return[arm]),
            .tag_read_young(tag_read_young[arm]), .tag_read_return(tag_read_return[arm]), .*
        );
    end

    task tick;
        #1 clk = 1;
        #1 clk = 0;
    endtask

    string fixture;
    integer file, fields, reset_field, case_id, pass_id, edge_id;
    integer cycles = 0, passes = 0;
    integer copies = 0, reads = 0, tags = 0, consumes = 0;
    reg [39:0] young_word, old_word;
    reg [23:0] young_read, old_read, pixel_read;
    reg [119:0] expected_offer, expected_valid, required;
    reg [959:0] expected_data, data_mask;

    initial begin
        if (!$value$plusargs("trace=%s", fixture)) $fatal(1, "pass +trace=<fixture>");
        file = $fopen(fixture, "r");
        if (!file) $fatal(1, "could not open %s", fixture);
        while (!$feof(file)) begin
            fields = $fscanf(file, "%h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h %h\n",
                             reset_field, case_id, pass_id, edge_id, issue_word, issue_read,
                             q_data, slot_row, slot_col, return_need, offer_need, retire,
                             direct_take, direct_pending, expected_offer, expected_valid,
                             expected_data, pixel_read, required);
            if (fields != 19) $fatal(1, "fixture record %0d fields=%0d", cycles, fields);
            rst = reset_field != 0;
            #1;
            if (rst) begin
                if (passes > 0 && (valid[0] !== 0 || valid[1] !== 0))
                    $fatal(1, "unretired slots before case=%0d pass=%0d", case_id, pass_id);
                passes = passes + 1;
                tick();
                tick();
                young_word = 0;
                old_word = 0;
                young_read = 0;
                old_read = 0;
            end else begin
                for (integer slot = 0; slot < 120; slot = slot + 1)
                    data_mask[8*slot +: 8] = {8{expected_valid[slot]}};
                for (integer arm = 0; arm < 2; arm = arm + 1) begin
                    if (tag_word_young[arm] !== young_word || tag_read_young[arm] !== young_read ||
                        tag_word_return[arm] !== old_word || tag_read_return[arm] !== old_read)
                        $fatal(1, "tag age arm=%0d case=%0d pass=%0d edge=%0d", arm, case_id, pass_id, edge_id);
                    if (take[arm] !== direct_take || offer[arm] !== expected_offer ||
                        valid[arm] !== expected_valid || (valid[arm] & required) !== required ||
                        ((data[arm] ^ expected_data) & data_mask) !== 0)
                        $fatal(1, "slot result arm=%0d case=%0d pass=%0d edge=%0d take=%h expected=%h offer=%h expected=%h",
                               arm, case_id, pass_id, edge_id, take[arm], direct_take,
                               offer[arm], expected_offer);
                end
                if ((tag_read_return[1] & pixel_read) !== pixel_read)
                    $fatal(1, "missing pixel tag case=%0d pass=%0d edge=%0d", case_id, pass_id, edge_id);
                cycles = cycles + 1;
                tags = tags + $countones(tag_read_return[1]);
                reads = reads + $countones(pixel_read);
                copies = copies + $countones(take[1]);
                consumes = consumes + $countones(required);
                tick();
                old_word = young_word;
                old_read = young_read;
                young_word = issue_word;
                young_read = issue_read;
            end
        end
        $fclose(file);
        if (passes != 61 || cycles != 10487 || tags != 53106 || reads != 49529 ||
            copies != 49530 || consumes != 79440)
            $fatal(1, "unexpected totals %0d %0d %0d %0d %0d %0d",
                   passes, cycles, tags, reads, copies, consumes);
        $display("PASS both arms: %0d passes, %0d scheduled edges, %0d tags, %0d pixel reads, %0d copies, %0d consumer bytes",
                 passes - 1, cycles - 1, tags, reads, copies, consumes);
        $finish;
    end
endmodule
