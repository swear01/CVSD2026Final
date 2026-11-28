// The original writer admits up to eight bytes per running edge, retires
// its actual granted bytes, and freezes forward when the post-grant count
// exceeds the active compact-mode capacity. Physical drain edges have no births.
module sce94_wb_credit (
    input wire clk, clear,
    input wire [7:0] capacity,
    input wire [3:0] born,
    input wire [23:0] grant,
    output reg freeze_enter
);
    reg [7:0] held;
    wire [4:0] retired = 5'($countones(grant));
    wire [8:0] available = {1'b0,held} + 9'(born);
    wire [8:0] next_held = available - 9'(retired);
    always @(posedge clk) begin
        if (clear) begin
            held <= 0;
            freeze_enter <= 0;
        end else begin
            held <= next_held[7:0];
            freeze_enter <= held <= capacity && next_held > 9'(capacity);
        end
    end
`ifndef SYNTHESIS
    always @(posedge clk) if (!clear && (available < 9'(retired) || next_held > 255))
        $fatal(1,"invalid writer credit held=%0d born=%0d granted=%0d",held,born,retired);
`endif
endmodule
