// A0 interface. The ingress and full scan share the same 24 physical banks.
module SCE (
    input  wire        i_clk,
    input  wire        i_rst,
    input  wire [7:0]  i_seam_num,
    input  wire [31:0] i_in_data,
    input  wire        i_in_valid,
    output wire        o_in_ready,
    output wire [31:0] o_out_data,
    output wire        o_out_valid
);
    localparam LOAD = 2'd0, START = 2'd1, SCAN = 2'd2, DONE = 2'd3;
    reg [1:0] state;
    reg [6:0] load_row;
    reg [2:0] load_word;
    reg [2:0] load_quad;
    reg [7:0] seam_count;
    wire [23:0] in_mask, scan_req, scan_write, ready, qr_valid;
    wire [239:0] scan_addr, scan_tag, qr_tag;
    wire [191:0] scan_data, qr_data;
    wire done;

    wire [2:0] physical_quad = !load_row[0] ? load_quad :
                               load_quad>=3 ? load_quad-3'd3 : load_quad+3'd3;
    wire first_word = {load_row,load_word,load_quad} == 13'd0;
    wire [7:0] active_seam_count = state==LOAD && first_word ? i_seam_num : seam_count;
    wire stream_p0 = active_seam_count != 0;
    wire load_slot_ready;
    wire [7:0] load_x = 8'(24*int'(load_word)+4*int'(load_quad));
    assign in_mask = 24'h00000f << (4 * physical_quad);
    // SCE321: o_in_ready is a flop (TA SDC: in->out budget P-2.1 < 0, reg->out 0.68 ns incl. the 1 pF load).
    // rdy_q holds next edge's value of the former !i_rst && state==LOAD && (!stream_p0 || load_slot_ready)
    // (banks: ready == {24{!i_rst}}). On the first word the scan is IDLE, so the slot term is 1; later
    // words use seam_count. load_ready_next_* come from the scan for both outcomes of this cycle.
    wire last_word = load_row == 7'd127 && load_word == 3'd7 && load_quad == 3'd4;
    wire row_end = load_word == 3'd7 && load_quad == 3'd4;
    wire [6:0] acc_row = row_end ? load_row + 7'd1 : load_row;
    wire [2:0] acc_word = row_end ? 3'd0 : load_quad == 3'd5 ? load_word + 3'd1 : load_word;
    wire [2:0] acc_quad = row_end || load_quad == 3'd5 ? 3'd0 : load_quad + 3'd1;
    wire [7:0] acc_x = 8'(24*int'(acc_word)+4*int'(acc_quad));
    wire load_ready_next_h, load_ready_next_a;
    wire rdy_keep = state == LOAD && (first_word || seam_count == 8'd0 || load_ready_next_h);
    wire rdy_acc = !last_word && (first_word || seam_count == 8'd0 || load_ready_next_a);
    reg rdy_q;
    assign o_in_ready = rdy_q;
    wire accept = o_in_ready && i_in_valid;
    always @(posedge i_clk) rdy_q <= !i_rst && (accept ? rdy_acc : rdy_keep);
    wire [23:0] ingest_req = accept ? in_mask : 24'b0;
    wire [23:0] scan_ready = ready & ~ingest_req;
    wire [23:0] req_valid, req_write;
    wire [239:0] req_addr, req_tag;
    wire [191:0] req_data;

    // Ingress owns its four RAW banks and leaves the rest for compact63.
    for (genvar b=0;b<24;b++) begin : ingress_port
        assign req_valid[b]=ingest_req[b] || scan_req[b];
        assign req_write[b]=ingest_req[b] || scan_write[b];
        assign req_addr[10*b+:10]=ingest_req[b] ? {load_row,load_word} : scan_addr[10*b+:10];
        // SCE329: banks return the launched address as the tag (TAG_W=10), so the tag equals the address.
        assign req_tag[10*b+:10]=req_addr[10*b+:10];
        assign req_data[8*b+:8]=ingest_req[b] ? i_in_data[31-8*(b%4)-:8] : scan_data[8*b+:8];
    end

    sce255_banks #(.TAG_W(10)) u_banks (
        .i_clk(i_clk), .i_rst(i_rst), .i_hold(24'b0),
        .i_req_valid(req_valid), .o_req_ready(ready), .i_req_write(req_write),
        .i_req_addr(req_addr), .i_req_data(req_data), .i_req_tag(req_tag),
        .o_rsp_valid(qr_valid), .o_rsp_data(qr_data), .o_rsp_tag(qr_tag)
    );

    sce255_raw_full_scan u_scan (
        .i_clk(i_clk), .i_rst(i_rst), .i_start(state==START || (accept && first_word && stream_p0)),
        .i_seam_num(active_seam_count), .i_bank_ready(scan_ready),
        .i_load_valid(accept && stream_p0), .i_load_row(load_row), .i_load_x(load_x),
        .i_load_data(i_in_data), .o_load_ready(load_slot_ready),
        .i_acc_row(acc_row), .i_acc_x(acc_x), .o_load_ready_next_h(load_ready_next_h), .o_load_ready_next_a(load_ready_next_a),
        .i_bank_rsp_valid(qr_valid), .i_bank_rsp_data(qr_data), .i_bank_rsp_tag(qr_tag),
        .o_bank_valid(scan_req), .o_bank_write(scan_write),
        .o_bank_addr(scan_addr), .o_bank_tag(scan_tag), .o_bank_data(scan_data),
        .o_out_data(o_out_data), .o_out_valid(o_out_valid), .o_done(done)
    );

`ifndef SYNTHESIS
    always @(posedge i_clk)
        if (!i_rst && |(ingest_req & scan_req))
            $fatal(1,"ingress and scan share a physical bank");
    // SCE321: rdy_q never exceeds the former combinational ready; count the cycles it is below it.
    wire old_ready = !i_rst && state == LOAD && (!stream_p0 || load_slot_ready) && (ready & in_mask) == in_mask;
    integer sce321_lost = 0;
    always @(posedge i_clk) if (!i_rst && rdy_q !== 1'bx) begin
        if (rdy_q && !old_ready) $fatal(1,"SCE321 rdy_q=1 while the old ready is 0");
        if (!rdy_q && old_ready && i_in_valid) sce321_lost = sce321_lost + 1;
    end
    final $display("SCE321LOST %0d", sce321_lost);
`endif

    always @(posedge i_clk) begin
        if (i_rst) begin
            state <= LOAD;
            load_row <= 7'd0;
            load_word <= 3'd0;
            load_quad <= 3'd0;
            seam_count <= 8'd0;
        end else begin
            case (state)
                LOAD: if (accept) begin
                    if (first_word)
                        seam_count <= i_seam_num;
                    if (load_word == 3'd7 && load_quad == 3'd4) begin
                        load_word <= 3'd0;
                        load_quad <= 3'd0;
                        if (load_row == 7'd127) state <= stream_p0 ? SCAN : START;
                        else load_row <= load_row + 7'd1;
                    end else if (load_quad == 3'd5) begin
                        load_quad <= 3'd0;
                        load_word <= load_word + 3'd1;
                    end else load_quad <= load_quad + 3'd1;
                end
                START: state <= SCAN;
                SCAN: if (done) state <= DONE;
                default: state <= DONE;
            endcase
        end
    end
endmodule
