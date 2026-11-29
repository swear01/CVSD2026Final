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
    assign in_mask = 24'h00000f << (4 * physical_quad);
    assign o_in_ready = !i_rst && state == LOAD && (ready & in_mask) == in_mask;
    wire accept = o_in_ready && i_in_valid;
    wire [23:0] req_valid = state == LOAD ? (accept ? in_mask : 24'b0) : scan_req;
    wire [23:0] req_write = state == LOAD ? req_valid : scan_write;
    wire [239:0] req_addr = state == LOAD ? {24{{load_row,load_word}}} : scan_addr;
    wire [239:0] req_tag = state == LOAD ? req_addr : scan_tag;

    // Every group of four adjacent command lanes sees the same A0 word.
    wire [191:0] ingest_data = {6{{i_in_data[7:0],i_in_data[15:8],
                                  i_in_data[23:16],i_in_data[31:24]}}};
    wire [191:0] req_data = state == LOAD ? ingest_data : scan_data;

    sce255_banks #(.TAG_W(10)) u_banks (
        .i_clk(i_clk), .i_rst(i_rst), .i_hold(24'b0),
        .i_req_valid(req_valid), .o_req_ready(ready), .i_req_write(req_write),
        .i_req_addr(req_addr), .i_req_data(req_data), .i_req_tag(req_tag),
        .o_rsp_valid(qr_valid), .o_rsp_data(qr_data), .o_rsp_tag(qr_tag)
    );

    sce255_raw_full_scan u_scan (
        .i_clk(i_clk), .i_rst(i_rst), .i_start(state == START),
        .i_seam_num(seam_count), .i_bank_ready(ready),
        .i_bank_rsp_valid(qr_valid), .i_bank_rsp_data(qr_data), .i_bank_rsp_tag(qr_tag),
        .o_bank_valid(scan_req), .o_bank_write(scan_write),
        .o_bank_addr(scan_addr), .o_bank_tag(scan_tag), .o_bank_data(scan_data),
        .o_out_data(o_out_data), .o_out_valid(o_out_valid), .o_done(done)
    );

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
                    if ({load_row,load_word,load_quad} == 13'd0)
                        seam_count <= i_seam_num;
                    if (load_word == 3'd7 && load_quad == 3'd4) begin
                        load_word <= 3'd0;
                        load_quad <= 3'd0;
                        if (load_row == 7'd127) state <= START;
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
