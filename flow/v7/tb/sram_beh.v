// Behavioural stand-in for sram_1024x8_t13 (Verilator route only; same read/write/Q behaviour as the vendor model, no timing, no X handling)
module sram_1024x8_t13 (Q, CLK, CEN, WEN, A, D);
  output reg [7:0] Q; input CLK, CEN, WEN; input [9:0] A; input [7:0] D;
  reg [7:0] mem [0:1023];
  always @(posedge CLK) if (!CEN) begin
    if (WEN) Q <= mem[A]; else begin mem[A] <= D; Q <= D; end
  end
endmodule
