// CAP read_window (4 ctx x 4 window slots) + raw fetch decode of the WB history, registered in/out.
module dec_bench (input logic clk, input logic [sce280_wb_layout::HIST_W-1:0] i_hist,
                  input logic [11:0] i_band, input logic [19:0] i_depth, input logic [6:0] i_y,
                  output logic [32*17-1:0] o_cuts);
    import sce280_wb_layout::*;
    logic [11:0] band; logic [19:0] depth; logic [6:0] y; logic [32*17-1:0] cuts_q;
    logic [32*17-1:0] c;
    always_comb begin
        for (int k=0;k<4;k++) begin
            logic [4*HIST_BAND-1:0] h;
            h=band_history(i_hist,int'(band[3*k+:3]));
            for (int n=0;n<4;n++) c[32*(4*k+n)+:32]=band_cuts(h,int'(depth[5*k+:5])+n);
        end
        c[32*16+:32]=row_cuts_of(i_hist,y);
    end
    always_ff @(posedge clk) begin band<=i_band; depth<=i_depth; y<=i_y; cuts_q<=c; end
    assign o_cuts=cuts_q;
endmodule
