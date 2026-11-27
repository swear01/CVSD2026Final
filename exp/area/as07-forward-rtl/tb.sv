`timescale 1ns/1ps

module tb;
    logic i_clk = 0;
    logic i_rst_n = 0;
    logic i_step;
    logic i_valid;
    logic [7:0] i_width;
    logic [2:0] i_chunk;
    logic i_band_first, i_band_last;
    logic [47:0] i_parent;
    wire o_publish, o_release;
    wire [63:0] o_data;
    wire [7:0] o_keep;
    wire [5:0] o_offset;

    forward_encoder dut (.*);

    string path;
    integer fd, fields, pat, phase, edge_no, physical, step;
    integer width, valid, row, chunk, first, last, publish, offset;
    integer checked_edges = 0, checked_holds = 0, checked_records = 0, checked_bytes = 0, checked_beats = 0;
    logic [47:0] parent;
    logic [63:0] data;
    logic [7:0] keep;

    initial begin
        if (!$value$plusargs("vectors=%s", path))
            $fatal(1, "Missing +vectors=<local file>");
        fd = $fopen(path, "r");
        if (!fd)
            $fatal(1, "Unable to open %s", path);
        i_step = 0;
        i_valid = 0;
        i_width = 188;
        i_chunk = 0;
        i_band_first = 0;
        i_band_last = 0;
        i_parent = 0;
        #5 i_clk = 1;
        #5 i_clk = 0;
        i_rst_n = 1;
        while (!$feof(fd)) begin
            fields = $fscanf(fd, "%d %d %d %d %d %d %d %d %d %d %d %h %d %d %h %h\n",
                             pat, phase, edge_no, physical, step, width, valid, row, chunk, first, last,
                             parent, publish, offset, keep, data);
            if (fields == 16) begin
                i_step = step[0];
                i_valid = valid[0];
                i_width = width[7:0];
                i_chunk = chunk[2:0];
                i_band_first = first[0];
                i_band_last = last[0];
                i_parent = parent;
                #1;
                if (o_release !== (|keep) || o_keep !== keep)
                    $fatal(1, "PAT%0d p%0d edge=%0d physical=%0d step=%0d row=%0d chunk=%0d release=%b/%b keep=%h/%h",
                           pat, phase, edge_no, physical, step, row, chunk, o_release, |keep, o_keep, keep);
                if (|keep) begin
                    if (o_offset !== offset[5:0])
                        $fatal(1, "PAT%0d p%0d edge=%0d physical=%0d offset=%0d expected=%0d",
                               pat, phase, edge_no, physical, o_offset, offset);
                    for (integer lane = 0; lane < 8; lane = lane + 1) begin
                        if (keep[lane]) begin
                            if (o_data[8*lane +: 8] !== data[8*lane +: 8])
                                $fatal(1, "PAT%0d p%0d edge=%0d physical=%0d byte=%0d value=%h expected=%h",
                                       pat, phase, edge_no, physical, offset + lane,
                                       o_data[8*lane +: 8], data[8*lane +: 8]);
                            checked_bytes = checked_bytes + step;
                        end
                    end
                    checked_beats = checked_beats + step;
                end
                #4 i_clk = 1;
                #1;
                if (o_publish !== publish[0])
                    $fatal(1, "PAT%0d p%0d edge=%0d physical=%0d step=%0d row=%0d chunk=%0d publish=%b/%b",
                           pat, phase, edge_no, physical, step, row, chunk, o_publish, publish[0]);
                checked_records = checked_records + publish;
                checked_edges = checked_edges + 1;
                checked_holds = checked_holds + (step == 0);
                #4 i_clk = 0;
            end else if (fields != -1) begin
                $fatal(1, "Malformed vector after %0d edges, read %0d fields", checked_edges, fields);
            end
        end
        $fclose(fd);
        if (!checked_records)
            $fatal(1, "No records checked");
        $display("PASS edges=%0d holds=%0d records=%0d bytes=%0d release_edges=%0d",
                 checked_edges, checked_holds, checked_records, checked_bytes, checked_beats);
        $finish;
    end
endmodule
