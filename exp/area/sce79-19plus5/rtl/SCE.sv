// TA interface. The experimental implementation is isolated under exp/area.
module SCE (
    input  wire        i_clk, i_rst,
    input  wire [7:0]  i_seam_num,
    input  wire [31:0] i_in_data,
    input  wire        i_in_valid,
    output wire        o_in_ready,
    output wire        o_out_valid,
    output wire [31:0] o_out_data
);
    sce79_top design (
        .i_clk(i_clk), .i_rst(i_rst), .i_seam_num(i_seam_num),
        .i_in_data(i_in_data), .i_in_valid(i_in_valid), .o_in_ready(o_in_ready),
        .o_out_valid(o_out_valid), .o_out_data(o_out_data), .o_fault(), .o_raw_mode(),
        .o_cut_valid(), .o_cut_epoch(), .o_cut_y(), .o_cut_x()
    );
endmodule
