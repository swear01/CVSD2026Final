// Behavioral stand-ins for the library parts that the RTL names directly. Function only, no timing.

// Single-port SRAM, 1024 x 8, synchronous. CEN and WEN are active low.
// A write leaves garbage on Q, so the design cannot rely on the old output.
module sram_1024x8_t13 (
    output reg [7:0] Q,
    input            CLK, CEN, WEN,
    input      [9:0] A,
    input      [7:0] D
);
    reg [7:0] mem [0:1023];
    reg [7:0] junk;
    always @(posedge CLK) begin
        junk <= {junk[6:0], ~(junk[7] ^ junk[5] ^ junk[4] ^ junk[3])};
        if (!CEN) begin
            if (WEN) Q <= mem[A];
            else begin
                mem[A] <= D;
                Q      <= junk;
            end
        end
    end
endmodule

// Clock gate: the enable is latched while CK is low.
module TLATNCAX8 (input E, input CK, output ECK);
    reg q;
    always_latch if (!CK) q = E;
    assign ECK = CK & q;
endmodule

module CLKBUFX20 (input A, output Y);            assign Y = A;       endmodule
module CLKBUFX4  (input A, output Y);            assign Y = A;       endmodule
module BUFX20    (input A, output Y);            assign Y = A;       endmodule
module CLKINVX8  (input A, output Y);            assign Y = ~A;      endmodule
module CLKINVX4  (input A, output Y);            assign Y = ~A;      endmodule
module OR2X8     (input A, input B, output Y);   assign Y = A | B;   endmodule
module NOR2BX4   (input AN, input B, output Y);  assign Y = AN & ~B; endmodule
