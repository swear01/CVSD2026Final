module feedback_dc (
    input wire i_clk, i_rst_n,
    input wire [1:0] i_valid,
    input wire i_join,
    input wire [223:0] i_row_px,
    input wire [191:0] i_upper,
    input wire [71:0] i_pred_valid,
    input wire [7:0] i_width,
    input wire [311:0] i_prev,
    input wire [51:0] i_halo,
    input wire [3:0] i_shift, i_source,
    output reg [1:0] o_valid,
    output reg o_join,
    output reg [311:0] o_frontier,
    output reg [47:0] o_parent,
    output reg [11:0] o_parent_bits
);
    reg src_rst_n, src_join;
    reg [1:0] src_valid;
    reg [223:0] src_row_px;
    reg [191:0] src_upper;
    reg [71:0] src_pred;
    reg [7:0] src_width;
    reg [311:0] src_prev;
    reg [51:0] src_halo;
    reg [3:0] src_shift, src_source;
    wire [1:0] valid;
    wire joined;
    wire [191:0] l, r;
    wire [311:0] frontier;
    wire [47:0] parent;
    wire [11:0] parent_bits;

    always @(posedge i_clk) begin
        src_rst_n <= i_rst_n;
        src_valid <= i_valid;
        src_join <= i_join;
        src_row_px <= i_row_px;
        src_upper <= i_upper;
        src_pred <= i_pred_valid;
        src_width <= i_width;
        src_prev <= i_prev;
        src_halo <= i_halo;
        src_shift <= i_shift;
        src_source <= i_source;
        o_valid <= valid;
        o_join <= joined;
        o_frontier <= frontier;
        o_parent <= parent;
        o_parent_bits <= parent_bits;
    end

    // Each half takes 14 consecutive current-row pixels for 12 PE lanes.
    // A joined row shares the two pixels at the seam of the two windows.
    for (genvar p=0; p<12; p=p+1) begin : g_window
        assign l[8*p+:8] = src_row_px[8*p+:8];
        assign r[8*p+:8] = src_row_px[8*(p+2)+:8];
        if (p<2) begin
            assign l[8*(p+12)+:8] = src_join ? src_row_px[8*(p+12)+:8]
                                            : src_row_px[8*(p+14)+:8];
        end else begin
            assign l[8*(p+12)+:8] = src_row_px[8*(p+14)+:8];
        end
        assign r[8*(p+12)+:8] = src_row_px[8*(p+16)+:8];
    end

    as07_feedback u_kernel (
        .i_clk(i_clk), .i_rst_n(src_rst_n), .i_valid(src_valid), .i_join(src_join),
        .i_left(l), .i_right(r), .i_upper(src_upper), .i_pred_valid(src_pred),
        .i_width(src_width), .i_prev(src_prev), .i_halo(src_halo),
        .i_shift(src_shift), .i_source(src_source),
        .o_valid(valid), .o_join(joined), .o_cost(), .o_frontier(frontier),
        .o_parent(parent), .o_parent_bits(parent_bits)
    );
endmodule
