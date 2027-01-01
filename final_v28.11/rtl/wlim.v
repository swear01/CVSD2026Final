// F window -> most ops that may wait when a row starts (one-hot, 7 to 11), s6: this window keeps row spacing 6. From the exhaustive queue model with 12 places (tune/n2/wq2/tab.py). Unknown windows and solo: 7, spacing 6.
module wlim (input clk, input [7:0] zmf, zmg, output reg [6:2] lm, output reg s6, input solo);
    always @(posedge clk) if (solo) begin lm <= 5'b00001; s6 <= 1'b1; end else case (zmf)
        8'h1f, 8'h7e, 8'h7f, 8'hdf, 8'hef, 8'hfc, 8'hfe, 8'hff: begin lm <= 5'b00001; s6 <= 1'b0; end
        8'h1e: begin lm <= 5'b00001; s6 <= 1'b1; end
        8'h0f, 8'h1c, 8'h38, 8'hc7, 8'hcf, 8'he0, 8'he3, 8'he7, 8'hf0, 8'hf3, 8'hf7, 8'hfb: begin lm <= 5'b00010; s6 <= 1'b0; end
        8'h3c, 8'h3e, 8'h3f, 8'h7c, 8'hf8: begin lm <= 5'b00010; s6 <= 1'b1; end
        8'h06, 8'h07, 8'h0c, 8'h0e, 8'h18, 8'h30, 8'h60, 8'h70, 8'hc3: begin lm <= 5'b00100; s6 <= 1'b0; end
        8'h78: begin lm <= 5'b00100; s6 <= 1'b1; end
        8'h03, 8'hc0: begin lm <= 5'b01000; s6 <= 1'b0; end
        default: begin lm <= 5'b00001; s6 <= 1'b1; end endcase
endmodule
